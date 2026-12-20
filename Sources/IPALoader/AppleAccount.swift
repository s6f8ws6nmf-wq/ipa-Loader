import Foundation

/// Číta účet, ktorý si uložil plumesign (~/.config/PlumeImpactor/accounts.json).
enum AppleAccount {
    static var storeURL: URL {
        let env = ProcessInfo.processInfo.environment
        let base = env["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? (NSHomeDirectory() + "/.config")
        return URL(fileURLWithPath: base).appendingPathComponent("PlumeImpactor/accounts.json")
    }

    /// E-mail prihláseného (vybraného) účtu, alebo nil.
    static var signedInEmail: String? {
        guard let data = try? Data(contentsOf: storeURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let email = obj["selected_account"] as? String, !email.isEmpty,
              let accounts = obj["accounts"] as? [String: Any], accounts[email] != nil
        else { return nil }
        return email
    }
}
