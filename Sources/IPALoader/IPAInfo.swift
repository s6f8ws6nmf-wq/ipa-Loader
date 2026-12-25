import Foundation

/// Zistí z .ipa (Payload/*.app/Info.plist), či je to appka pre iPhone/iPad alebo pre Apple TV.
enum IPAInfo {
    /// "tvos", "ios" alebo nil (nepodarilo sa zistiť)
    static func platform(of ipa: URL) -> String? {
        let list = Shell.run("/usr/bin/zipinfo -1 \(Shell.quote(ipa.path))", timeout: 60)
        guard list.status == 0 else { return nil }
        let entry = list.output.split(separator: "\n").map(String.init).first { line in
            line.range(of: "^Payload/[^/]+\\.app/Info\\.plist$", options: .regularExpression) != nil
        }
        guard let name = entry else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ipaloader-info-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: tmp) }
        // unzip berie názov ako vzor – hranaté zátvorky treba odescapovať
        let pattern = name.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        let r = Shell.run("/usr/bin/unzip -p \(Shell.quote(ipa.path)) \(Shell.quote(pattern)) > \(Shell.quote(tmp.path))", timeout: 60)
        guard r.status == 0, let data = try? Data(contentsOf: tmp),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        else { return nil }
        return platform(fromInfo: plist)
    }

    static func platform(fromInfo p: [String: Any]) -> String {
        let platforms = (p["CFBundleSupportedPlatforms"] as? [String] ?? []).map { $0.lowercased() }
        if platforms.contains(where: { $0.hasPrefix("appletv") }) { return "tvos" }
        if let dt = p["DTPlatformName"] as? String, dt.lowercased().hasPrefix("appletv") { return "tvos" }
        let families = (p["UIDeviceFamily"] as? [Any] ?? []).compactMap { ($0 as? Int) ?? Int("\($0)") }
        if families.contains(3) && !families.contains(1) && !families.contains(2) { return "tvos" }
        return "ios"
    }

    static func kind(for platform: String?) -> DeviceKind? {
        switch platform { case "tvos": return .appleTV; case "ios": return .iPhone; default: return nil }
    }
}
