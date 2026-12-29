import Foundation

extension Notification.Name {
    static let engineChanged = Notification.Name("IPALoaderEngineChanged")
}

final class Engine {
    static let shared = Engine()
    var config: Config { didSet { Store.save(config); Engine.applyEnv(config); notify() } }

    /// Z výstupu nástroja vyberie podstatné riadky (bez DEBUG šumu), aby bolo vidno skutočnú chybu.
    static func errorText(_ out: String) -> String {
        let lines = out.split(separator: "\n").map(String.init).filter { !$0.contains(" DEBUG ") && !$0.contains(" TRACE ") }
        let errs = lines.filter { $0.localizedCaseInsensitiveContains("error") || $0.contains("panicked") }
        let pick = (errs.isEmpty ? Array(lines.suffix(3)) : Array(errs.suffix(3))).joined(separator: " | ")
        return pick.isEmpty ? String(out.suffix(400)) : String(pick.suffix(600))
    }

    static func applyEnv(_ c: Config) {
        let u = c.anisetteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        Shell.extraEnv = u.isEmpty ? [:] : ["PLUME_ANISETTE_URL": u]
    }
    var log: [String] = [] { didSet { notify() } }
    var running = false { didSet { notify() } }
    var progress: String = "" { didSet { notify() } }

    private var notifyPending = false
    /// Oznámi UI zmenu – vždy na hlavnom vlákne a zlúčené (žiadne vnorené prekresľovanie).
    private func notify() {
        let post = {
            if self.notifyPending { return }
            self.notifyPending = true
            DispatchQueue.main.async {
                self.notifyPending = false
                NotificationCenter.default.post(name: .engineChanged, object: nil)
            }
        }
        if Thread.isMainThread { post() } else { DispatchQueue.main.async(execute: post) }
    }

    private let queue = DispatchQueue(label: "ipaloader.engine")
    private var timer: Timer?

    init() {
        config = Store.load()
        Engine.applyEnv(config)
    }

    // MARK: plánovač

    func start() {
        append("Aplikácia spustená, kontrolujem plán…")
        checkDue()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.checkDue() }
    }

    /// Kedy je zariadenie na rade (nil = hneď, ešte nebolo obnovené).
    func due(for d: Device) -> Date? {
        guard let last = config.deviceLastSuccess[d.id.uuidString] ?? config.lastSuccess else { return nil }
        return last.addingTimeInterval(config.interval.seconds)
    }

    /// Najbližší termín obnovy spomedzi zariadení.
    var nextDue: Date? {
        let devs = config.devices.filter { $0.enabled }
        guard !devs.isEmpty else { return nil }
        return devs.map { due(for: $0) ?? .distantPast }.min()
    }

    func checkDue() {
        guard !running else { return }
        let devs = config.devices.filter { $0.enabled }
        if !devs.isEmpty, let due = nextDue, due > Date() { return }
        run(force: false)
    }

    /// Zariadenie sa objavilo (kábel alebo Wi‑Fi) – ak je na rade, obnov hneď.
    func deviceAppeared(_ udid: String) {
        guard let d = config.devices.first(where: { $0.enabled && $0.udid.caseInsensitiveCompare(udid) == .orderedSame }) else { return }
        if let due = due(for: d), due > Date() { return }
        guard !running else { return }
        append("\(d.name) sa pripojil – spúšťam obnovu")
        run(force: false)
    }

    // MARK: beh

    func run(force: Bool) {
        guard !running else { return }
        running = true
        let cfg = config
        queue.async { [weak self] in
            guard let self = self else { return }
            let done = self.perform(cfg, force: force)
            DispatchQueue.main.async {
                if !done.isEmpty {
                    var c = self.config
                    let now = Date()
                    for id in done { c.deviceLastSuccess[id.uuidString] = now }
                    c.lastSuccess = now
                    self.config = c
                }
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

    /// Vráti zariadenia, ktoré sa podarilo celé obnoviť (bez chyby).
    private func perform(_ cfg: Config, force: Bool) -> [UUID] {
        let all = cfg.devices.filter { $0.enabled }
        guard !all.isEmpty else { append("Žiadne zariadenia – pridaj iPhone/Apple TV v záložke Zariadenia."); return [] }
        let links = cfg.sources.filter { $0.enabled }
        guard !links.isEmpty else { append("Žiadne zdroje – pridaj odkazy v záložke Zdroje."); return [] }
        let now = Date()
        let devices = force ? all : all.filter { d in
            guard let last = cfg.deviceLastSuccess[d.id.uuidString] ?? cfg.lastSuccess else { return true }
            return last.addingTimeInterval(cfg.interval.seconds) <= now
        }
        guard !devices.isEmpty else { return [] }

        // 1) ktoré zariadenia sú teraz v sieti
        var online: [Device] = []
        for d in devices {
            setProgress("Hľadám \(d.name)…")
            let r = Engine.scan(kind: d.kind, command: d.kind == .iPhone ? cfg.iphoneDiscoverCommand : cfg.appleTVDiscoverCommand)
            if r.skip {
                online.append(d); append("? \(d.name): hľadanie nie je k dispozícii, skúšam priamu inštaláciu")
            } else if r.ids.contains(where: { $0.caseInsensitiveCompare(d.udid) == .orderedSame }) {
                online.append(d); append("✓ \(d.name) je v sieti")
            } else { append("… \(d.name) teraz nie je v sieti – nainštalujem hneď, ako sa objaví (odomknutý alebo na nabíjačke)") }
        }
        guard !online.isEmpty else { append("Žiadne zariadenie nie je dostupné – obnovím ho hneď, ako sa pripojí (najneskôr o 15 min skúsim znova)."); return [] }

        // 2) vyriešiť zdroje
        let resolver = Resolver(token: cfg.githubToken)
        var items: [IPAItem] = []
        for l in links {
            setProgress("Čítam zdroj \(l.url)")
            let r = resolver.resolve(l.url)
            if let e = r.error { append("⚠︎ \(e)") }
            items += r.items.map { var i = $0; i.sourceID = l.id; return i }
        }
        guard !items.isEmpty else { append("Nenašli sa žiadne IPA súbory."); return [] }

        // 3) stiahnuť a nainštalovať vždy znova (aj bez nového buildu)
        var failures = 0
        var failed = Set<UUID>()
        workingAnisette = nil
        anisetteDead = false
        configuredAnisette = cfg.anisetteURL
        for item in items {
            setProgress("Sťahujem \(item.name)")
            let allowedIDs = cfg.sources.first(where: { $0.id == item.sourceID })?.deviceIDs ?? []
            // prázdny výber = automaticky: tvOS IPA → Apple TV, iOS IPA → iPhone/iPad
            func targets(_ platform: String?) -> [Device] {
                if !allowedIDs.isEmpty { return online.filter { allowedIDs.contains($0.id) } }
                guard let k = IPAInfo.kind(for: platform) else { return online }
                return online.filter { $0.kind == k }
            }
            let known = platformCache[item.name] ?? cfg.platformCache[item.name]
            let pre = targets(known)
            if pre.isEmpty { continue }
            guard var file = resolver.download(item) else {
                append("✗ Sťahovanie \(item.name) zlyhalo"); failures += 1
                pre.forEach { failed.insert($0.id) }; continue
            }
            let platform = IPAInfo.platform(of: file) ?? known
            if let p = platform { rememberPlatform(p, item: item) }
            let wanted = targets(platform)
            let kindText = platform == "tvos" ? " (Apple TV)" : platform == "ios" ? " (iPhone/iPad)" : ""
            append("Stiahnuté: \(item.name) \(item.version)\(kindText)")
            if wanted.isEmpty { continue }

            if !cfg.signCommand.trimmingCharacters(in: .whitespaces).isEmpty {
                let out = Store.cacheDir.appendingPathComponent("signed-" + file.lastPathComponent)
                try? FileManager.default.removeItem(at: out)
                let cmd = Shell.fill(cfg.signCommand, values: ["ipa": file.path, "out": out.path, "name": item.name])
                let r = Shell.run(cmd)
                if r.status == 0, FileManager.default.fileExists(atPath: out.path) { file = out }
                else { append("✗ Podpis \(item.name) zlyhal: \(r.output.suffix(300))"); failures += 1; wanted.forEach { failed.insert($0.id) }; continue }
            }

            for d in wanted {
                setProgress("Inštalujem \(item.name) → \(d.name)")
                let tpl = d.kind == .iPhone ? cfg.iphoneInstallCommand : cfg.appleTVInstallCommand
                let cmd = Shell.fill(tpl, values: ["udid": d.udid, "ipa": file.path, "name": item.name])
                var r = Shell.run(anisettePrefix() + cmd, timeout: 300)
                if r.status != 0, r.output.contains("Anisette error") || r.output.contains("anisette") && r.output.contains("decoding") {
                    r = retryWithOtherAnisette(cmd, failed: r)
                }
                if r.status == 0 { append("✓ \(item.name) → \(d.name)") }
                else {
                    var why = Engine.errorText(r.output)
                    if r.output.contains("Anisette error") { why = "anisette server (pomocný server pre prihlásenie k Applu) neodpovedá. Skúsim znova neskôr; server sa dá zmeniť v Nastaveniach." }
                    else if r.output.contains("No account selected") { why = "nie si prihlásený Apple ID – prihlás sa v Nastaveniach (Podpisovanie cez Apple ID)." }
                    else if r.status == 15 || r.output.contains("socket io failed") || r.output.contains("Device ID") { why = "spojenie so zariadením sa prerušilo (iPhone zamknutý alebo mimo Wi‑Fi). Skúsim znova, keď sa objaví." }
                    else if r.output.range(of: "(status|HTTP|code)[^0-9]{0,4}503", options: .regularExpression) != nil { why += "  → Server Applu vrátil 503 (skús iný anisette server v Nastaveniach)." }
                    append("✗ \(item.name) → \(d.name): \(why)"); failures += 1; failed.insert(d.id)
                }
            }
        }
        append(failures == 0 ? "Hotovo." : "Hotovo, \(failures) chýb – zariadenia s chybou skúsim znova o 15 min alebo hneď po pripojení.")
        return online.map { $0.id }.filter { !failed.contains($0) }
    }

    /// Anisette server, ktorý v tomto behu naozaj funguje (ak bolo treba prepnúť)
    private var workingAnisette: String?
    private var anisetteDead = false
    private var configuredAnisette = ""

    private func anisettePrefix() -> String {
        guard let u = workingAnisette else { return "" }
        return "export PLUME_ANISETTE_URL=\(Shell.quote(u)); "
    }

    /// Nastavený anisette server nefunguje – vyskúšaj ďalšie a zapamätaj si ten, ktorý ide.
    private func retryWithOtherAnisette(_ cmd: String, failed: (status: Int32, output: String)) -> (status: Int32, output: String) {
        if anisetteDead { return failed }
        let current = workingAnisette ?? configuredAnisette
        append("⚠︎ Anisette server \(current) nefunguje, skúšam iné…")
        var last = failed
        for server in AnisetteServers.candidates(current: current).dropFirst().prefix(8) {
            setProgress("Skúšam anisette server \(server)")
            let r = Shell.run("export PLUME_ANISETTE_URL=\(Shell.quote(server)); " + cmd, timeout: 300)
            last = r
            if r.status == 0 || !r.output.contains("Anisette error") {
                workingAnisette = server
                append("✓ Funguje anisette server \(server) – odteraz ho používam.")
                DispatchQueue.main.async { self.config.anisetteURL = server }
                return r
            }
        }
        anisetteDead = true
        append("✗ Žiadny anisette server teraz neodpovedá – skúsim znova neskôr.")
        return last
    }

    /// Typy IPA zistené počas behu (kým sa zapíšu do nastavení na hlavnom vlákne)
    private var platformCache: [String: String] = [:]

    private func rememberPlatform(_ p: String, item: IPAItem) {
        platformCache[item.name] = p
        DispatchQueue.main.async {
            var c = self.config
            var changed = false
            if c.platformCache[item.name] != p { c.platformCache[item.name] = p; changed = true }
            if let i = c.sources.firstIndex(where: { $0.id == item.sourceID }), !c.sources[i].detected.contains(p) {
                c.sources[i].detected.append(p); changed = true
            }
            if changed { self.config = c }
        }
    }

    // MARK: zisťovanie zariadení

    /// Zistí UDID zariadení v sieti. `skip` = zisťovanie nie je možné (potom sa skúsi priama inštalácia).
    static func scan(kind: DeviceKind, command: String) -> (ids: [String], labels: [String], skip: Bool, error: String?) {
        let cmd = command.trimmingCharacters(in: .whitespaces)
        if cmd.isEmpty { return ([], [], true, nil) }
        if cmd == "builtin" {
            let r = Usbmuxd.listDevices()
            if let e = r.error { return ([], [], false, e) }
            return (r.devices.map { $0.udid }, r.devices.map { $0.udid + ($0.wifi ? "  (Wi‑Fi)" : "  (USB)") }, false, nil)
        }
        let r = Shell.run(cmd, timeout: 60)
        if r.status == 127 { return ([], [], true, nil) }
        let regex = try? NSRegularExpression(pattern: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40}|[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}")
        let ns = r.output as NSString
        let found = Array(Set(regex?.matches(in: r.output, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) } ?? [])).sorted()
        return (found, found, false, nil)
    }

    func discover(kind: DeviceKind, completion: @escaping ([String], String) -> Void) {
        let cmd = kind == .iPhone ? config.iphoneDiscoverCommand : config.appleTVDiscoverCommand
        queue.async {
            let r = Engine.scan(kind: kind, command: cmd)
            var msg = ""
            if let e = r.error { msg = "Chyba: " + e }
            
            else if r.skip { msg = "Hľadanie nie je dostupné – zadaj UDID ručne." }
            else if r.ids.isEmpty {
                msg = "Nič sa nenašlo. iPhone musí byť odomknutý a spárovaný s týmto Macom (raz káblom, „Dôverovať“). Pre Wi‑Fi zapni vo Finderi pri iPhone „Zobraziť pri pripojení cez Wi‑Fi“; Mac a zariadenie musia byť v rovnakej sieti. Apple TV musí byť s Macom spárovaná."
            } else { msg = "Nájdené: " + r.labels.joined(separator: ", ") + ". Klikni na UDID, aby sa vyplnilo." }
            DispatchQueue.main.async { completion(r.ids, msg) }
        }
    }
}
