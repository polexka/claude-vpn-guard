import Foundation

struct KillSwitchConfig {
    var enabled: Bool = true
    var vpnServiceName: String = "V2BOX"
    var vpnInterface: String = "utun4"
    var requireDefaultRoute: Bool = true
    var killProcessesOnBlock: Bool = true
    var pollInterval: Int = 2
    var notify: Bool = true
}

enum ServiceMode: String {
    case full
    case user
    case off
}

struct KillSwitchStatus {
    var enabled: Bool
    var mode: ServiceMode
    var vpnConnected: Bool
    var configPath: String
    var blockState: String?
}

final class KillSwitchBackend {
    static let shared = KillSwitchBackend()

    let repoPath: String
    let serviceScript: String
    let statusScript: String

    init() {
        repoPath = Self.resolveRepoPath()
        serviceScript = "\(repoPath)/scripts/service.sh"
        statusScript = "\(repoPath)/scripts/status.sh"
    }

    private static func resolveRepoPath() -> String {
        let fm = FileManager.default
        let installed = "/usr/local/lib/claude-vpn-killswitch"
        if fm.fileExists(atPath: "\(installed)/scripts/service.sh") {
            return installed
        }

        if let bundled = Bundle.main.resourceURL?
            .appendingPathComponent("claude-vpn-killswitch", isDirectory: true),
           fm.fileExists(atPath: bundled.appendingPathComponent("scripts/service.sh").path) {
            return bundled.path
        }

        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/Projects/claude-vpn-killswitch",
            "\(home)/Developer/claude-vpn-killswitch",
            "\(home)/claude-vpn-killswitch",
        ]
        for path in candidates where fm.fileExists(atPath: "\(path)/scripts/service.sh") {
            return path
        }
        return candidates[0]
    }

    var configPath: String {
        let installed = "/usr/local/lib/claude-vpn-killswitch/config/settings.conf"
        if FileManager.default.fileExists(atPath: installed) {
            return installed
        }
        return "\(repoPath)/config/settings.conf"
    }

    var logPath: String {
        if FileManager.default.fileExists(atPath: "/var/log/claude-vpn-killswitch.log") {
            return "/var/log/claude-vpn-killswitch.log"
        }
        return "/tmp/claude-vpn-killswitch-user.log"
    }

    @discardableResult
    func runShell(_ command: String) -> (output: String, code: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-lc", command]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            return (output.trimmingCharacters(in: .whitespacesAndNewlines), process.terminationStatus)
        } catch {
            return (error.localizedDescription, 1)
        }
    }

    func loadConfig() -> KillSwitchConfig {
        var config = KillSwitchConfig()
        guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else {
            return config
        }

        for line in text.components(separatedBy: .newlines) {
            guard !line.hasPrefix("#"), line.contains("=") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))

            switch key {
            case "ENABLED": config.enabled = value == "1"
            case "VPN_SERVICE_NAME": config.vpnServiceName = value
            case "VPN_INTERFACE": config.vpnInterface = value
            case "REQUIRE_VPN_DEFAULT_ROUTE": config.requireDefaultRoute = value == "1"
            case "KILL_PROCESSES_ON_BLOCK": config.killProcessesOnBlock = value == "1"
            case "POLL_INTERVAL": config.pollInterval = Int(value) ?? 2
            case "NOTIFY": config.notify = value == "1"
            default: break
            }
        }
        return config
    }

    func saveConfig(_ config: KillSwitchConfig) {
        guard var lines = try? String(contentsOfFile: configPath, encoding: .utf8).components(separatedBy: .newlines) else {
            return
        }

        func setKey(_ key: String, _ value: String) {
            var replaced = false
            for i in lines.indices {
                if lines[i].hasPrefix("\(key)=") {
                    lines[i] = "\(key)=\(value)"
                    replaced = true
                    break
                }
            }
            if !replaced {
                lines.append("\(key)=\(value)")
            }
        }

        setKey("ENABLED", config.enabled ? "1" : "0")
        setKey("VPN_SERVICE_NAME", config.vpnServiceName)
        setKey("VPN_INTERFACE", config.vpnInterface)
        setKey("REQUIRE_VPN_DEFAULT_ROUTE", config.requireDefaultRoute ? "1" : "0")
        setKey("KILL_PROCESSES_ON_BLOCK", config.killProcessesOnBlock ? "1" : "0")
        setKey("POLL_INTERVAL", String(max(1, config.pollInterval)))
        setKey("NOTIFY", config.notify ? "1" : "0")

        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(toFile: configPath, atomically: true, encoding: .utf8)
    }

    func fetchStatus() -> KillSwitchStatus {
        let result = runShell("bash '\(serviceScript)' status")
        var enabled = true
        var mode = ServiceMode.off
        var vpnConnected = false
        var path = configPath

        for line in result.output.components(separatedBy: .newlines) {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "enabled": enabled = parts[1] == "1"
            case "mode": mode = ServiceMode(rawValue: parts[1]) ?? .off
            case "vpn": vpnConnected = parts[1] == "connected"
            case "config": path = parts[1]
            default: break
            }
        }

        var blockState: String?
        if let state = try? String(contentsOfFile: "/var/run/claude-vpn-killswitch.state", encoding: .utf8) {
            blockState = state.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return KillSwitchStatus(
            enabled: enabled,
            mode: mode,
            vpnConnected: vpnConnected,
            configPath: path,
            blockState: blockState
        )
    }

    func setEnabled(_ enabled: Bool) {
        let cmd = enabled ? "enable" : "disable"
        _ = runShell("bash '\(serviceScript)' \(cmd)")
        if enabled {
            _ = runShell("bash '\(serviceScript)' start-user")
        }
    }

    func startUserMode() {
        _ = runShell("bash '\(serviceScript)' start-user")
    }

    func installFullMode(completion: @escaping (Bool, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let script = "bash '\(self.repoPath)/scripts/install.sh'"
            let source = "do shell script \"\(script)\" with administrator privileges"
            var error: NSDictionary?
            let appleScript = NSAppleScript(source: source)
            appleScript?.executeAndReturnError(&error)
            DispatchQueue.main.async {
                if let error {
                    completion(false, error.description)
                } else {
                    completion(true, "نصب کامل انجام شد")
                }
            }
        }
    }

    func restartMonitor() {
        _ = runShell("launchctl kickstart -k gui/$(id -u)/com.claude.vpn.killswitch.user 2>/dev/null || true")
        _ = runShell("sudo launchctl kickstart -k system/com.claude.vpn.killswitch 2>/dev/null || true")
    }
}
