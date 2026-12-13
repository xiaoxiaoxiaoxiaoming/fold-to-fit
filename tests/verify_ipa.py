"""Offline verifier for this game's single-app, thin arm64 IPA. No extraction."""

import argparse
import datetime as dt
import hashlib
import plistlib
import stat
import struct
import unicodedata
import zipfile


class Invalid(Exception):
    """Only constant, non-sensitive error messages may reach the terminal."""


def require(ok, message):
    if not ok:
        raise Invalid(message)


def read_archive(path, check_modes=True):
    files, dirs, seen = {}, set(), set()
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        require(0 < len(members) <= 4096 and
                sum(m.file_size for m in members) <= 256 * 1024 * 1024,
                "Empty or oversized game package")
        for m in members:
            name = m.orig_filename
            bare = name[:-1] if name.endswith("/") else name
            parts = bare.split("/")
            require(name == m.filename and name.startswith("Payload/") and
                    not any(c in name for c in "\\:\0") and
                    all(p and not p.endswith((" ", ".")) for p in parts),
                    "Unsafe or unexpected ZIP path")
            key = unicodedata.normalize("NFC", bare).casefold()
            require(key not in seen, "Duplicate ZIP path")
            seen.add(key)
            mode = m.external_attr >> 16
            kind = stat.S_IFDIR if m.is_dir() else stat.S_IFREG
            require(stat.S_IFMT(mode) in (0, kind) and not m.flag_bits & 1,
                    "Unexpected ZIP entry type or encryption")
            data = archive.read(m)  # Reading each entry to EOF verifies its CRC.
            require(len(data) == m.file_size, "Truncated ZIP entry")
            if m.is_dir():
                require(not data, "Nonempty ZIP directory")
                dirs.add(bare)
            else:
                files[name] = data
            if check_modes:
                perm = stat.S_IMODE(mode)
                if m.is_dir() or bare == "Payload/FoldToFit.app/FoldToFit":
                    require(perm == 0o755, "Executable and folders must be 0755")
                else:
                    require(perm & 0o444 == 0o444, "Unreadable resource")
    app = "Payload/FoldToFit.app/"
    require(files and all(n.startswith(app) for n in files) and
            all(n == "Payload" or (n + "/").startswith(app) for n in dirs),
            "Unexpected app layout")
    if check_modes:
        require(all(n.rsplit("/", 1)[0] in dirs for n in files) and
                all(n == "Payload" or n.rsplit("/", 1)[0] in dirs for n in dirs),
                "Missing explicit directory permissions")
    return {name[len(app):]: data for name, data in files.items()}


def mach_signature(data, minimum):
    magic, cpu, _, kind, count, size = struct.unpack_from("<6I", data)
    require((magic, cpu, kind) == (0xFEEDFACF, 0x0100000C, 2),
            "Expected a thin arm64 Mach-O executable")
    cursor, end = 32, 32 + size
    require(end <= len(data), "Bad load-command area")
    build = signature = text = None
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", data, cursor)
        require(length >= 8 and length % 8 == 0 and cursor + length <= end,
                "Malformed load command")
        if cmd == 0x19:  # LC_SEGMENT_64
            require(length >= 72, "Short segment command")
            segments = struct.unpack_from("<I", data, cursor + 64)[0]
            require(length == 72 + segments * 80, "Invalid section count")
            if data[cursor + 8:cursor + 24].rstrip(b"\0") == b"__TEXT":
                for i in range(segments):
                    pos = cursor + 72 + i * 80
                    section, segment, _, size_bytes, start = struct.unpack_from(
                        "<16s16sQQI", data, pos)
                    if section.rstrip(b"\0") == b"__text":
                        require(segment.rstrip(b"\0") == b"__TEXT" and
                                text is None and size_bytes > 0 and
                                end <= start < start + size_bytes <= len(data),
                                "Invalid code section")
                        text = data[start:start + size_bytes]
        elif cmd == 0x32:  # LC_BUILD_VERSION
            require(build is None and length >= 24, "Bad platform declaration")
            platform, build = struct.unpack_from("<II", data, cursor + 8)
            require(platform == 2, "Executable must target iOS devices")
        elif cmd == 0x1D:  # LC_CODE_SIGNATURE
            require(signature is None and length == 16, "Bad signature command")
            offset, length_sig = struct.unpack_from("<II", data, cursor + 8)
            require(offset >= end and offset + length_sig == len(data),
                    "Invalid signature bounds")
            signature = offset
        cursor += length
    version = [int(x) for x in minimum.split(".")]
    require(1 <= len(version) <= 3, "Invalid minimum system version")
    major, minor, patch = version + [0] * (3 - len(version))
    require(cursor == end and build == (major << 16 | minor << 8 | patch),
            "Mach-O minimum OS or command size mismatch")
    require(text is not None, "Missing code section")
    return signature, text


def signature_blobs(data):
    magic, length, count = struct.unpack_from(">III", data)
    start = 12 + 8 * count
    require(magic == 0xFADE0CC0 and start <= length <= len(data),
            "Malformed signature superblob")
    blobs, ranges = {}, []
    for i in range(count):
        slot, offset = struct.unpack_from(">II", data, 12 + 8 * i)
        size = struct.unpack_from(">I", data, offset + 4)[0]
        require(slot not in blobs and start <= offset and
                size >= 8 and offset + size <= length, "Bad signature slot")
        blobs[slot] = data[offset:offset + size]
        ranges.append((offset, offset + size))
    ranges.sort()
    require(all(a[1] <= b[0] for a, b in zip(ranges, ranges[1:])),
            "Overlapping signature slots")
    for slot, tag in ((0, 0xFADE0C02), (5, 0xFADE7171), (0x10000, 0xFADE0B01)):
        require(slot in blobs and len(blobs[slot]) > 8 and
                struct.unpack_from(">I", blobs[slot])[0] == tag,
                "Missing CodeDirectory, entitlements or CMS wrapper")
    require(blobs[0x10000][8] == 0x30, "Malformed CMS container")
    return blobs


def verify_directory(cd, exe, offset, bundle, special):
    magic, _, _, flags, hashes, ident, slots, pages, limit, size, alg, _, shift = (
        struct.unpack_from(">9I4B", cd))
    methods = {1: (hashlib.sha1, 20), 2: (hashlib.sha256, 32),
               3: (hashlib.sha256, 20), 4: (hashlib.sha384, 48)}
    require(magic == 0xFADE0C02 and not flags & 2 and alg in methods and
            size == methods[alg][1] and 12 <= shift <= 16,
            "Unsupported or ad-hoc CodeDirectory")
    page = 1 << shift
    require(limit == offset and pages == (limit + page - 1) // page and
            44 <= ident < hashes - slots * size and hashes + pages * size <= len(cd),
            "Invalid CodeDirectory bounds")
    require(cd[ident:].startswith(bundle.encode() + b"\0"),
            "CodeDirectory identifier mismatch")

    def matches(index, contents):
        pos = hashes + size * index
        return methods[alg][0](contents).digest()[:size] == cd[pos:pos + size]

    for i in range(pages):
        require(matches(i, exe[i * page:min((i + 1) * page, limit)]),
                "Executable page hash mismatch")
    for slot, content in special.items():
        require(slot <= slots and matches(-slot, content), "Signature metadata hash mismatch")


def verify_profile(raw, entitlements, bundle):
    # Read the embedded XML only. This does not authenticate the profile's CMS.
    start = raw.find(b"<?xml")
    end = raw.find(b"</plist>", start)
    require(raw.startswith(b"\x30") and 0 <= start < end, "Unsupported profile format")
    profile = plistlib.loads(raw[start:end + 8])
    expiry = profile["ExpirationDate"]
    if expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=dt.timezone.utc)
    require(expiry > dt.datetime.now(dt.timezone.utc), "Provisioning profile expired")
    app_id = entitlements["application-identifier"]
    allowed = profile["Entitlements"]["application-identifier"]
    require(any(app_id == prefix + "." + bundle for prefix in profile["ApplicationIdentifierPrefix"])
            and (allowed == app_id or
                 (allowed.endswith(".*") and app_id.startswith(allowed[:-1]))),
            "Profile, entitlements and bundle identifier mismatch")


def verify_resources(files, raw):
    seals = plistlib.loads(raw)
    covered = set()
    for section in ("files", "files2"):
        for name, entry in seals.get(section, {}).items():
            require(name in files, "Missing sealed resource")
            if isinstance(entry, bytes):
                entry = {"hash": entry}
            require("hash" in entry or "hash2" in entry, "Unsupported resource seal")
            for key, method in (("hash", hashlib.sha1), ("hash2", hashlib.sha256)):
                if key in entry:
                    require(method(files[name]).digest() == entry[key],
                            "CodeResources hash mismatch")
            covered.add(name)
    exempt = {"FoldToFit", "Info.plist", "_CodeSignature/CodeResources",
              "embedded.mobileprovision"}
    require(files.keys() - exempt <= covered, "Unsealed app resource")


def inspect_app(files, args, stage):
    info = plistlib.loads(files["Info.plist"])
    require(info["CFBundleExecutable"] == "FoldToFit" and
            info["CFBundlePackageType"] == "APPL" and
            info["CFBundleShortVersionString"] == args.version and
            info["CFBundleVersion"] == args.build and info["MinimumOSVersion"] == args.min_os,
            "Unexpected app type, executable, version, build or minimum OS")
    require(all(files.get(icon) for icon in ("Icon@2x.png", "Icon@3x.png")),
            "Missing app icons")
    exe = files["FoldToFit"]
    offset, text = mach_signature(exe, args.min_os)
    if stage == "unsigned":
        require(offset is None and "embedded.mobileprovision" not in files and
                not any(k.startswith("_CodeSignature/") for k in files),
                "Expected unsigned package")
        return text
    require(offset is not None, "Missing executable signature")
    blobs = signature_blobs(exe[offset:])
    resources = files["_CodeSignature/CodeResources"]
    special = {1: files["Info.plist"], 3: resources}
    special.update({k: blobs[k] for k in (2, 5, 7) if k in blobs})
    bundle = info["CFBundleIdentifier"]
    for slot, cd in blobs.items():
        if slot == 0 or 0x1000 <= slot < 0x1005:
            verify_directory(cd, exe, offset, bundle, special)
    verify_profile(files["embedded.mobileprovision"], plistlib.loads(blobs[5][8:]), bundle)
    verify_resources(files, resources)
    return text


def verify(args):
    files = read_archive(args.ipa)
    text = inspect_app(files, args, args.stage)
    if args.source:
        require(files == read_archive(args.source, check_modes=False),
                "Repack changed file names or bytes")
    if args.reference:
        original = read_archive(args.reference)
        require(inspect_app(original, args, "unsigned") == text,
                "Code section differs from unsigned reference")
        require(all(original[key] == files[key] for key in ("Icon@2x.png", "Icon@3x.png")),
                "Icons differ from unsigned reference")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stage", required=True, choices=["unsigned", "signed"])
    for key in ("version", "build", "min-os"):
        parser.add_argument("--" + key, required=True)
    parser.add_argument("--source", help="Original IPA, ignoring its ZIP permissions")
    parser.add_argument("--reference", help="Unsigned IPA for __TEXT,__text and icon comparison")
    parser.add_argument("ipa")
    args = parser.parse_args()
    print("Static checks only. CMS signatures, certificate trust and device installation not verified.")
    try:
        verify(args)
    except Invalid as error:
        print("FAIL:", error)
        return 1
    except Exception:
        # Never print paths, profile contents or identifiers from untrusted data.
        print("FAIL: Unreadable, malformed or incomplete package")
        return 1
    print("PASS:", args.stage, "IPA" + (" and source content match" if args.source else ""))
    if args.reference:
        print("PASS: Code section and icons match unsigned reference")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
