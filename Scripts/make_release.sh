#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/make_app.sh release
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
OUT="build/SibilClean-${VERSION}-macOS-universal.zip"
[[ ! -e "$OUT" && ! -e "$OUT.sha256" ]] || { echo "Release output already exists" >&2; exit 1; }
STAGE=$(mktemp -d 'build/.release.XXXXXX')
trap 'rm -rf -- "$STAGE"' EXIT
/usr/bin/ditto build/SibilClean.app "$STAGE/SibilClean.app"
# Build the Intel slice independently from the exact same sources.
/usr/bin/xcrun swiftc -O -swift-version 6 -target x86_64-apple-macos26.0 -sdk "$(/usr/bin/xcrun --show-sdk-path)" -parse-as-library Sources/SibilClean/*.swift -o "$STAGE/SibilClean-x86_64"
/usr/bin/xcrun lipo -create "$STAGE/SibilClean.app/Contents/MacOS/SibilClean" "$STAGE/SibilClean-x86_64" -output "$STAGE/SibilClean"
mv "$STAGE/SibilClean" "$STAGE/SibilClean.app/Contents/MacOS/SibilClean"
/usr/bin/codesign --force --sign - "$STAGE/SibilClean.app"
/usr/bin/codesign --verify --strict "$STAGE/SibilClean.app"
ARCHS=$(/usr/bin/xcrun lipo -archs "$STAGE/SibilClean.app/Contents/MacOS/SibilClean")
[[ " $ARCHS " == *" arm64 "* && " $ARCHS " == *" x86_64 "* ]]
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$STAGE/SibilClean.app" "$OUT"
/usr/bin/unzip -tq "$OUT"
(cd build && /usr/bin/shasum -a 256 "$(basename "$OUT")" > "$(basename "$OUT").sha256")
echo "Built $OUT (ad-hoc signed, not notarized)"
