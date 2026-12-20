import Foundation

/// Spúšťanie pri prihlásení cez LaunchAgent (funguje aj na macOS 11).
enum LoginItem {
    static let label = "com.ipaloader.app"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static func set(enabled: Bool) {
        if enabled {
            let exe = Bundle.main.executablePath ?? ""
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [exe, "--background"],
                "ProcessType": "Interactive",
                "RunAtLoad": true
            ]
            try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            (plist as NSDictionary).write(to: plistURL, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }
}
