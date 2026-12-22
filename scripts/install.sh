#!/bin/bash
# Install Claude VPN Kill Switch (requires sudo)

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="/usr/local/lib/claude-vpn-killswitch"
PLIST_DST="/Library/LaunchDaemons/com.claude.vpn.killswitch.plist"
LOG_FILE="/var/log/claude-vpn-killswitch.log"
CURRENT_USER="${SUDO_USER:-$(whoami)}"

if [[ "$EUID" -ne 0 ]]; then
  echo "Run with sudo: sudo bash $0"
  exit 1
fi

echo "==> Installing Claude VPN Kill Switch"
echo "    User: $CURRENT_USER"
echo "    Source: $REPO_DIR"

# Stop existing service if running
if launchctl list 2>/dev/null | grep -q "com.claude.vpn.killswitch"; then
  launchctl bootout system "$PLIST_DST" 2>/dev/null || true
fi

# Install files
rm -rf "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR"/{scripts,config}
cp -R "$REPO_DIR/scripts/"* "$INSTALL_DIR/scripts/"
cp -R "$REPO_DIR/config/"* "$INSTALL_DIR/config/"

# Set target user in config
sed -i '' "s/^TARGET_USER=\".*\"/TARGET_USER=\"$CURRENT_USER\"/" "$INSTALL_DIR/config/settings.conf"

chmod +x "$INSTALL_DIR/scripts/"*.sh
chmod 644 "$INSTALL_DIR/config/"*
chmod 755 "$INSTALL_DIR" "$INSTALL_DIR/scripts" "$INSTALL_DIR/config"

# Log file
touch "$LOG_FILE"
chmod 644 "$LOG_FILE"

# Install launchd daemon
cp "$REPO_DIR/launchd/com.claude.vpn.killswitch.plist" "$PLIST_DST"
chmod 644 "$PLIST_DST"
chown root:wheel "$PLIST_DST"

# Enable pf (anchor-only; does not replace system rules)
if ! pfctl -s info 2>/dev/null | grep -q "Status: Enabled"; then
  echo "==> Enabling packet filter (pf)"
  pfctl -e 2>/dev/null || true
fi

# Initial state: if VPN connected, allow; else block
echo "==> Setting initial state"
if "$INSTALL_DIR/scripts/vpn-status.sh" >/dev/null 2>&1; then
  "$INSTALL_DIR/scripts/unblock.sh"
else
  "$INSTALL_DIR/scripts/block.sh"
fi

# Start daemon
echo "==> Starting launchd service"
launchctl bootstrap system "$PLIST_DST"
launchctl enable system/com.claude.vpn.killswitch 2>/dev/null || true

echo ""
echo "✅ Installation complete!"
echo ""
echo "Status:"
launchctl print system/com.claude.vpn.killswitch 2>/dev/null | grep -E "state =|pid =" || true
echo ""
echo "Log: tail -f $LOG_FILE"
echo "Test VPN status: $INSTALL_DIR/scripts/vpn-status.sh && echo OK || echo BLOCKED"
