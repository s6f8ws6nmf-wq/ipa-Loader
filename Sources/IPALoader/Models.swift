import Foundation

enum RefreshInterval: String, Codable, CaseIterable, Identifiable {
    case daily, every3Days, weekly, monthly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "Každý deň"
        case .every3Days: return "Raz za 3 dni"
        case .weekly: return "Raz za týždeň"
        case .monthly: return "Raz za mesiac"
        }
    }
    var seconds: TimeInterval {
        switch self {
        case .daily: return 86_400
        case .every3Days: return 3 * 86_400
        case .weekly: return 7 * 86_400
        case .monthly: return 30 * 86_400
        }
    }
}

enum DeviceKind: String, Codable, CaseIterable, Identifiable {
    case iPhone, appleTV
    var id: String { rawValue }
    var title: String { self == .iPhone ? "iPhone / iPad" : "Apple TV" }
}

struct SourceLink: Codable, Identifiable, Hashable {
    var id = UUID()
    var url: String
    var enabled = true
}

struct Device: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var kind: DeviceKind
    /// UDID (iPhone) alebo identifikátor zariadenia (Apple TV)
    var udid: String
    var enabled = true
}

struct Config: Codable {
    var sources: [SourceLink] = []
    var devices: [Device] = []
    var interval: RefreshInterval = .weekly
    var githubToken: String = ""
    var lastSuccess: Date?
    var launchAtLogin: Bool = false
    /// {udid} {ipa} {name}
    var iphoneInstallCommand: String = "ideviceinstaller -u {udid} -n -i {ipa}"
    var appleTVInstallCommand: String = "pymobiledevice3 apps install --udid {udid} {ipa}"
    /// Voliteľné podpísanie pred inštaláciou, napr.
    /// zsign -k ~/cert/key.p12 -p heslo -m ~/cert/app.mobileprovision -o {out} {ipa}
    var signCommand: String = ""
    /// Príkaz, ktorý vypíše UDID zariadení v sieti, jedno na riadok
    var iphoneDiscoverCommand: String = "idevice_id -n"
    var appleTVDiscoverCommand: String = "pymobiledevice3 usbmux list --no-color"
}

struct IPAItem: Hashable {
    var name: String
    var url: URL
    var version: String
}
