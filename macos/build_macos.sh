#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="SOOSTERIA Color Flow"
EXEC_NAME="SoosteriaColorFlow"
BUNDLE_ID="pro.soosteria.colorflow"
VERSION="1.0.0"

BUILD_DIR="$SCRIPT_DIR/build"
DIST_DIR="$SCRIPT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
DMG_STAGE="$BUILD_DIR/dmg_stage"
DMG_OUT="$DIST_DIR/SOOSTERIA_Color_Flow_1.0_macOS.dmg"

echo "========================================================"
echo "  Building SOOSTERIA Color Flow ${VERSION} for macOS"
echo "  Universal Binary (Apple Silicon arm64 + Intel x86_64)"
echo "========================================================"

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$DIST_DIR"

echo "[1/5] Generating AppIcon.icns..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
SRC_ICON="$SCRIPT_DIR/Resources/app_icon_1024.png"

sips -z 16 16     "$SRC_ICON" --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -z 64 64     "$SRC_ICON" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$SRC_ICON" --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_512x512.png"    >/dev/null
cp "$SRC_ICON"                      "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

echo "[2/5] Compiling native Swift binary (arm64 + x86_64)..."
SWIFT_SRC="$SCRIPT_DIR/Sources/main.swift"
FRAMEWORKS=(-framework Cocoa -framework WebKit -framework CoreGraphics -framework UniformTypeIdentifiers)

swiftc -O -swift-version 5 -target arm64-apple-macosx12.0 "$SWIFT_SRC" "${FRAMEWORKS[@]}" -o "$BUILD_DIR/${EXEC_NAME}_arm64"
swiftc -O -swift-version 5 -target x86_64-apple-macosx12.0 "$SWIFT_SRC" "${FRAMEWORKS[@]}" -o "$BUILD_DIR/${EXEC_NAME}_x86_64"

lipo -create \
  "$BUILD_DIR/${EXEC_NAME}_arm64" \
  "$BUILD_DIR/${EXEC_NAME}_x86_64" \
  -output "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"

chmod +x "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"

echo "[3/5] Bundling wallpaper.html and Info.plist..."
cp "$SCRIPT_DIR/Resources/wallpaper.html" "$APP_BUNDLE/Contents/Resources/wallpaper.html"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>ru</string>
  <key>CFBundleDisplayName</key>
  <string>SOOSTERIA Color Flow</string>
  <key>CFBundleExecutable</key>
  <string>${EXEC_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>© 2026 Николай Безгин · SOOSTERIA (www.soosteria.pro)</string>
</dict>
</plist>
EOF

echo "[4/5] Ad-hoc signing .app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "[5/5] Creating macOS DMG installer..."
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

cat > "$DMG_STAGE/Как установить.txt" <<'EOF'
SOOSTERIA Color Flow 1.0 для macOS (Apple Silicon M1–M4 + Intel)
Автор проекта и арт-дирекшн: Николай Безгин · https://www.soosteria.pro

УСТАНОВКА:
1. Перетащите «SOOSTERIA Color Flow.app» в папку «Applications» (Программы).
2. Первый запуск (если macOS покажет предупреждение Gatekeeper о неизвестном разработчике):
   - Откройте папку «Программы» (Applications), нажмите правой кнопкой мыши по «SOOSTERIA Color Flow» и выберите «Открыть» → «Открыть».
   - Либо на macOS Sequoia / новее: после попытки запуска откройте «Системные настройки» → «Конфиденциальность и безопасность» и нажмите «Всё равно открыть».
3. После запуска живые обои появятся строго за ярлыками рабочего стола, а значок управления — в верхней строке меню (Menu Bar).
EOF

hdiutil create \
  -volname "SOOSTERIA Color Flow 1.0" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$DMG_OUT"

echo ""
echo "[DONE] macOS installer created: $DMG_OUT"
ls -lh "$DMG_OUT"
