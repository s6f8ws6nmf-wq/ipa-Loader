import AppKit

/// Prenos nastavení na iný Mac: zdroje, zariadenia, plán + uložené prihlásenie Apple ID (a podpisový kľúč),
/// aby druhý Mac používal ten istý certifikát a nemusel sa znova prihlasovať.
enum Transfer {
    private static func present(_ panel: NSSavePanel, _ window: NSWindow?, _ handler: @escaping (NSApplication.ModalResponse) -> Void) {
        if let w = window ?? NSApp.keyWindow { panel.beginSheetModal(for: w, completionHandler: handler) }
        else { panel.begin(completionHandler: handler) }
    }

    static var plumeDir: URL { AppleAccount.storeURL.deletingLastPathComponent() }

    static func export(from window: NSWindow?, done: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "IPALoader-nastavenia.zip"
        panel.allowedFileTypes = ["zip"]
        present(panel, window) { resp in
            guard resp == .OK, let dest = panel.url else { return }
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("ipaloader-export-\(UUID().uuidString)/IPALoader-nastavenia")
            try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            try? fm.copyItem(at: Store.file, to: tmp.appendingPathComponent("config.json"))
            if fm.fileExists(atPath: plumeDir.path) {
                try? fm.copyItem(at: plumeDir, to: tmp.appendingPathComponent("PlumeImpactor"))
            }
            try? fm.removeItem(at: dest)
            let r = Shell.run("/usr/bin/ditto -c -k --keepParent \(Shell.quote(tmp.path)) \(Shell.quote(dest.path))", timeout: 60)
            try? fm.removeItem(at: tmp.deletingLastPathComponent())
            done(r.status == 0 ? "Uložené: \(dest.lastPathComponent). Obsahuje prihlásenie Apple ID – nikomu ho neposielaj." : "Export zlyhal: \(r.output)")
        }
    }

    static func importFile(from window: NSWindow?, done: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedFileTypes = ["zip"]
        panel.allowsMultipleSelection = false
        present(panel, window) { resp in
            guard resp == .OK, let src = panel.url else { return }
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("ipaloader-import-\(UUID().uuidString)")
            try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmp) }
            let r = Shell.run("/usr/bin/ditto -x -k \(Shell.quote(src.path)) \(Shell.quote(tmp.path))", timeout: 60)
            let root = tmp.appendingPathComponent("IPALoader-nastavenia")
            let cfgURL = root.appendingPathComponent("config.json")
            guard r.status == 0, let data = try? Data(contentsOf: cfgURL),
                  var cfg = try? JSONDecoder().decode(Config.self, from: data) else {
                done("Tento súbor nie je export z IPA Loadera."); return
            }
            let plume = root.appendingPathComponent("PlumeImpactor")
            if fm.fileExists(atPath: plume.path) {
                try? fm.createDirectory(at: plumeDir.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: plumeDir.path) {
                    let backup = plumeDir.deletingLastPathComponent().appendingPathComponent("PlumeImpactor-zaloha-\(Int(Date().timeIntervalSince1970))")
                    try? fm.moveItem(at: plumeDir, to: backup)
                }
                try? fm.copyItem(at: plume, to: plumeDir)
            }
            // nastavenia tohto Macu (štart pri prihlásení, posledná obnova) sa ponechajú
            let current = Engine.shared.config
            cfg.launchAtLogin = current.launchAtLogin
            cfg.loginItemConfigured = current.loginItemConfigured
            cfg.lastSuccess = current.lastSuccess
            Engine.shared.config = cfg
            done("Nastavenia načítané: \(cfg.sources.count) zdrojov, \(cfg.devices.count) zariadení" + (fm.fileExists(atPath: plume.path) ? ", prihlásenie Apple ID prenesené." : "."))
        }
    }
}
