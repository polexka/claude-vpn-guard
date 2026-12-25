<div align="center">
  <img src="docs/icon.png" width="112" alt="">
  <h1>Claude VPN Guard</h1>
  <p>Quit Claude Desktop when a VPN disconnects.</p>
  <img src="docs/badges.svg" alt="macOS 13+ · Swift · MIT">
  <p><a href="README.ru.md">По-русски</a> · <a href="AUDIT.md">Security notes</a> · <a href="CHANGELOG.md">Release notes</a></p>
  <img src="docs/connected.png" width="320" alt="Connected to the example VPN Alpine">
  <img src="docs/offline.png" width="320" alt="VPN disconnected, protection on">
</div>

Claude VPN Guard sits in the macOS menu bar. Click the shield to see active VPNs. The interface follows your preferred language, with English and Russian available. The panels above use a fictional profile.

> **Save your work before starting.** The guard can force-quit Claude Desktop. It cannot block packets. Traffic may leave your Mac before Claude quits.

## What triggers a quit?

| What macOS reports | What happens |
| --- | --- |
| A VPN connects | Claude stays open. The guard never launches it. |
| One of two active VPNs drops | The current Claude session closes. You can reopen it on the remaining VPN. |
| No active VPN, or the status check fails | The guard requests a quit on every check, including after a relaunch. |
| Claude ignores a quit request | On the next poll, the guard requests forced termination of the same instance, even if a VPN has reconnected. |

The guard reads macOS SystemConfiguration directly and falls back to `scutil --nc list` if needed. It checks about once a second. Only supported profiles visible there count. Short drops between polls, stale “Connected” states, split routing and changes to your public IP can go undetected. Claude Code and browser tabs are outside its scope.

## Try it safely

Build locally with Xcode or Command Line Tools on macOS 13 or later. No third-party packages, network probes or administrator privileges are required. The build runs offline tests without starting the monitor.

```sh
git clone https://github.com/polexka/claude-vpn-guard.git
cd claude-vpn-guard
bash build.sh
"Claude VPN Guard.app/Contents/MacOS/ClaudeVPNGuard" --check-any
```

Check with Claude closed. Expect a positive count when connected and zero when disconnected. If the count is wrong, do not install. The app uses a local ad hoc signature and has no Apple notarization.

## Choose one launch mode

- **One session** — open `Claude VPN Guard.app` and use **Quit VPN Guard** in its menu to stop.
- **Every login** — close any manual copy and run `bash install.sh`. This installs to `~/Applications` and starts a user LaunchAgent immediately. macOS relaunches the guard if it exits. There is a gap before the first check at login.

## Remove or update

Stop the login service before moving its files to Trash. This ends protection.

```sh
agent="$HOME/Library/LaunchAgents/io.github.polexka.ClaudeVPNGuard.plist"
launchctl bootout "gui/$(id -u)" "$agent"
```

Move the plist above and `~/Applications/Claude VPN Guard.app` to Trash. For upgrades, build in a fresh directory and install again. The installer refuses to overwrite an existing installation.

## Privacy and credits

VPN names appear in the menu bar and may be visible during screen sharing. The app keeps profile names and IDs in memory. It sends no telemetry. Redact network details from screenshots and reports.

Independent project, unaffiliated with Anthropic. Based on [Claude VPN Kill Switch](https://github.com/siawash1991/claude-vpn-killswitch/tree/9b67eda7746034f518ca3113540968a41ac404d9) by siawash1991, © 2026 siawash1991, [MIT](LICENSE). The upstream-macos branch preserves the original macOS files for review. Use main for installation.
