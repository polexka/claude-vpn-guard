#!/bin/bash
# Uninstall Claude VPN Kill Switch (requires sudo)

set -euo pipefail

INSTALL_DIR="/usr/local/lib/claude-vpn-killswitch"
PLIST_DST="/Library/LaunchDaemons/com.claude.vpn.killswitch.plist"
PF_ANCHOR="com.claude.vpn.killswitch"

if [[ "$EUID" -ne 0 ]]; then
  echo "Run with sudo: sudo bash $0"
  exit 1
fi

echo "==> Stopping service"
launchctl bootout system "$PLIST_DST" 2>/dev/null || true

echo "==> Removing pf anchor rules"
pfctl -a "$PF_ANCHOR" -F all 2>/dev/null || true

echo "==> Unblocking Claude apps"
if [[ -f "$INSTALL_DIR/scripts/unblock.sh" ]]; then
  "$INSTALL_DIR/scripts/unblock.sh" 2>/dev/null || true
fi

echo "==> Removing files"
rm -f "$PLIST_DST"
rm -rf "$INSTALL_DIR"
rm -f /var/run/claude-vpn-killswitch.state

echo "✅ Uninstalled. Log kept at /var/log/claude-vpn-killswitch.log"
