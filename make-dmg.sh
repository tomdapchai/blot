#!/bin/sh
# Builds Blot.app and packages it into a distributable .dmg with an
# Applications shortcut for drag-to-install.
#
#   ./make-dmg.sh              # native architecture, writes dist/Blot-<ver>-<arch>.dmg
#   UNIVERSAL=1 ./make-dmg.sh  # universal arm64 + x86_64 (requires full Xcode)
#   CODESIGN_IDENTITY="Developer ID Application: ..." ./make-dmg.sh
#   NOTARY_PROFILE=blot-notary CODESIGN_IDENTITY="..." ./make-dmg.sh
set -eu

cd "$(dirname "$0")"

./build.sh

APP="Blot.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
ARCHS=$(lipo -archs "$APP/Contents/MacOS/Blot" | tr ' ' '-')
case "$ARCHS" in
    *arm64*x86_64*|*x86_64*arm64*) ARCH_LABEL="universal" ;;
    *) ARCH_LABEL="$ARCHS" ;;
esac

OUT_DIR="${1:-dist}"
mkdir -p "$OUT_DIR"
DMG="$OUT_DIR/Blot-$VERSION-$ARCH_LABEL.dmg"
STAGE=$(mktemp -d)
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT INT TERM

ditto "$APP" "$STAGE/Blot.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "Blot $VERSION" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG" >/dev/null

if [ -n "${CODESIGN_IDENTITY:-}" ] && [ "$CODESIGN_IDENTITY" != "-" ]; then
    codesign --force --sign "$CODESIGN_IDENTITY" --timestamp "$DMG" >/dev/null 2>&1
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$DMG"
    fi
fi

echo "$DMG"
