import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let backend = KillSwitchBackend.shared
    private var config: KillSwitchConfig

    private let enabledSwitch = NSSwitch()
    private let vpnNameField = NSTextField(string: "")
    private let vpnInterfaceField = NSTextField(string: "")
    private let defaultRouteSwitch = NSSwitch()
    private let killProcessSwitch = NSSwitch()
    private let notifySwitch = NSSwitch()
    private let pollField = NSTextField(string: "2")
    private let statusLabel = NSTextField(labelWithString: "")

    init() {
        config = backend.loadConfig()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Claude Kill Switch — تنظیمات"
        window.center()
        super.init(window: window)
        window.delegate = self
        setupUI()
        reloadFields()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
        ])

        stack.addArrangedSubview(makeRow(title: "Kill Switch فعال", control: enabledSwitch))
        stack.addArrangedSubview(makeRow(title: "نام VPN (V2BOX)", control: sizedField(vpnNameField, width: 180)))
        stack.addArrangedSubview(makeRow(title: "اینترفیس VPN (utun4)", control: sizedField(vpnInterfaceField, width: 100)))
        stack.addArrangedSubview(makeRow(title: "مسیر پیش‌فرض از VPN", control: defaultRouteSwitch))
        stack.addArrangedSubview(makeRow(title: "بستن Claude وقتی VPN قطع شد", control: killProcessSwitch))
        stack.addArrangedSubview(makeRow(title: "نوتیفیکیشن", control: notifySwitch))
        stack.addArrangedSubview(makeRow(title: "فاصله بررسی (ثانیه)", control: sizedField(pollField, width: 60)))

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 0
        statusLabel.preferredMaxLayoutWidth = 420
        stack.addArrangedSubview(statusLabel)

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 10

        let saveButton = NSButton(title: "ذخیره", target: self, action: #selector(saveTapped))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"

        let installButton = NSButton(title: "نصب حالت کامل…", target: self, action: #selector(installTapped))
        installButton.bezelStyle = .rounded

        let openLogButton = NSButton(title: "مشاهده لاگ", target: self, action: #selector(openLogTapped))
        openLogButton.bezelStyle = .rounded

        buttonRow.addArrangedSubview(saveButton)
        buttonRow.addArrangedSubview(installButton)
        buttonRow.addArrangedSubview(openLogButton)
        stack.addArrangedSubview(buttonRow)

        let hint = NSTextField(wrappingLabelWithString:
            "حالت کاربر: بستن Claude بدون sudo.\nحالت کامل: بلاک شبکه + فایروال (نیاز به نصب با sudo)."
        )
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(hint)
    }

    private func makeRow(title: String, control: NSView) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .centerY

        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true

        row.addArrangedSubview(label)
        row.addArrangedSubview(control)
        return row
    }

    private func sizedField(_ field: NSTextField, width: CGFloat) -> NSTextField {
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return field
    }

    func reloadFields() {
        config = backend.loadConfig()
        enabledSwitch.state = config.enabled ? .on : .off
        vpnNameField.stringValue = config.vpnServiceName
        vpnInterfaceField.stringValue = config.vpnInterface
        defaultRouteSwitch.state = config.requireDefaultRoute ? .on : .off
        killProcessSwitch.state = config.killProcessesOnBlock ? .on : .off
        notifySwitch.state = config.notify ? .on : .off
        pollField.stringValue = String(config.pollInterval)

        let status = backend.fetchStatus()
        let modeText: String
        switch status.mode {
        case .full: modeText = "کامل (pf + firewall)"
        case .user: modeText = "کاربر (بستن اپ)"
        case .off: modeText = "خاموش"
        }
        let vpnText = status.vpnConnected ? "وصل ✓" : "قطع ✗"
        statusLabel.stringValue = "وضعیت: \(status.enabled ? "فعال" : "متوقف") | حالت: \(modeText) | VPN: \(vpnText)"
    }

    @objc private func saveTapped() {
        config.enabled = enabledSwitch.state == .on
        config.vpnServiceName = vpnNameField.stringValue.trimmingCharacters(in: .whitespaces)
        config.vpnInterface = vpnInterfaceField.stringValue.trimmingCharacters(in: .whitespaces)
        config.requireDefaultRoute = defaultRouteSwitch.state == .on
        config.killProcessesOnBlock = killProcessSwitch.state == .on
        config.notify = notifySwitch.state == .on
        config.pollInterval = max(1, Int(pollField.stringValue) ?? 2)

        backend.saveConfig(config)
        backend.setEnabled(config.enabled)
        backend.restartMonitor()
        reloadFields()

        let alert = NSAlert()
        alert.messageText = "ذخیره شد"
        alert.informativeText = "تنظیمات اعمال شد."
        alert.runModal()
    }

    @objc private func installTapped() {
        backend.installFullMode { ok, message in
            let alert = NSAlert()
            alert.messageText = ok ? "نصب کامل" : "خطا"
            alert.informativeText = message
            alert.runModal()
            self.reloadFields()
        }
    }

    @objc private func openLogTapped() {
        NSWorkspace.shared.open(URL(fileURLWithPath: backend.logPath))
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
