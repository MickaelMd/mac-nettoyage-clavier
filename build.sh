#!/bin/bash
# Construit "Nettoyage clavier.app" à côté de ce script.
# Usage : bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

NAME="Nettoyage clavier"
APP="$NAME.app"
EXEC="NettoyageClavier"

if ! command -v swiftc >/dev/null; then
  echo "Outils de compilation absents. Lance d'abord : xcode-select --install"
  exit 1
fi

rm -rf "$APP" build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build

echo "Compilation..."
swiftc -O NettoyageClavier.swift -o "$APP/Contents/MacOS/$EXEC"

echo "Icône..."
if swift make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 \
   && iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; then
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
  echo "Icône non générée, l'app aura l'icône par défaut"
  ICON_KEY=""
fi

cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>local.nettoyageclavier</string>
  <key>CFBundleExecutable</key><string>$EXEC</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  $ICON_KEY
</dict>
</plist>
PLIST

# Signature locale (nécessaire pour que macOS retienne les autorisations)
codesign --force --deep --sign - "$APP"

rm -rf build
echo
echo "Terminé : $APP"
echo "Pour l'installer : cp -R \"$APP\" /Applications/"
open -R "$APP"
