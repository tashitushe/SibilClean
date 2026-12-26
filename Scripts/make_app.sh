#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-debug}"
if [[ "$CONFIG" != debug && "$CONFIG" != release ]]; then echo "Expected debug or release" >&2; exit 2; fi
swift build -c "$CONFIG"
BIN_PATH=$(swift build -c "$CONFIG" --show-bin-path)
mkdir -p build
STAGE=$(mktemp -d "build/.sibilclean.XXXXXX")
APP="$STAGE/SibilClean.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/SibilClean" "$APP/Contents/MacOS/SibilClean"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp LICENSE-MIT-ORIGINAL "$APP/Contents/Resources/LICENSE-MIT-ORIGINAL.txt"
cp -R Resources/MoleOffline "$APP/Contents/Resources/MoleOffline"
cp Vendor/MOLE_INTEGRATION.md "$APP/Contents/Resources/MOLE_INTEGRATION.md"
cp Vendor/Mole/TRADEMARK.md "$APP/Contents/Resources/MOLE-TRADEMARK.md"
printf 'APPL????' > "$APP/Contents/PkgInfo"
# Ad-hoc signing preserves integrity but is not Developer ID notarization.
/usr/bin/codesign --force --sign - "$APP"
/usr/bin/codesign --verify --strict "$APP"
DEST=build/SibilClean.app
if [[ -e "$DEST" ]]; then
    OLD="$STAGE/previous.app"
    mv "$DEST" "$OLD"
    if ! mv "$APP" "$DEST"; then mv "$OLD" "$DEST"; exit 1; fi
    rm -rf -- "$OLD"
else
    mv "$APP" "$DEST"
fi
rmdir "$STAGE"
echo "Built $DEST"
