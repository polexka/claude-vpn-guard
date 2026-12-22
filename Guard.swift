import AppKit
import Foundation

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
    guard let first = active.first else { return "VPN отключён" }
    let short = first.name.count > 22 ? String(first.name.prefix(21)) + "…" : first.name
    return short + (active.count > 1 ? " +\(active.count - 1)" : "")
}

final class MenuGuard: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var entries = [Profile]()
    private var selected: UUID?
    private var armed = false
    private var available = false
    private var allowed = false
    private var busy = false
    private var pending: [NSRunningApplication] = []
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        item.menu = menu
        item.button?.title = "Проверка VPN…"
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        refresh()
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async {
            let raw = listing()
            DispatchQueue.main.async {
                self.busy = false
                self.entries = profiles(raw ?? "")
                self.available = !self.entries.isEmpty
                self.allowed = self.selected.map { id in
                    self.entries.contains { $0.id == id && $0.active } && connected(raw ?? "", id)
                } ?? false
                self.render()
                self.enforce()
            }
        }
    }

    private func render() {
        let active = entries.filter { $0.active }
        let title = available ? caption(active) : "VPN неизвестен"
        let detail = active.isEmpty ? title : "Подключено к " + active.map(\.name).joined(separator: ", ")
        let symbol = armed && !allowed ? "exclamationmark.shield" :
            (active.isEmpty ? "shield.slash" : "checkmark.shield")
        guard let button = item.button else { return }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: detail)
        button.imagePosition = .imageLeading
        button.title = " " + title
        button.toolTip = detail + (armed ? "\nЗакрытие Claude включено" : "\nТолько индикатор")
    }

    private func enforce() {
        guard armed && !allowed else { pending = []; return }
        for app in pending where !app.isTerminated { _ = app.forceTerminate() }
        pending = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop")
        for app in pending where !app.isTerminated { _ = app.terminate() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, _ id: UUID? = nil) {
            let row = NSMenuItem(title: title, action: action, keyEquivalent: "")
            row.target = self
            row.representedObject = id
            menu.addItem(row)
        }
        let active = entries.filter { $0.active }
        if active.isEmpty { add(available ? "VPN отключён" : "Нет доступных профилей или ошибка проверки") }
        for vpn in active { add("Подключено к \(vpn.name)") }
        menu.addItem(.separator())
        if armed {
            add(allowed ? "Выбранный VPN подключён" : "Выбранный VPN недоступен")
            add("Выключить закрытие Claude", #selector(toggle))
        } else {
            add("Только индикатор")
            if allowed { add("Закрывать Claude при потере VPN…", #selector(toggle)) }
            else { add("Для защиты выберите подключённый VPN") }
        }
        if !entries.isEmpty {
            menu.addItem(.separator())
            add("VPN для Claude")
            for vpn in entries {
                let duplicate = entries.filter { $0.name == vpn.name }.count > 1
                let suffix = duplicate ? " · " + String(vpn.id.uuidString.prefix(6)) : ""
                add(vpn.name + suffix + (vpn.active ? " · подключён" : ""), armed ? nil : #selector(choose(_:)), vpn.id)
                menu.items.last?.state = vpn.id == selected ? .on : .off
            }
        }
        menu.addItem(.separator())
        add("Завершить VPN Guard", #selector(quit))
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard !armed else { return }
        selected = sender.representedObject as? UUID
        allowed = false
        refresh()
    }

    @objc private func toggle() {
        if armed { armed = false; pending = []; render(); return }
        guard allowed, let vpn = entries.first(where: { $0.id == selected }) else { return }
        let alert = NSAlert()
        alert.messageText = "Закрывать Claude при потере «\(vpn.name)»?"
        alert.informativeText = "При отключении или ошибке проверки Claude Desktop закроется, при необходимости принудительно. Несохранённые данные могут пропасть."
        alert.addButton(withTitle: "Включить")
        alert.addButton(withTitle: "Отмена")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn && allowed { armed = true; refresh() }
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
    precondition(caption([]) == "VPN отключён")
    precondition(caption([sample[1]]) == "Тест VPN")
    precondition(profiles(row.replacingOccurrences(of: "Connected", with: "Disconnected")).first?.active == false)
    precondition(profiles("error").isEmpty)
    print("18 checks passed")
    exit(0)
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
