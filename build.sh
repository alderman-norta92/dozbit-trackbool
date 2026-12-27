#!/bin/zsh
# Builds build/Dozbit.app (menu-bar app, no Dock icon) and optionally runs it.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/Dozbit.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
cp .build/release/Dozbit $APP/Contents/MacOS/Dozbit
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>studio.darkroom.dozbit</string>
  <key>CFBundleName</key><string>Dozbit</string>
  <key>CFBundleExecutable</key><string>Dozbit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - $APP
echo "Built $APP"
[[ "$1" == "run" ]] && open $APP
exit 0
