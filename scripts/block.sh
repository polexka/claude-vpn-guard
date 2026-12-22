#!/bin/bash
# Activate kill switch: block Claude network access

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export INSTALL_DIR CONFIG_FILE="${INSTALL_DIR}/config/settings.conf"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

block_pf() {
  pfctl -a "$PF_ANCHOR" -f "$INSTALL_DIR/config/pf.rules" 2>/dev/null || true
  pfctl -e 2>/dev/null || true
  pfctl -a "$PF_ANCHOR" -F all 2>/dev/null || true
  pfctl -a "$PF_ANCHOR" -f "$INSTALL_DIR/config/pf.rules"
}

block_apps() {
  "$SOCKETFILTERFW" --setglobalstate on >/dev/null 2>&1 || true

  local bin
  while IFS= read -r bin; do
    [[ -f "$bin" ]] || continue
    "$SOCKETFILTERFW" --add "$bin" >/dev/null 2>&1 || true
    "$SOCKETFILTERFW" --blockapp "$bin" >/dev/null 2>&1 || true
  done < <(all_claude_binaries)

  if [[ -d "${CLAUDE_APP:-/Applications/Claude.app}" ]]; then
    "$SOCKETFILTERFW" --add "$CLAUDE_APP" >/dev/null 2>&1 || true
    "$SOCKETFILTERFW" --blockapp "$CLAUDE_APP" >/dev/null 2>&1 || true
  fi
}

kill_claude_processes() {
  [[ "$KILL_PROCESSES_ON_BLOCK" == "1" ]] || return 0

  # Graceful quit of main app first
  osascript -e 'tell application "Claude" to quit' 2>/dev/null || true
  sleep 1

  # Force kill remaining Claude-related processes
  pkill -f "/Applications/Claude.app" 2>/dev/null || true
  pkill -f "Library/Application Support/Claude/claude-code/.*/claude" 2>/dev/null || true
}

main() {
  log "BLOCK: VPN down — activating kill switch"
  block_pf
  block_apps
  kill_claude_processes
  write_state "blocked"
  notify_user "Claude Kill Switch" "VPN قطع شد — دسترسی Claude مسدود شد"
  log "BLOCK: complete"
}

main "$@"
