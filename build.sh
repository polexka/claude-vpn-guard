#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-Claude VPN Guard.app}"
if [[ -e "$app" || -L "$app" ]]; then
  echo "Output already exists. Choose a new path." >&2
  exit 1
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude VPN Guard</string>
  <key>CFBundleExecutable</key><string>ClaudeVPNGuard</string>
  <key>CFBundleIdentifier</key><string>io.github.polexka.ClaudeVPNGuard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.0</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
bin="$app/Contents/MacOS/ClaudeVPNGuard"
MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/swiftc -O -warnings-as-errors Guard.swift -o "$bin"
"$bin" --self-test
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
