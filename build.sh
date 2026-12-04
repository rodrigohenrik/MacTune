#!/bin/bash
# Compila o MacTune, gera o .app (assinatura local) e o DMG.
# Requer: Xcode Command Line Tools (swiftc, codesign, hdiutil, iconutil).
set -euo pipefail
cd "$(dirname "$0")"

APP="MacTune"
BUILD="build"
DIST="dist"
ARCH="$(uname -m)"

rm -rf "$BUILD" "$DIST"
mkdir -p "$BUILD/$APP.app/Contents/MacOS" "$BUILD/$APP.app/Contents/Resources" "$DIST"

echo "==> Compilando ($ARCH)"
swiftc -O -swift-version 5 -parse-as-library \
  -target "${ARCH}-apple-macos13.0" \
  -o "$BUILD/$APP.app/Contents/MacOS/$APP" Sources/*.swift

cp Info.plist "$BUILD/$APP.app/Contents/Info.plist"
for d in Resources/*.lproj; do
  plutil -lint "$d"/*.strings >/dev/null || { echo "strings invalidas em $d"; exit 1; }
  cp -R "$d" "$BUILD/$APP.app/Contents/Resources/"
done

echo "==> Gerando icone"
if swift Tools/make_icon.swift "$BUILD/AppIcon.iconset" 2>/dev/null &&
   iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/$APP.app/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  echo "    icone criado"
else
  echo "    (icone ignorado)"
fi

echo "==> Assinando localmente (ad-hoc)"
codesign --force --deep --sign - "$BUILD/$APP.app"

echo "==> Criando DMG (janela de instalacao)"
STAGE="$BUILD/dmg"
RW="$BUILD/rw.dmg"
WIN_W=660; WIN_H=420
mkdir -p "$STAGE/.background"
cp -R "$BUILD/$APP.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# Fundo com seta (1x + 2x num unico TIFF para telas Retina)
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
  # centraliza na tela principal
  perl -e 'alarm 90; exec @ARGV' osascript <<OSA && STYLED=1 || echo "    (estilo da janela ignorado: autorize o Finder se o macOS pedir)"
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
echo "    janela estilizada: $STYLED"

cp -R "$BUILD/$APP.app" "$DIST/"
echo "Pronto:"
echo "  $DIST/$APP.app"
echo "  $DIST/$APP.dmg"
