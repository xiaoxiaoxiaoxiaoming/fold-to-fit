"""Regression checks for the offline IPA verifier. No device data goes to CI."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

ROOT = "Payload/FoldToFit.app/"
EXE = ROOT + "FoldToFit"
CHECKER = Path(__file__).with_name("verify_ipa.py")


def check(label, path, stage, expected, *extra):
    args = [sys.executable, str(CHECKER), "--stage", stage, *params, *extra, str(path)]
    result = subprocess.run(args, capture_output=True, timeout=30)
    if (result.returncode == 0) != expected or b"Traceback" in result.stderr:
        raise SystemExit(f"Unexpected verifier result: {label} (exit {result.returncode})")
    print(f"OK {label} ({'accepted' if expected else 'rejected'})")


def altered(source, output, name, change):
    with zipfile.ZipFile(source) as inp, zipfile.ZipFile(output, "w") as out:
        if name not in inp.namelist():
            raise SystemExit("Required test entry missing")
        for item in inp.infolist():
            data = inp.read(item)
            if item.filename == name:
                if change == "permissions":
                    # Windows-style archive with no Unix executable bits.
                    item.create_system = 0
                    item.external_attr = 0x20
                elif change == "remove":
                    continue
                elif change == "damage":
                    data = data[:-1] + bytes([data[-1] ^ 1])
            out.writestr(item, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unsigned", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--min-os", required=True)
    parser.add_argument("--signed", type=Path, help="Local only, after static verification")
    options = parser.parse_args()
    params = ["--version", options.version, "--build", options.build, "--min-os", options.min_os]
    original = options.unsigned
    check("unsigned baseline", original, "unsigned", True)
    check("unsigned as signed", original, "signed", False)
    with tempfile.TemporaryDirectory() as work:
        bad = Path(work) / "test.ipa"
        for target, change in [(EXE, "permissions"), (ROOT + "Info.plist", "remove"),
                               (EXE, "remove"), (ROOT + "Icon@2x.png", "remove")]:
            altered(original, bad, target, change)
            check(change + " " + target, bad, "unsigned", False)
        if options.signed:
            signed = options.signed
            check("signed baseline", signed, "signed", True)
            check("signed as unsigned", signed, "unsigned", False)
            for target, change in [(EXE, "permissions"), (ROOT + "Icon@2x.png", "damage"),
                                   (ROOT + "embedded.mobileprovision", "remove")]:
                altered(signed, bad, target, change)
                check("signed " + change + " " + target, bad, "signed", False)
            check("wrong repack source", signed, "signed", False, "--source", str(original))
