import AppKit
import Foundation
import SystemConfiguration

func systemProfiles() -> [Profile]? {
    guard let prefs = SCPreferencesCreate(nil, "Claude VPN Guard" as CFString, nil),
          let current = SCNetworkSetCopyCurrent(prefs),
          let services = SCNetworkSetCopyServices(current) as? [SCNetworkService] else { return nil }
    var result = [Profile]()
    for service in services where SCNetworkServiceGetEnabled(service) {
        guard let interface = SCNetworkServiceGetInterface(service),
              let kind = SCNetworkInterfaceGetInterfaceType(interface) as String? else { continue }
        let l2tp = kind == "PPP" && SCNetworkInterfaceGetInterface(interface).flatMap {
            SCNetworkInterfaceGetInterfaceType($0) as String?
        } == "L2TP"
        guard kind == "VPN" || kind == "IPSec" || l2tp else { continue }
        guard let key = SCNetworkServiceGetServiceID(service),
              let id = UUID(uuidString: key as String),
              let connection = SCNetworkConnectionCreateWithServiceID(nil, key, nil, nil) else { return nil }
        let status = SCNetworkConnectionGetStatus(connection)
        guard status != .invalid else { return nil }
        result.append(Profile(id: id, name: (SCNetworkServiceGetName(service) as String?) ?? "VPN",
                              active: status == .connected))
    }
    return result.isEmpty ? nil : result
}

// Never trust a cached connection. A failed native read gets an independent check.
func readProfiles(native: () -> [Profile]? = systemProfiles,
                  fallback: () -> String? = listing) -> [Profile] {
    if let snapshot = native(), !snapshot.isEmpty { return snapshot }
    return profiles(fallback() ?? "")
}


// Only an enabled VPN or L2TP service with this exact ID can authorize Claude.
func connected(_ listing: String, _ id: UUID) -> Bool {
    var rows = [[Substring]]()
    for line in listing.split(separator: "\n") {
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        guard fields.count >= 4, fields[0] == "*" else { continue }
        if UUID(uuidString: String(fields[2])) == id { rows.append(fields) }
    }
    guard rows.count == 1, let row = rows.first, row[1] == "(Connected)" else { return false }
    return row[3] == "VPN" || row.last == "[PPP:L2TP]" || row.last == "[IPSec]"
}

func listing() -> String? {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
    p.arguments = ["--nc", "list"]
    p.environment = ["LC_ALL": "C"]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: timer)
    defer { timer.cancel() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationReason == .exit, p.terminationStatus == 0 else { return nil }
    return String(data: data, encoding: .utf8)
}

struct Profile: Equatable {
    let id: UUID
    let name: String
    let active: Bool
}

func profiles(_ listing: String) -> [Profile] {
    listing.split(separator: "\n").compactMap { line in
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        guard fields.count >= 4, fields[0] == "*", let uuid = UUID(uuidString: String(fields[2])),
              fields[3] == "VPN" || fields.last == "[PPP:L2TP]" || fields.last == "[IPSec]",
              let start = line.firstIndex(of: "\""), let end = line.lastIndex(of: "\""), start < end
        else { return nil }
        let name = String(line[line.index(after: start)..<end])
        return Profile(id: uuid, name: name.isEmpty ? "VPN" : name, active: fields[1] == "(Connected)")
    }
}

func caption(_ active: [Profile]) -> String {
    guard let first = active.first else { return localized("VPN disconnected", "VPN отключён") }
    let short = first.name.count > 22 ? String(first.name.prefix(21)) + "…" : first.name
    return short + (active.count > 1 ? " +\(active.count - 1)" : "")
}

struct VPNMonitor {
    private var previous = Set<UUID>()

    mutating func shouldClose(_ entries: [Profile]) -> Bool {
        let active = Set(entries.filter { $0.active }.map(\.id))
        defer { previous = active }
        return active.isEmpty || !previous.isSubset(of: active)
    }
}

func localized(_ en: String, _ ru: String, languages: [String] = Locale.preferredLanguages) -> String {
    Bundle.preferredLocalizations(from: ["en", "ru"], forPreferences: languages).first == "ru" ? ru : en
}

final class GuardPanel: NSView {
    init(active: [Profile], available: Bool, managed: Bool) {
        let height = CGFloat(116 + 28 * max(1, active.count))
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: height))
        func label(_ text: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat, _ bold: Bool = false) {
            let field = NSTextField(labelWithString: text)
            field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            field.textColor = bold ? .labelColor : .secondaryLabelColor
            field.lineBreakMode = .byTruncatingTail
            field.toolTip = text
            field.frame = NSRect(x: x, y: height - top - 22, width: 304 - x, height: 22)
            addSubview(field)
        }
        let icon = NSImageView(frame: NSRect(x: 15, y: height - 46, width: 30, height: 30))
        icon.image = NSImage(systemSymbolName: active.isEmpty ? "exclamationmark.shield.fill" : "checkmark.shield.fill", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 24, weight: .medium)
        icon.contentTintColor = active.isEmpty ? .systemOrange : .systemTeal
        addSubview(icon)
        label("Claude VPN Guard", 53, 12, 15, true)
        label(localized("Protection on", "Защита включена"), 53, 32, 12)
        if active.isEmpty {
            label(available ? localized("VPN disconnected", "VPN отключён") : localized("VPN status unavailable", "Статус VPN неизвестен"), 16, 65, 14, true)
        }
        for (index, vpn) in active.enumerated() {
            label(localized("Connected to ", "Подключено к ") + vpn.name, 16, 65 + CGFloat(index * 28), 14, true)
        }
        label(localized("Quits Claude if any VPN drops", "Закрытие при потере любого VPN"), 16, height - 48, 12)
        label(managed ? localized("Starts at login", "Автозапуск при входе") : localized("Manual launch", "Запущено вручную"), 16, height - 30, 12)
    }
    required init?(coder: NSCoder) { return nil }
}

final class MenuGuard: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var entries = [Profile]()
    private var monitor = VPNMonitor()
    private var available = false
    private var busy = false
    private var pending: [NSRunningApplication] = []
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        item.menu = menu
        item.button?.title = localized("Checking VPN…", "Проверка VPN…")
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        refresh()
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async {
            let snapshot = readProfiles()
            DispatchQueue.main.async {
                self.busy = false
                self.entries = snapshot
                self.available = !self.entries.isEmpty
                let close = self.monitor.shouldClose(self.entries)
                self.render()
                self.enforce(close)
            }
        }
    }

    private func render() {
        let active = entries.filter { $0.active }
        let title = available ? caption(active) : localized("VPN unknown", "VPN неизвестен")
        let detail = active.isEmpty ? title : localized("Connected to ", "Подключено к ") + active.map(\.name).joined(separator: ", ")
        let symbol = active.isEmpty ? "exclamationmark.shield" : "checkmark.shield"
        guard let button = item.button else { return }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: detail)
        button.imagePosition = .imageLeading
        button.title = " " + title
        button.toolTip = detail + localized("\nProtection on", "\nЗащита Claude включена")
    }

    private func enforce(_ close: Bool) {
        // Finish closing the original instances even if another VPN is still up.
        pending = pending.filter { !$0.isTerminated }
        for app in pending { _ = app.forceTerminate() }
        guard close else { return }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop")
        for app in apps where !app.isTerminated && !pending.contains(app) {
            pending.append(app)
            _ = app.terminate()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let managed = CommandLine.arguments.contains("--managed")
        let row = NSMenuItem()
        row.view = GuardPanel(active: entries.filter { $0.active }, available: available, managed: managed)
        menu.addItem(row)
        if !managed {
            menu.addItem(.separator())
            menu.addItem(withTitle: localized("Quit VPN Guard", "Завершить VPN Guard"), action: #selector(quit), keyEquivalent: "").target = self
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let args = CommandLine.arguments
if args.count == 2 && args[1] == "--self-test" {
    let id = UUID()
    let row = "* (Connected)   \(id) PPP --> L2TP \"Work VPN\" [PPP:L2TP]"
    let cases = [row, "* (Connected) \(id) VPN (IKEv2) \"Test\" [VPN:IKEv2]"]
    for input in cases { precondition(connected(input, id)) }
    for state in ["Disconnected", "Connecting", "Disconnecting", "Invalid", "Unknown"] {
        precondition(!connected(row.replacingOccurrences(of: "Connected", with: state), id))
    }
    for input in ["", "error", String(row.dropFirst()), row + "\n" + row,
                  row.replacingOccurrences(of: id.uuidString, with: UUID().uuidString)] {
        precondition(!connected(input, id))
    }
    let sample = profiles(row + "\n" + "* (Connected) \(UUID()) VPN (IKEv2) \"Тест VPN\" [VPN:IKEv2]")
    precondition(sample.count == 2 && sample[1].name == "Тест VPN")
    precondition(caption(sample) == "Work VPN +1")
    precondition(caption([]) == localized("VPN disconnected", "VPN отключён"))
    precondition(caption([sample[1]]) == "Тест VPN")
    precondition(profiles(row.replacingOccurrences(of: "Connected", with: "Disconnected")).first?.active == false)
    precondition(profiles("error").isEmpty)
    var monitor = VPNMonitor()
    precondition(monitor.shouldClose([]))
    precondition(!monitor.shouldClose([sample[0]]))
    precondition(!monitor.shouldClose(sample))
    precondition(!monitor.shouldClose(Array(sample.reversed())))
    precondition(monitor.shouldClose([sample[1]]))
    precondition(!monitor.shouldClose([sample[1]]))
    precondition(monitor.shouldClose([sample[0]]))
    precondition(monitor.shouldClose([]))
    precondition(monitor.shouldClose([]))
    precondition(!monitor.shouldClose(sample))
    precondition(monitor.shouldClose([sample[0]]))
    precondition(monitor.shouldClose(profiles("error")))
    precondition(localized("EN", "RU", languages: ["ru-RU"]) == "RU")
    precondition(localized("EN", "RU", languages: ["en-US"]) == "EN")
    precondition(localized("EN", "RU", languages: ["ja"]) == "EN")
    let offline = Profile(id: id, name: "Offline", active: false)
    precondition(readProfiles(native: { sample }, fallback: { fatalError() }) == sample)
    precondition(readProfiles(native: { [offline] }, fallback: { row }) == [offline])
    precondition(readProfiles(native: { nil }, fallback: { row }) == profiles(row))
    precondition(readProfiles(native: { [] }, fallback: { row }) == profiles(row))
    precondition(readProfiles(native: { nil }, fallback: { nil }).isEmpty)
    precondition(readProfiles(native: { nil }, fallback: { "invalid" }).isEmpty)
    print("39 checks passed")
    exit(0)
}

if args.dropFirst().first == "--screenshots" {
    _ = NSApplication.shared
    for dark in [false, true] {
        let demo = Profile(id: UUID(), name: "Alpine", active: true)
        let view = GuardPanel(active: dark ? [] : [demo], available: true, managed: true)
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let image = NSImage(size: view.frame.size)
        image.lockFocus()
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: view.bounds, xRadius: 12, yRadius: 12).fill()
            view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext.current!)
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let path = dark ? "docs/offline.png" : "docs/connected.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    exit(0)
}

if args == [args[0], "--compare"] {
    guard let snapshot = systemProfiles() else { print("Native check unavailable"); exit(2) }
    let reference = profiles(listing() ?? "")
    let same = Set(snapshot.map(\.id)) == Set(reference.map(\.id)) &&
        Set(snapshot.filter(\.active).map(\.id)) == Set(reference.filter(\.active).map(\.id))
    print("Native profiles: \(snapshot.count), connected: \(snapshot.filter(\.active).count), match: \(same)")
    exit(same ? 0 : 1)
}

if args == [args[0], "--check-any"] {
    let count = readProfiles().filter { $0.active }.count
    print("Active VPN count: \(count)")
    exit(count > 0 ? 0 : 1)
}

if (args.count == 1 || args.dropFirst().first == "--menu") && getuid() != 0 {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = MenuGuard()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
    exit(0)
}

guard args.count == 3, ["--check", "--watch", "--dry-run"].contains(args[1]),
      let id = UUID(uuidString: args[2]), getuid() != 0 else {
    print("Usage (as normal user): claude-guard --check|--dry-run|--watch SERVICE-UUID")
    exit(64)
}
let mode = args[1]
var previous = ""
while true {
    autoreleasepool {
        let list = listing()
        let ok = connected(list ?? "", id)
        let state = ok ? "Connected" : (list == nil ? "scutil failed" : "Disconnected, unknown or unsupported")
        if state != previous { print(state); previous = state }
        if mode == "--check" { exit(ok ? 0 : 1) }
        guard !ok, mode == "--watch" else { return }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop")
        for app in apps where !app.isTerminated {
            print("Requesting Claude Desktop quit")
            _ = app.terminate()
        }
        if !apps.isEmpty {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
            for app in apps where !app.isTerminated {
                print("Requesting forced quit")
                if !app.forceTerminate() { print("Forced quit request failed") }
            }
        }
    }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
}
