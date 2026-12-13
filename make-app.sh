#!/bin/bash
# LinkDisplay.app を作って「アプリケーション」フォルダに入れる
set -euo pipefail
cd "$(dirname "$0")"

echo "▶ ビルド中…"
swift build -c release

APP="build/LinkDisplay.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/LinkDisplay "$APP/Contents/MacOS/LinkDisplay"

echo "▶ アイコンを用意中…"
# アイコンの絵は Assets/ の PNG（Mac 用 1024px と、iPhone のホーム画面用）
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Assets/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Assets/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp Assets/AppIcon.png Assets/apple-touch-icon.png Assets/icon-512.png "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>LinkDisplay</string>
  <key>CFBundleDisplayName</key><string>LinkDisplay</string>
  <key>CFBundleIdentifier</key><string>local.linkdisplay.app</string>
  <key>CFBundleExecutable</key><string>LinkDisplay</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.8</string>
  <key>CFBundleVersion</key><string>8</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>iPhone に画面を送るためにローカルネットワークを使います。</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

# 起動中なら終了してから入れ替える
pkill -x LinkDisplay 2>/dev/null && sleep 1 || true

DEST="/Applications"
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
rm -rf "$DEST/LinkDisplay.app"
ditto "$APP" "$DEST/LinkDisplay.app"

echo ""
echo "✅ $DEST/LinkDisplay.app に入れました"
echo "   Launchpad や Spotlight（⌘+スペース →「LinkDisplay」）から起動できます"
echo ""
open "$DEST/LinkDisplay.app"
