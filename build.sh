#!/bin/sh
set -eu

cd "$(dirname "$0")"

swift build -c release --product blot

APP="Blot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$(swift build -c release --product blot --show-bin-path)/blot" "$APP/Contents/MacOS/Blot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
