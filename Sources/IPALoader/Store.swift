import Foundation

enum Store {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("IPALoader", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var cacheDir: URL {
        let d = dir.appendingPathComponent("ipas", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var file: URL { dir.appendingPathComponent("config.json") }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: file) else { return Config() }
        do { return try JSONDecoder().decode(Config.self, from: data) }
        catch {
            // nikdy ticho nezahodiť nastavenia – poškodený súbor sa odloží bokom
            let backup = dir.appendingPathComponent("config-poskodene-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: file, to: backup)
            NSLog("IPALoader: config.json sa nepodarilo načítať (\(error)), záloha: \(backup.path)")
            return Config()
        }
    }

    static func save(_ cfg: Config) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(cfg) { try? data.write(to: file, options: .atomic) }
    }
}
