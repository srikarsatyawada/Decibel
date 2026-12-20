#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Decibel"
APP_BUNDLE="$ROOT_DIR/build/$APP_NAME.app"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/dmg-stage"
DMG_PATH="$DIST_DIR/$APP_NAME.dmg"
ZIP_PATH="$DIST_DIR/$APP_NAME.zip"
CHECKSUMS_PATH="$DIST_DIR/checksums.txt"

"$ROOT_DIR/scripts/bundle.sh"

echo "Packaging release archives in $DIST_DIR..."
rm -rf "$DIST_DIR"
mkdir -p "$STAGE_DIR"

# 1. Create Decibel.zip (preserves bundle metadata & codesign cleanly)
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# 2. Create Decibel.dmg with drag-to-Applications symlink
cp -R "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGE_DIR"

# 3. Generate SHA-256 checksums
(
    cd "$DIST_DIR"
    shasum -a 256 "$APP_NAME.dmg" "$APP_NAME.zip" > "$CHECKSUMS_PATH"
)

echo ""
echo "Release artifacts ready:"
ls -lh "$DMG_PATH" "$ZIP_PATH" "$CHECKSUMS_PATH"
echo ""
cat "$CHECKSUMS_PATH"
