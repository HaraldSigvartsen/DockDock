#!/bin/zsh
set -eu -o pipefail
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
# Sign with the local certificate from Tools/setup-signing.sh when it exists, so macOS keeps permissions
# (Accessibility …) across rebuilds; otherwise ad hoc, and macOS may ask for permissions again after each build.
KC="$HOME/.dockdock-signing/signing.keychain-db"
if [[ -f "$KC" && -f "$HOME/.dockdock-signing/keychain-password" ]]; then
  security unlock-keychain -p "$(cat "$HOME/.dockdock-signing/keychain-password")" "$KC"
  codesign --force --deep --keychain "$KC" --sign "DockDock Local Signing" $APP
else
  codesign --force --deep --sign - $APP
fi
# Fail loudly if what the Homebrew cask promises (Apple silicon, a valid bundle) isn't what was built.
plutil -lint $APP/Contents/Info.plist >/dev/null
[[ "$(lipo -archs $APP/Contents/MacOS/DockDock)" == "arm64" ]] || { echo "error: the binary is not arm64-only" >&2; exit 1; }
codesign --verify --deep --strict $APP
echo "Built $APP"
