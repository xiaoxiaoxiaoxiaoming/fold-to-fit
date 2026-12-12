#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/build.XXXXXX")
app="$stage/Payload/FoldToFit.app"
mkdir -p "$app"
cp ios/Info.plist "$app/"
cp ios/Icon.png "$app/Icon@2x.png"
cp ios/Icon@3x.png "$app/"
plutil -lint "$app/Info.plist"
minimum=$(plutil -extract MinimumOSVersion raw "$app/Info.plist")

xcrun --sdk iphoneos swiftc -target "arm64-apple-ios$minimum" \
  -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -swift-version 5 -O -parse-as-library -Xlinker -no_adhoc_codesign \
  -Xlinker -rpath -Xlinker /usr/lib/swift \
  ios/*.swift -o "$app/FoldToFit"

test -x "$app/FoldToFit"
xcrun lipo "$app/FoldToFit" -verify_arch arm64
xcrun vtool -show-build "$app/FoldToFit" | grep -E 'platform IOS[[:space:]]*$'
if codesign -d "$app/FoldToFit" 2>/dev/null; then
  echo "Expected an unsigned executable" >&2
  exit 1
fi
ipa=FoldToFit-unsigned.ipa
(
  cd "$stage"
  zip -qr "$ipa" Payload
  unzip -tq "$ipa"
  unzip -p "$ipa" Payload/FoldToFit.app/FoldToFit | cmp - "$app/FoldToFit"
)
mv "$stage/$ipa" "dist/$ipa"
shasum -a 256 "dist/$ipa"
