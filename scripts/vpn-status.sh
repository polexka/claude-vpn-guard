#!/bin/bash
# Print VPN status: connected | disconnected

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export INSTALL_DIR CONFIG_FILE="${INSTALL_DIR}/config/settings.conf"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if vpn_fully_connected; then
  echo "connected"
  exit 0
fi

echo "disconnected"
exit 1
