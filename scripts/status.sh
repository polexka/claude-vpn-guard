#!/bin/bash
# Quick status check (no sudo required for VPN check)

set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="/usr/local/lib/claude-vpn-killswitch"
CONFIG="${INSTALL_DIR}/config/settings.conf"

if [[ ! -f "$CONFIG" ]]; then
  CONFIG="$REPO_DIR/config/settings.conf"
  SCRIPTS="$REPO_DIR/scripts"
else
  SCRIPTS="$INSTALL_DIR/scripts"
fi

export INSTALL_DIR CONFIG_FILE="$CONFIG"
# shellcheck source=lib.sh
source "$SCRIPTS/lib.sh"

echo "=== Claude VPN Kill Switch ==="
echo "VPN service: $VPN_SERVICE_NAME"
echo "VPN interface: $VPN_INTERFACE"
echo ""

if vpn_scutil_connected; then
  echo "scutil status: Connected ✓"
else
  echo "scutil status: Disconnected ✗"
fi

if vpn_interface_up; then
  echo "Interface $VPN_INTERFACE: UP ✓"
else
  echo "Interface $VPN_INTERFACE: DOWN ✗"
fi

if vpn_default_route_ok; then
  echo "Default route via VPN: YES ✓"
else
  echo "Default route via VPN: NO ✗"
  route -n get default 2>/dev/null | awk '/interface:/{print "  (current: "$2")"}'
fi

echo ""
if vpn_fully_connected; then
  echo "Overall: VPN OK — Claude should be ALLOWED"
else
  echo "Overall: VPN DOWN — Claude should be BLOCKED"
fi

if [[ -f /var/run/claude-vpn-killswitch.state ]]; then
  echo "Kill switch state: $(cat /var/run/claude-vpn-killswitch.state)"
fi

if launchctl print system/com.claude.vpn.killswitch 2>/dev/null | grep -q "state = running"; then
  echo "Daemon: running ✓"
else
  echo "Daemon: not running (install with sudo scripts/install.sh)"
fi
