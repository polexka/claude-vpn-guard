import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let backend = KillSwitchBackend.shared
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var settingsController: SettingsWindowController?
    private var refreshTimer: Timer?

    private let vpnStatusItem = NSMenuItem()
    private let modeStatusItem = NSMenuItem()
    private let enabledToggleItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = MenuBarIcon.image(for: .idle)
            button.image?.isTemplate = false
            button.toolTip = "Claude VPN Kill Switch"
        }

        buildMenu()
        refreshStatus()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }

        // Ensure user-mode monitor is running if enabled
        let config = backend.loadConfig()
        if config.enabled {
            backend.startUserMode()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
    }

    private func buildMenu() {
        menu = NSMenu()

        vpnStatusItem.isEnabled = false
        modeStatusItem.isEnabled = false
        menu.addItem(vpnStatusItem)
        menu.addItem(modeStatusItem)
        menu.addItem(.separator())

        enabledToggleItem.target = self
        enabledToggleItem.action = #selector(toggleEnabled)
        menu.addItem(enabledToggleItem)

        let settingsItem = NSMenuItem(title: "تنظیمات…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let logItem = NSMenuItem(title: "مشاهده لاگ", action: #selector(openLog), keyEquivalent: "l")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())

        let installItem = NSMenuItem(title: "نصب حالت کامل (sudo)…", action: #selector(installFull), keyEquivalent: "")
        installItem.target = self
        menu.addItem(installItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "خروج", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func refreshStatus() {
        let status = backend.fetchStatus()
        let config = backend.loadConfig()

        let vpnText = status.vpnConnected ? "وصل ✓" : "قطع ✗"
        vpnStatusItem.title = "VPN (\(config.vpnServiceName)): \(vpnText)"

        let modeText: String
        switch status.mode {
        case .full: modeText = "کامل"
        case .user: modeText = "کاربر"
        case .off: modeText = "خاموش"
        }
        modeStatusItem.title = "Kill Switch: \(config.enabled ? "فعال" : "متوقف") | حالت: \(modeText)"

        enabledToggleItem.title = config.enabled ? "⏸ توقف Kill Switch" : "▶️ فعال‌سازی Kill Switch"

        updateIcon(status: status, enabled: config.enabled)
    }

    private func updateIcon(status: KillSwitchStatus, enabled: Bool) {
        guard let button = statusItem.button else { return }

        let iconState: MenuBarIconState
        if !enabled {
            iconState = .off
        } else if status.vpnConnected {
            iconState = .active
        } else {
            iconState = .blocked
        }

        button.image = MenuBarIcon.image(for: iconState)
        button.image?.isTemplate = false
    }

    @objc private func toggleEnabled() {
        let config = backend.loadConfig()
        let newValue = !config.enabled
        backend.setEnabled(newValue)
        refreshStatus()
    }

    @objc private func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.reloadFields()
        settingsController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: backend.logPath))
    }

    @objc private func installFull() {
        backend.installFullMode { ok, message in
            let alert = NSAlert()
            alert.messageText = ok ? "نصب کامل" : "خطا"
            alert.informativeText = message
            alert.runModal()
            self.refreshStatus()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
