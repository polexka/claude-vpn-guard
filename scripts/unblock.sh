#!/bin/bash
# Deactivate kill switch: allow Claude network access

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export INSTALL_DIR CONFIG_FILE="${INSTALL_DIR}/config/settings.conf"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

unblock_pf() {
  pfctl -a "$PF_ANCHOR" -F all 2>/dev/null || true
}

unblock_apps() {
  local bin
  while IFS= read -r bin; do
    [[ -f "$bin" ]] || continue
    "$SOCKETFILTERFW" --unblockapp "$bin" >/dev/null 2>&1 || true
  done < <(all_claude_binaries)

  if [[ -d "${CLAUDE_APP:-/Applications/Claude.app}" ]]; then
    "$SOCKETFILTERFW" --unblockapp "$CLAUDE_APP" >/dev/null 2>&1 || true
  fi
}

main() {
  log "UNBLOCK: VPN up — allowing Claude"
  unblock_pf
  unblock_apps
  write_state "allowed"
  notify_user "Claude Kill Switch" "VPN وصل شد — دسترسی Claude آزاد شد"
  log "UNBLOCK: complete"
}

main "$@"
