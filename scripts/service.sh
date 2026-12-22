#!/bin/bash
# Service control for menu bar app and CLI

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="/usr/local/lib/claude-vpn-killswitch"
SYSTEM_LABEL="com.claude.vpn.killswitch"
USER_LABEL="com.claude.vpn.killswitch.user"
UID_NUM="$(id -u)"
USER_SUPPORT_DIR="$HOME/Library/Application Support/Claude VPN Kill Switch"
USER_PLIST="$USER_SUPPORT_DIR/com.claude.vpn.killswitch.user.plist"

ensure_user_plist() {
  mkdir -p "$USER_SUPPORT_DIR"
  cat >"$USER_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$USER_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$REPO_DIR/scripts/user-monitor.sh</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>/tmp/claude-vpn-killswitch-user.log</string>
  <key>StandardErrorPath</key>
  <string>/tmp/claude-vpn-killswitch-user.log</string>
</dict>
</plist>
EOF
}

config_path() {
  if [[ -f "$INSTALL_DIR/config/settings.conf" ]]; then
    echo "$INSTALL_DIR/config/settings.conf"
  else
    echo "$REPO_DIR/config/settings.conf"
  fi
}

read_setting() {
  local key="$1"
  local file
  file=$(config_path)
  grep -E "^${key}=" "$file" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '"'
}

write_setting() {
  local key="$1"
  local value="$2"
  local file
  file=$(config_path)
  if grep -qE "^${key}=" "$file"; then
    sed -i '' "s|^${key}=.*|${key}=${value}|" "$file"
  else
    echo "${key}=${value}" >>"$file"
  fi
}

user_running() {
  launchctl print "gui/$UID_NUM/$USER_LABEL" 2>/dev/null | grep -q "state = running"
}

system_running() {
  launchctl print "system/$SYSTEM_LABEL" 2>/dev/null | grep -q "state = running"
}

cmd="${1:-status}"

case "$cmd" in
  status)
    echo "enabled=$(read_setting ENABLED)"
    echo "mode=$({ system_running && echo full; } || { user_running && echo user; } || echo off)"
    echo "vpn=$("$REPO_DIR/scripts/vpn-status.sh" 2>/dev/null && echo connected || echo disconnected)"
    echo "config=$(config_path)"
    ;;
  enable)
    write_setting ENABLED 1
    if system_running || [[ -f "/Library/LaunchDaemons/$SYSTEM_LABEL.plist" ]]; then
      echo "full mode already installed"
    elif ! user_running; then
      ensure_user_plist
      launchctl bootstrap "gui/$UID_NUM" "$USER_PLIST" 2>/dev/null || launchctl kickstart -k "gui/$UID_NUM/$USER_LABEL" 2>/dev/null || true
    fi
    echo "enabled"
    ;;
  disable)
    write_setting ENABLED 0
    echo "disabled"
    ;;
  start-user)
    write_setting ENABLED 1
    ensure_user_plist
    launchctl bootout "gui/$UID_NUM/$USER_LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$UID_NUM" "$USER_PLIST"
    echo "user mode started"
    ;;
  stop-user)
    launchctl bootout "gui/$UID_NUM/$USER_LABEL" 2>/dev/null || true
    echo "user mode stopped"
    ;;
  install-full)
    exec sudo bash "$REPO_DIR/scripts/install.sh"
    ;;
  uninstall-full)
    exec sudo bash "$REPO_DIR/scripts/uninstall.sh"
    ;;
  *)
    echo "Usage: service.sh {status|enable|disable|start-user|stop-user|install-full|uninstall-full}"
    exit 1
    ;;
esac
