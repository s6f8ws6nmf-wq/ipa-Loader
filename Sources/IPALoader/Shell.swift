import Foundation

enum Shell {
    private static let envLock = NSLock()
    private static var _extraEnv: [String: String] = [:]
    /// Doplnkové premenné prostredia pre spúšťané nástroje (napr. PLUME_ANISETTE_URL).
    static var extraEnv: [String: String] {
        get { envLock.lock(); defer { envLock.unlock() }; return _extraEnv }
        set { envLock.lock(); _extraEnv = newValue; envLock.unlock() }
    }

    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Spustí príkaz cez bash s rozšíreným PATH (aplikácie z Findera majú len minimálny PATH).
    static func run(_ command: String, timeout: TimeInterval = 900) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", command]
        var env = ProcessInfo.processInfo.environment
        let extra = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:/Library/Frameworks/Python.framework/Versions/Current/bin"
        let home = NSHomeDirectory()
        let userBins = "\(home)/.local/bin:\(home)/Library/Python/3.9/bin:\(home)/Library/Python/3.10/bin:\(home)/Library/Python/3.11/bin:\(home)/Library/Python/3.12/bin"
        let bundled = (Bundle.main.resourcePath ?? "") + "/bin"
        env["PATH"] = "\(bundled):\(extra):\(userBins):" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        for (k, v) in extraEnv { env[k] = v }
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        var collected = Data()
        let lock = NSLock()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            lock.lock(); collected.append(d); lock.unlock()
        }
        do { try p.run() } catch { return (-1, "Nepodarilo sa spustiť príkaz: \(error.localizedDescription)") }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning {
            if Date() > deadline { p.terminate(); break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        lock.lock()
        let out = String(data: collected, encoding: .utf8) ?? ""
        lock.unlock()
        return (p.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func fill(_ template: String, values: [String: String]) -> String {
        var s = template
        for (k, v) in values { s = s.replacingOccurrences(of: "{\(k)}", with: quote(v)) }
        return s
    }
}

extension Shell {
    static var bundledSigner: Bool {
        FileManager.default.isExecutableFile(atPath: (Bundle.main.resourcePath ?? "") + "/bin/plumesign")
    }
    /// Spustí príkaz v Termináli (pre prihlásenie Apple ID vrátane 2FA kódu).
    static func inTerminal(_ command: String) {
        let esc = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(esc)\"\nend tell"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        try? p.run()
    }
}
