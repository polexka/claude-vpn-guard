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
icons=$(mktemp -d)
trap 'rm -rf "$icons"' EXIT
setdir="$icons/Guard.iconset"
mkdir "$setdir"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    px=$((size * scale))
    /usr/bin/sips -z "$px" "$px" docs/icon.png --out "$setdir/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
/usr/bin/iconutil -c icns "$setdir" -o "$app/Contents/Resources/Guard.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude VPN Guard</string>
  <key>CFBundleExecutable</key><string>ClaudeVPNGuard</string>
  <key>CFBundleIdentifier</key><string>io.github.polexka.ClaudeVPNGuard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3.1</string>
  <key>CFBundleVersion</key><string>5</string>
  <key>CFBundleIconFile</key><string>Guard.icns</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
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
