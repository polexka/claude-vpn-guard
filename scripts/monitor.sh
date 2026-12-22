#!/bin/bash
# Main monitor loop — watches V2Box VPN and toggles kill switch

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export INSTALL_DIR CONFIG_FILE="${INSTALL_DIR}/config/settings.conf"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

current_vpn_state() {
  if vpn_fully_connected; then
    echo "connected"
  else
    echo "disconnected"
  fi
}

main() {
  log "Monitor started (VPN=$VPN_SERVICE_NAME, iface=$VPN_INTERFACE, user=$TARGET_USER)"
  local last_state=""
  last_state=$(read_state)

  while true; do
    if [[ "$ENABLED" != "1" ]]; then
      if [[ "$last_state" != "paused" ]]; then
        "$SCRIPT_DIR/unblock.sh"
        last_state="paused"
      fi
      sleep "$POLL_INTERVAL"
      continue
    fi

    local state
    state=$(current_vpn_state)

    if [[ "$state" != "$last_state" ]]; then
      if [[ "$state" == "connected" ]]; then
        "$SCRIPT_DIR/unblock.sh"
      else
        "$SCRIPT_DIR/block.sh"
      fi
      last_state="$state"
    fi

    sleep "$POLL_INTERVAL"
  done
}

main "$@"
