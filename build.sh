#!/bin/bash
# Builds MacTune, creates the .app (local signature) and the DMG.
# Requires: Xcode Command Line Tools (swiftc, codesign, hdiutil, iconutil).
set -euo pipefail
cd "$(dirname "$0")"

APP="MacTune"
BUILD="build"
DIST="dist"
# Universal binary by default (Apple Silicon + Intel). Override: ARCHS="x86_64" ./build.sh
ARCHS="${ARCHS:-arm64 x86_64}"

rm -rf "$BUILD" "$DIST"
mkdir -p "$BUILD/$APP.app/Contents/MacOS" "$BUILD/$APP.app/Contents/Resources" "$DIST"

SLICES=()
for ARCH in $ARCHS; do
  echo "==> Compiling ($ARCH)"
  swiftc -O -swift-version 5 -parse-as-library \
    -target "${ARCH}-apple-macos13.0" \
    -o "$BUILD/$APP-$ARCH" Sources/*.swift
  SLICES+=("$BUILD/$APP-$ARCH")
done
if [ "${#SLICES[@]}" -gt 1 ]; then
  echo "==> Merging slices (lipo)"
  lipo -create "${SLICES[@]}" -output "$BUILD/$APP.app/Contents/MacOS/$APP"
else
  cp "${SLICES[0]}" "$BUILD/$APP.app/Contents/MacOS/$APP"
fi
lipo -archs "$BUILD/$APP.app/Contents/MacOS/$APP" | sed 's/^/    architectures: /'

cp Info.plist "$BUILD/$APP.app/Contents/Info.plist"
for d in Resources/*.lproj; do
  plutil -lint "$d"/*.strings >/dev/null || { echo "invalid strings in $d"; exit 1; }
  cp -R "$d" "$BUILD/$APP.app/Contents/Resources/"
done

echo "==> Generating icon"
if swift Tools/make_icon.swift "$BUILD/AppIcon.iconset" 2>/dev/null &&
   iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/$APP.app/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  echo "    icon created"
else
  echo "    (icon skipped)"
fi

echo "==> Signing locally (ad-hoc)"
codesign --force --deep --sign - "$BUILD/$APP.app"

echo "==> Creating DMG (installer window)"
STAGE="$BUILD/dmg"
RW="$BUILD/rw.dmg"
WIN_W=660; WIN_H=420
mkdir -p "$STAGE/.background"
cp -R "$BUILD/$APP.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# Background with arrow (1x + 2x in a single TIFF for Retina screens)
BG_OK=0
if command -v python3 >/dev/null && python3 -c "import PIL" 2>/dev/null; then
  python3 Tools/make_bg.py "$BUILD" >/dev/null 2>&1 || cp Tools/background.png Tools/background@2x.png "$BUILD/"
else
  cp Tools/background.png Tools/background@2x.png "$BUILD/"   # PNGs pre-gerados
fi
tiffutil -cathidpicheck "$BUILD/background.png" "$BUILD/background@2x.png" -out "$STAGE/.background/background.tiff" 2>/dev/null && BG_OK=1
[ -f "$BUILD/$APP.app/Contents/Resources/AppIcon.icns" ] && cp "$BUILD/$APP.app/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"

hdiutil detach "/Volumes/$APP" >/dev/null 2>&1 || true
rm -f "$RW"
hdiutil create -srcfolder "$STAGE" -volname "$APP" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
MNT="$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | grep -o '/Volumes/.*' | head -1)"
VOL="$(basename "$MNT")"
SetFile -a C "$MNT" 2>/dev/null || true

STYLED=0
if [ "$BG_OK" = 1 ]; then
  # center on the main screen
  perl -e 'alarm 90; exec @ARGV' osascript <<OSA && STYLED=1 || echo "    (window style skipped: allow Finder access if macOS asks)"
tell application "Finder"
  set sb to bounds of window of desktop
  set sw to item 3 of sb
  set sh to item 4 of sb
  set x1 to (sw - $WIN_W) div 2
  set y1 to (sh - $WIN_H) div 2
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {x1, y1, x1 + $WIN_W, y1 + $WIN_H + 28}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "$APP.app" of container window to {170, 205}
    set position of item "Applications" of container window to {490, 205}
    update without registering applications
    delay 2
    close
    open
    delay 2
    close
  end tell
end tell
OSA
fi
sync
hdiutil detach "$MNT" >/dev/null 2>&1 || { sleep 3; hdiutil detach "$MNT" -force >/dev/null; }
rm -f "$DIST/$APP.dmg"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DIST/$APP.dmg" >/dev/null
rm -f "$RW"
echo "    styled window: $STYLED"

cp -R "$BUILD/$APP.app" "$DIST/"
echo "Done:"
echo "  $DIST/$APP.app"
echo "  $DIST/$APP.dmg"
