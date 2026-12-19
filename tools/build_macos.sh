#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
bundle=bin/Eddy.app
contents="$bundle/Contents"
iconset=bin/Eddy.iconset
mkdir -p "$contents/MacOS" "$contents/Resources" "$iconset"
nim c -d:release -o:bin/eddy src/eddy.nim
cp bin/eddy "$contents/MacOS/Eddy.new"
# Remove the old lowercase name even on case-insensitive volumes.
rm -f "$contents/MacOS/eddy"
mv "$contents/MacOS/Eddy.new" "$contents/MacOS/Eddy"
cp LICENSE data/OFL-*.txt "$contents/Resources/"
cp data/languages/LICENSE.txt "$contents/Resources/CrimsonEditor-LICENSE.txt"
for size in 16 32 128 256 512; do
  icon="$iconset/icon_${size}x${size}"
  retina=$((size * 2))
  sips -z "$size" "$size" data/app-icon.png --out "$icon.png" >/dev/null
  sips -z "$retina" "$retina" data/app-icon.png --out "$icon@2x.png" >/dev/null
done
iconutil -c icns -o "$contents/Resources/Eddy.icns" "$iconset"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.treeform.eddy</string>
  <key>CFBundleName</key><string>Eddy</string>
  <key>CFBundleDisplayName</key><string>Eddy</string>
  <key>CFBundleExecutable</key><string>Eddy</string>
  <key>CFBundleIconFile</key><string>Eddy.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
