#!/bin/bash
set -e
cd "$(dirname "$0")"
command -v swiftc >/dev/null || { echo "先执行: xcode-select --install"; exit 1; }

APP="HEIC转JPG.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 src/main.swift -o "$APP/Contents/MacOS/heic2jpg"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>heic2jpg</string>
  <key>CFBundleIdentifier</key><string>local.jiuqi.heic2jpg</string>
  <key>CFBundleName</key><string>HEIC转JPG</string>
  <key>CFBundleDisplayName</key><string>HEIC 转 JPG</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

# 图标
TMP=$(mktemp -d)
"$APP/Contents/MacOS/heic2jpg" --makeicon "$TMP/icon.png"
mkdir -p "$TMP/AppIcon.iconset"
for s in 16 32 64 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$TMP"

codesign --force --deep -s - "$APP" 2>/dev/null || true
echo "Built: $(pwd)/$APP"
echo "Install: cp -R \"$APP\" /Applications/"
