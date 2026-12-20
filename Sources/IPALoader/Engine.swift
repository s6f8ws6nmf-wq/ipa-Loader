import Foundation
import SwiftUI

final class Engine: ObservableObject {
    static let shared = Engine()
    @Published var config: Config { didSet { Store.save(config) } }
    @Published var log: [String] = []
    @Published var running = false
    @Published var progress: String = ""

    private let queue = DispatchQueue(label: "ipaloader.engine")
    private var timer: Timer?

    init() {
        config = Store.load()
    }

    // MARK: plánovač

    func start() {
        append("Aplikácia spustená, kontrolujem plán…")
        checkDue()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.checkDue() }
    }

    var nextDue: Date? {
        guard let last = config.lastSuccess else { return nil }
        return last.addingTimeInterval(config.interval.seconds)
    }

    func checkDue() {
        guard !running else { return }
        if let due = nextDue, due > Date() { return }
        run(force: false)
    }

    // MARK: beh

    func run(force: Bool) {
        guard !running else { return }
        running = true
        let cfg = config
        queue.async { [weak self] in
            guard let self = self else { return }
            let ok = self.perform(cfg)
            DispatchQueue.main.async {
                if ok { self.config.lastSuccess = Date() }
                self.running = false
                self.progress = ""
            }
        }
    }

    private func append(_ s: String) {
        let line = "[\(Engine.fmt.string(from: Date()))] \(s)"
        let add = { self.log.append(line); if self.log.count > 500 { self.log.removeFirst(100) } }
        if Thread.isMainThread { add() } else { DispatchQueue.main.async(execute: add) }
    }
    private func setProgress(_ s: String) { DispatchQueue.main.async { self.progress = s } }
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd.MM. HH:mm:ss"; return f }()

    /// Vráti true, ak sa podarilo nainštalovať aspoň niečo a nič nezlyhalo kvôli nedostupnému zariadeniu.
    private func perform(_ cfg: Config) -> Bool {
        let devices = cfg.devices.filter { $0.enabled }
        guard !devices.isEmpty else { append("Žiadne zariadenia – pridaj iPhone/Apple TV v záložke Zariadenia."); return false }
        let links = cfg.sources.filter { $0.enabled }
        guard !links.isEmpty else { append("Žiadne zdroje – pridaj odkazy v záložke Zdroje."); return false }

        // 1) ktoré zariadenia sú teraz v sieti
        var online: [Device] = []
        for d in devices {
            let cmd = d.kind == .iPhone ? cfg.iphoneDiscoverCommand : cfg.appleTVDiscoverCommand
            setProgress("Hľadám \(d.name)…")
            let r = Shell.run(cmd, timeout: 60)
            if r.status == 127 {
                // nástroj na hľadanie nie je nainštalovaný – skúsime inštaláciu priamo
                online.append(d); append("? \(d.name): hľadanie nie je k dispozícii, skúšam priamu inštaláciu")
            } else if r.output.contains(d.udid) { online.append(d); append("✓ \(d.name) je v sieti") }
            else { append("✗ \(d.name) nie je v sieti (preskakujem)") }
        }
        guard !online.isEmpty else { append("Žiadne zariadenie nie je dostupné, skúsim znova o 15 min."); return false }

        // 2) vyriešiť zdroje
        let resolver = Resolver(token: cfg.githubToken)
        var items: [IPAItem] = []
        for l in links {
            setProgress("Čítam zdroj \(l.url)")
            let r = resolver.resolve(l.url)
            if let e = r.error { append("⚠︎ \(e)") }
            items += r.items.map { var i = $0; i.sourceID = l.id; return i }
        }
        guard !items.isEmpty else { append("Nenašli sa žiadne IPA súbory."); return false }

        // 3) stiahnuť a nainštalovať vždy znova (aj bez nového buildu)
        var failures = 0
        for item in items {
            setProgress("Sťahujem \(item.name)")
            guard var file = resolver.download(item) else { append("✗ Sťahovanie \(item.name) zlyhalo"); failures += 1; continue }
            append("Stiahnuté: \(item.name) \(item.version)")

            if !cfg.signCommand.trimmingCharacters(in: .whitespaces).isEmpty {
                let out = Store.cacheDir.appendingPathComponent("signed-" + file.lastPathComponent)
                try? FileManager.default.removeItem(at: out)
                let cmd = Shell.fill(cfg.signCommand, values: ["ipa": file.path, "out": out.path, "name": item.name])
                let r = Shell.run(cmd)
                if r.status == 0, FileManager.default.fileExists(atPath: out.path) { file = out }
                else { append("✗ Podpis \(item.name) zlyhal: \(r.output.suffix(300))"); failures += 1; continue }
            }

            let allowed = cfg.sources.first(where: { $0.id == item.sourceID })?.deviceIDs ?? []
            let targets = allowed.isEmpty ? online : online.filter { allowed.contains($0.id) }
            if targets.isEmpty { append("— \(item.name): žiadne vybrané zariadenie nie je v sieti, preskakujem"); continue }
            for d in targets {
                setProgress("Inštalujem \(item.name) → \(d.name)")
                let tpl = d.kind == .iPhone ? cfg.iphoneInstallCommand : cfg.appleTVInstallCommand
                let cmd = Shell.fill(tpl, values: ["udid": d.udid, "ipa": file.path, "name": item.name])
                let r = Shell.run(cmd)
                if r.status == 0 { append("✓ \(item.name) → \(d.name)") }
                else { append("✗ \(item.name) → \(d.name): \(r.output.suffix(300))"); failures += 1 }
            }
        }
        append(failures == 0 ? "Hotovo." : "Hotovo, \(failures) chýb.")
        return failures == 0
    }

    // MARK: zisťovanie zariadení

    static let installCommand = "brew install libimobiledevice ideviceinstaller zsign; pip3 install pymobiledevice3"

    func discover(kind: DeviceKind, completion: @escaping ([String], String) -> Void) {
        let cmd = kind == .iPhone ? config.iphoneDiscoverCommand : config.appleTVDiscoverCommand
        queue.async {
            let r = Shell.run(cmd, timeout: 60)
            let regex = try? NSRegularExpression(pattern: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40}|[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}")
            let ns = r.output as NSString
            let found = Array(Set(regex?.matches(in: r.output, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) } ?? [])).sorted()
            var msg = ""
            if found.isEmpty {
                if r.status == 127 || r.output.contains("command not found") {
                    msg = "Chýba nástroj na hľadanie zariadení. Klikni „Nainštalovať nástroje“ (potrebný Homebrew: brew.sh)."
                } else if r.output.isEmpty {
                    msg = "Nič sa nenašlo. iPhone musí byť odomknutý, spárovaný s týmto Macom (raz káblom, „Dôverovať“) a vo Finderi musí byť zapnuté „Zobraziť pri pripojení cez Wi‑Fi“. Mac a iPhone musia byť v rovnakej sieti."
                } else {
                    msg = "Nič sa nenašlo. Výstup: " + String(r.output.suffix(300))
                }
            } else {
                msg = "Nájdené: \(found.count). Klikni na UDID, aby sa vyplnilo."
            }
            DispatchQueue.main.async { completion(found, msg) }
        }
    }

    /// Otvorí Terminál a nainštaluje potrebné nástroje.
    func installTools() {
        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(Engine.installCommand)\"\nend tell"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        try? p.run()
    }
}
