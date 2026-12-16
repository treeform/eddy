#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
bundle=bin/Eddy.app
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
nim c -d:release -o:bin/eddy src/eddy.nim
cp bin/eddy "$contents/MacOS/eddy.new"
mv "$contents/MacOS/eddy.new" "$contents/MacOS/eddy"
cp LICENSE data/OFL-*.txt "$contents/Resources/"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.treeform.eddy</string>
  <key>CFBundleName</key><string>Eddy</string>
  <key>CFBundleExecutable</key><string>eddy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
