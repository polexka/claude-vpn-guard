#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$EUID" != 0 ]] || exit 1
label=io.github.polexka.ClaudeVPNGuard
domain="gui/$UID"
dest="$HOME/Applications/Claude VPN Guard.app"
agent="$HOME/Library/LaunchAgents/$label.plist"
source_app="${1:-Claude VPN Guard.app}"
exe=Contents/MacOS/ClaudeVPNGuard
[[ ! -e "$dest" && ! -L "$dest" && ! -e "$agent" && ! -L "$agent" ]] || {
    echo 'Existing installation found. Remove it before installing.' >&2
    exit 1
}
/usr/bin/codesign --verify --strict "$source_app"
if /usr/bin/pgrep -x Claude >/dev/null && ! "$source_app/$exe" --check-any; then
    echo 'Save work and quit Claude or connect a VPN before installing.' >&2
    exit 1
fi
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
/usr/bin/ditto "$source_app" "$dest"
/usr/bin/codesign --verify --strict "$dest"
/usr/bin/plutil -create xml1 "$agent"
/usr/bin/plutil -insert Label -string "$label" "$agent"
/usr/bin/plutil -insert ProgramArguments -array "$agent"
/usr/bin/plutil -insert ProgramArguments.0 -string "$dest/$exe" "$agent"
/usr/bin/plutil -insert ProgramArguments.1 -string '--menu' "$agent"
/usr/bin/plutil -insert ProgramArguments.2 -string '--managed' "$agent"
/usr/bin/plutil -insert RunAtLoad -bool YES "$agent"
/usr/bin/plutil -insert KeepAlive -bool YES "$agent"
/usr/bin/plutil -insert LimitLoadToSessionType -string Aqua "$agent"
/usr/bin/plutil -lint "$agent"
/bin/launchctl bootstrap "$domain" "$agent"
