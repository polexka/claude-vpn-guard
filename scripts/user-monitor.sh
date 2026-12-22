#!/bin/bash
# User-mode kill switch — no sudo required
# Kills Claude when VPN drops. Weaker than full install but works immediately.
#
# Usage: bash scripts/user-monitor.sh
# Stop: Ctrl+C

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export INSTALL_DIR="$REPO_DIR" CONFIG_FILE="$REPO_DIR/config/settings.conf"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

kill_claude() {
  osascript -e 'tell application "Claude" to quit' 2>/dev/null || true
  sleep 0.5
  pkill -f "/Applications/Claude.app" 2>/dev/null || true
  pkill -f "Library/Application Support/Claude/claude-code/.*/claude" 2>/dev/null || true
}

echo "User-mode monitor (no network block — process kill only)"
echo "For full kill switch run: sudo bash scripts/install.sh"
echo "Watching VPN=$VPN_SERVICE_NAME ..."
echo ""

last=""

while true; do
  # Reload ENABLED from config each loop
  if [[ -f "$CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
  fi
  ENABLED="${ENABLED:-1}"

  if [[ "$ENABLED" != "1" ]]; then
    last="paused"
    sleep "$POLL_INTERVAL"
    continue
  fi

  state=$(vpn_fully_connected && echo connected || echo disconnected)

  if [[ "$state" == "disconnected" && "$last" != "disconnected" ]]; then
    log "USER-MODE: VPN down — quitting Claude"
    kill_claude
    notify_user "Claude Kill Switch" "VPN قطع شد — Claude بسته شد (حالت موقت)"
  elif [[ "$state" == "connected" && "$last" == "disconnected" ]]; then
    notify_user "Claude Kill Switch" "VPN وصل شد — می‌توانی Claude را باز کنی"
  fi

  last="$state"
  sleep "$POLL_INTERVAL"
done
