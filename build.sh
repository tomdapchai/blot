#!/bin/sh
set -eu

cd "$(dirname "$0")"

APP="Blot.app"

if [ "${UNIVERSAL:-0}" = "1" ]; then
    swift build -c release --arch arm64 --arch x86_64 --product blot
    BIN_DIR=$(swift build -c release --arch arm64 --arch x86_64 --product blot --show-bin-path)
else
    swift build -c release --product blot
    BIN_DIR=$(swift build -c release --product blot --show-bin-path)
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/blot" "$APP/Contents/MacOS/Blot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -n "${CODESIGN_IDENTITY:-}" ] && [ "$CODESIGN_IDENTITY" != "-" ]; then
    codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP" >/dev/null 2>&1
else
    codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi

echo "Built $APP"
