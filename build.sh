#!/bin/zsh
# Builds Daftar.app and puts it in your own Applications folder. Needs only Apple's command line tools.
set -e
cd "$(dirname "$0")"; App=build/Daftar.app; rm -rf build; mkdir -p $App/Contents/MacOS $App/Contents/Resources
swiftc -O -j8 -swift-version 5 -module-name Daftar -target arm64-apple-macosx14.0 Sources/*.swift -o $App/Contents/MacOS/Daftar
cp Sources/Shaders.metal $App/Contents/Resources/
$App/Contents/MacOS/Daftar --icon build/Daftar.iconset && iconutil -c icns build/Daftar.iconset -o $App/Contents/Resources/Daftar.icns
cat > $App/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.daftar.office</string>
  <key>CFBundleName</key><string>Daftar</string>
  <key>CFBundleExecutable</key><string>Daftar</string>
  <key>CFBundleIconFile</key><string>Daftar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.1</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSDesktopFolderUsageDescription</key><string>Projects on your Desktop work in this office too.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Projects in Documents work in this office too.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Projects and songs in Downloads show up in this office too.</string>
  <key>NSAppleEventsUsageDescription</key><string>The radio on the shelf can play and pause Spotify.</string>
</dict></plist>
P
codesign --force -s - $App 2>/dev/null
[ "$1" = "--stay" ] || { mkdir -p ~/Applications; rm -rf ~/Applications/Daftar.app; cp -R $App ~/Applications/; echo "Installed in ~/Applications/Daftar.app"; }
