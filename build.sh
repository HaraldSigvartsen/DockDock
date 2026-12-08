#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=build/DockDock.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift Sources/Widgets/*.swift -o $APP/Contents/MacOS/DockDock
cp Resources/Info.plist $APP/Contents/Info.plist
# icon
mkdir -p build/icon.iconset
swift Tools/make_icon.swift build/icon1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon1024.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon1024.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o $APP/Contents/Resources/AppIcon.icns
codesign --force --deep --sign - $APP
echo "Built $APP"
