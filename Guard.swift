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
    print("12 checks passed")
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
