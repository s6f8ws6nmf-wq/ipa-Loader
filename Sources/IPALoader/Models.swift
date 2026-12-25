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
    /// Na ktoré zariadenia sa má appka inštalovať. Prázdne = automaticky podľa typu IPA (tvOS → Apple TV, iOS → iPhone/iPad).
    var deviceIDs: [UUID] = []
    /// Zistené typy IPA z tohto zdroja ("ios" / "tvos") – len na zobrazenie.
    var detected: [String] = []

    init(url: String) { self.url = url }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try c.decode(String.self, forKey: .url)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        deviceIDs = try c.decodeIfPresent([UUID].self, forKey: .deviceIDs) ?? []
        detected = (try? c.decodeIfPresent([String].self, forKey: .detected)) ?? []
    }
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
    /// mac-ani.jkcoxson.com vracal od Applu chybu 503; ani.sidestore.io funguje
    static let defaultAnisette = "https://ani.sidestore.io"
    static let appleIDInstall = "plumesign sign -p {ipa} --apple-id --register-and-install --udid {udid}"
    /// Apple TV potrebuje tvOS provisioning profil
    static let appleTVInstall = "PLUME_PLATFORM=tvos plumesign sign -p {ipa} --apple-id --register-and-install --udid {udid}"
    static let oldDefaultInstall = "ideviceinstaller -u {udid} -n -i {ipa}"
    init() {}
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sources = try c.decodeIfPresent([SourceLink].self, forKey: .sources) ?? sources
        devices = try c.decodeIfPresent([Device].self, forKey: .devices) ?? devices
        interval = try c.decodeIfPresent(RefreshInterval.self, forKey: .interval) ?? interval
        githubToken = try c.decodeIfPresent(String.self, forKey: .githubToken) ?? githubToken
        lastSuccess = try c.decodeIfPresent(Date.self, forKey: .lastSuccess)
        deviceLastSuccess = (try? c.decodeIfPresent([String: Date].self, forKey: .deviceLastSuccess)) ?? [:]
        platformCache = (try? c.decodeIfPresent([String: String].self, forKey: .platformCache)) ?? [:]
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? launchAtLogin
        loginItemConfigured = try c.decodeIfPresent(Bool.self, forKey: .loginItemConfigured) ?? loginItemConfigured
        iphoneInstallCommand = try c.decodeIfPresent(String.self, forKey: .iphoneInstallCommand) ?? iphoneInstallCommand
        if iphoneInstallCommand == Config.oldDefaultInstall { iphoneInstallCommand = Config.appleIDInstall }
        autoUpdate = try c.decodeIfPresent(Bool.self, forKey: .autoUpdate) ?? true
        anisetteURL = try c.decodeIfPresent(String.self, forKey: .anisetteURL) ?? Config.defaultAnisette
        if anisetteURL.trimmingCharacters(in: .whitespaces).isEmpty { anisetteURL = Config.defaultAnisette }
        appleTVInstallCommand = try c.decodeIfPresent(String.self, forKey: .appleTVInstallCommand) ?? appleTVInstallCommand
        signCommand = try c.decodeIfPresent(String.self, forKey: .signCommand) ?? signCommand
        iphoneDiscoverCommand = try c.decodeIfPresent(String.self, forKey: .iphoneDiscoverCommand) ?? iphoneDiscoverCommand
        if iphoneDiscoverCommand == "idevice_id -n" { iphoneDiscoverCommand = "builtin" }
        appleTVDiscoverCommand = try c.decodeIfPresent(String.self, forKey: .appleTVDiscoverCommand) ?? appleTVDiscoverCommand
        if appleTVDiscoverCommand.hasPrefix("pymobiledevice3 usbmux") || appleTVDiscoverCommand.isEmpty { appleTVDiscoverCommand = "builtin" }
        if appleTVInstallCommand.hasPrefix("pymobiledevice3 apps install") || appleTVInstallCommand == Config.appleIDInstall { appleTVInstallCommand = Config.appleTVInstall }
    }
    var sources: [SourceLink] = []
    var devices: [Device] = []
    var interval: RefreshInterval = .weekly
    var githubToken: String = ""
    var lastSuccess: Date?
    /// Posledná úspešná obnova pre každé zariadenie (kľúč = id zariadenia)
    var deviceLastSuccess: [String: Date] = [:]
    /// Zistený typ IPA podľa názvu appky ("ios" / "tvos")
    var platformCache: [String: String] = [:]
    var launchAtLogin: Bool = true
    var loginItemConfigured: Bool = false
    var autoUpdate: Bool = true
    /// Anisette server pre prihlásenie Apple ID (prázdne = predvolený)
    var anisetteURL: String = Config.defaultAnisette
    /// {udid} {ipa} {name}
    var iphoneInstallCommand: String = Config.appleIDInstall
    var appleTVInstallCommand: String = Config.appleTVInstall
    /// Voliteľné podpísanie pred inštaláciou, napr.
    /// zsign -k ~/cert/key.p12 -p heslo -m ~/cert/app.mobileprovision -o {out} {ipa}
    var signCommand: String = ""
    /// Príkaz, ktorý vypíše UDID zariadení v sieti, jedno na riadok
    var iphoneDiscoverCommand: String = "builtin"
    var appleTVDiscoverCommand: String = "builtin"
}

struct IPAItem: Hashable {
    var name: String
    var url: URL
    var version: String
    var sourceID: UUID? = nil
}
