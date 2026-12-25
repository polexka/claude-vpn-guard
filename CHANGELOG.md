# Claude VPN Guard 1.3.1

First release candidate for distribution. macOS 13 or later. The prebuilt ZIP targets Apple silicon. Intel users can build from source.

- The menu reads VPN state from SystemConfiguration, avoiding a subprocess timeout under heavy load. A failed read falls back to scutil.
- English and Russian menu panels follow macOS language preferences.
- A new app icon and a menu panel show active connections and login mode.
- The guard closes Claude Desktop if any observed VPN disconnects. It keeps checking while offline.
- The build runs 39 offline checks for parsing, transitions and localization.

**Before starting**, save your work. The guard can force-quit Claude and cannot prevent network leaks. The local build is ad hoc signed and has no Apple notarization. Prefer building from source. Live VPN loss, forced termination and reboot recovery still need end-to-end testing.

See README.md for installation, removal and privacy notes. MIT license retained from siawash1991.
