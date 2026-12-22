#!/bin/bash
set -euo pipefail

APP_NAME="Claude Kill Switch"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/app/build"
SRC_DIR="$ROOT/app/Sources"
APP_BUNDLE="/Applications/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"

echo "==> Building menu bar app"
mkdir -p "$BUILD_DIR"

swiftc \
  -O \
  -framework AppKit \
  -framework Foundation \
  -o "$BUILD_DIR/ClaudeKillSwitch" \
  "$SRC_DIR/KillSwitchBackend.swift" \
  "$SRC_DIR/MenuBarIcon.swift" \
  "$SRC_DIR/SettingsWindowController.swift" \
  "$SRC_DIR/AppDelegate.swift" \
  "$SRC_DIR/main.swift"

echo "==> Installing to $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$CONTENTS/Resources"
cp "$BUILD_DIR/ClaudeKillSwitch" "$MACOS/ClaudeKillSwitch"
cp "$ROOT/app/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/app/Resources/"*.png "$CONTENTS/Resources/" 2>/dev/null || true
cp "$ROOT/app/Resources/AppIcon.icns" "$CONTENTS/Resources/" 2>/dev/null || true

BUNDLE_REPO="$CONTENTS/Resources/claude-vpn-killswitch"
rm -rf "$BUNDLE_REPO"
mkdir -p "$BUNDLE_REPO"
cp -R "$ROOT/scripts" "$ROOT/config" "$ROOT/launchd" "$BUNDLE_REPO/"
chmod +x "$MACOS/ClaudeKillSwitch"

# LaunchAgent to start app at login
PLIST="$HOME/Library/LaunchAgents/com.claude.vpn.killswitch.app.plist"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.claude.vpn.killswitch.app</string>
  <key>ProgramArguments</key>
  <array>
    <string>$MACOS/ClaudeKillSwitch</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/com.claude.vpn.killswitch.app" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$PLIST"

echo "✅ Installed: $APP_BUNDLE"
echo "   Menu bar icon should appear now (shield)."
