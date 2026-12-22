#!/bin/bash
# Shared helpers for Claude VPN Kill Switch

set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-/usr/local/lib/claude-vpn-killswitch}"
CONFIG_FILE="${CONFIG_FILE:-$INSTALL_DIR/settings.conf}"

if [[ -f "$CONFIG_FILE" ]]; then
  # shellcheck source=/dev/null
  source "$CONFIG_FILE"
fi

TARGET_USER="${TARGET_USER:-$(whoami)}"
ENABLED="${ENABLED:-1}"
POLL_INTERVAL="${POLL_INTERVAL:-2}"
VPN_SERVICE_NAME="${VPN_SERVICE_NAME:-V2BOX}"
VPN_INTERFACE="${VPN_INTERFACE:-utun4}"
REQUIRE_VPN_DEFAULT_ROUTE="${REQUIRE_VPN_DEFAULT_ROUTE:-1}"
NOTIFY="${NOTIFY:-1}"
KILL_PROCESSES_ON_BLOCK="${KILL_PROCESSES_ON_BLOCK:-1}"
LOG_FILE="${LOG_FILE:-/var/log/claude-vpn-killswitch.log}"
PF_ANCHOR="com.claude.vpn.killswitch"
STATE_FILE="/var/run/claude-vpn-killswitch.state"
SOCKETFILTERFW="/usr/libexec/ApplicationFirewall/socketfilterfw"

log() {
  local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$msg"
  if [[ -w "$LOG_FILE" ]] || [[ -w "$(dirname "$LOG_FILE")" ]]; then
    echo "$msg" >>"$LOG_FILE" 2>/dev/null || true
  fi
}

notify_user() {
  local title="$1"
  local message="$2"
  [[ "$NOTIFY" == "1" ]] || return 0
  sudo -u "$TARGET_USER" osascript -e "display notification \"$message\" with title \"$title\"" 2>/dev/null || true
}

vpn_scutil_connected() {
  local status
  status=$(scutil --nc status "$VPN_SERVICE_NAME" 2>/dev/null | head -1 || true)
  [[ "$status" == "Connected" ]]
}

vpn_interface_up() {
  ifconfig "$VPN_INTERFACE" >/dev/null 2>&1
}

vpn_default_route_ok() {
  [[ "$REQUIRE_VPN_DEFAULT_ROUTE" == "1" ]] || return 0
  local iface
  iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')
  [[ "$iface" == "$VPN_INTERFACE" ]]
}

vpn_fully_connected() {
  vpn_scutil_connected && vpn_interface_up && vpn_default_route_ok
}

discover_claude_code_binaries() {
  local pattern="${CLAUDE_CODE_GLOB:-$HOME/Library/Application Support/Claude/claude-code/*/claude.app/Contents/MacOS/claude}"
  [[ -n "$pattern" ]] || return 0
  # shellcheck disable=SC2086
  ls $pattern 2>/dev/null || true
}

all_claude_binaries() {
  local bin
  if [[ -n "${CLAUDE_BINARIES:-}" ]]; then
    for bin in "${CLAUDE_BINARIES[@]}"; do
      [[ -f "$bin" ]] && echo "$bin"
    done
  fi
  discover_claude_code_binaries
}

read_state() {
  [[ -f "$STATE_FILE" ]] && cat "$STATE_FILE" || echo "unknown"
}

write_state() {
  echo "$1" >"$STATE_FILE"
}
