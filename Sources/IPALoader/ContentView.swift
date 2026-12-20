import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: Engine
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Prehľad").tag(0)
                Text("Zdroje").tag(1)
                Text("Zariadenia").tag(2)
                Text("Nastavenia").tag(3)
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(12)
            Divider()
            Group {
                switch tab {
                case 0: OverviewView()
                case 1: SourcesView()
                case 2: DevicesView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct OverviewView: View {
    @EnvironmentObject var engine: Engine
    static let df: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Posledná úspešná obnova: " + (engine.config.lastSuccess.map { OverviewView.df.string(from: $0) } ?? "zatiaľ nikdy"))
                    Text("Ďalšia obnova: " + (engine.nextDue.map { $0 <= Date() ? "hneď ako bude zariadenie v sieti" : OverviewView.df.string(from: $0) } ?? "pri najbližšom spustení"))
                        .foregroundColor(.secondary)
                    Text("Interval: \(engine.config.interval.title)").foregroundColor(.secondary)
                }
                Spacer()
                if engine.running {
                    ProgressView().scaleEffect(0.6)
                    Text(engine.progress).font(.caption).foregroundColor(.secondary)
                }
                Button("Obnoviť teraz") { engine.run(force: true) }.disabled(engine.running)
            }
            Text("Záznam").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(engine.log.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(8)
            }
            .background(Color(NSColor.textBackgroundColor))
            .cornerRadius(8)
        }
        .padding(16)
    }
}

struct SourcesView: View {
    @EnvironmentObject var engine: Engine
    @State private var newURL = ""

    func index(_ id: UUID) -> Int? { engine.config.sources.firstIndex { $0.id == id } }

    func summary(_ s: SourceLink) -> String {
        if s.deviceIDs.isEmpty { return "Všetky zariadenia" }
        let names = engine.config.devices.filter { s.deviceIDs.contains($0.id) }.map { $0.name }
        return names.isEmpty ? "Všetky zariadenia" : names.joined(separator: ", ")
    }

    func toggleDevice(_ sid: UUID, _ did: UUID) {
        guard let i = index(sid) else { return }
        var ids = engine.config.sources[i].deviceIDs
        if let k = ids.firstIndex(of: did) { ids.remove(at: k) } else { ids.append(did) }
        engine.config.sources[i].deviceIDs = ids
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Odkazy na repozitáre / aplikácie").font(.headline)
            Text("Podporované: priamy odkaz na .ipa, GitHub repozitár (berie sa najnovší release s .ipa), JSON zdroj (AltStore / SideStore). Pri každom odkaze vyber, na ktoré zariadenia pôjde.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                TextField("https://github.com/autor/aplikacia", text: $newURL)
                Button("Pridať") {
                    let t = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    engine.config.sources.append(SourceLink(url: t))
                    newURL = ""
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                ForEach(engine.config.sources) { s in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { index(s.id).map { engine.config.sources[$0].enabled } ?? false },
                            set: { v in if let i = index(s.id) { engine.config.sources[i].enabled = v } }
                        )).labelsHidden()
                        Text(s.url).lineLimit(1)
                        Spacer()
                        Menu {
                            Button(action: { if let i = index(s.id) { engine.config.sources[i].deviceIDs = [] } }) {
                                Text((s.deviceIDs.isEmpty ? "✓ " : "    ") + "Všetky zariadenia")
                            }
                            ForEach(engine.config.devices) { d in
                                Button(action: { toggleDevice(s.id, d.id) }) {
                                    Text((s.deviceIDs.contains(d.id) ? "✓ " : "    ") + d.name)
                                }
                            }
                        } label: {
                            Text(summary(s))
                        }
                        .frame(width: 200)
                        Button("Odstrániť") { engine.config.sources.removeAll { $0.id == s.id } }
                    }
                    Divider()
                }
                }.padding(8)
            }
            .background(Color(NSColor.textBackgroundColor))
            .cornerRadius(8)
        }
        .padding(16)
    }
}

struct DevicesView: View {
    @EnvironmentObject var engine: Engine
    @State private var name = ""
    @State private var udid = ""
    @State private var kind: DeviceKind = .iPhone
    @State private var found: [String] = []
    @State private var searching = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Zariadenia").font(.headline)
            Text("iPhone spáruj raz káblom (Dôverovať) a vo Finderi zapni „Zobraziť pri pripojení cez Wi‑Fi“. Žiadne ďalšie nástroje netreba.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Picker("", selection: $kind) {
                    ForEach(DeviceKind.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(SegmentedPickerStyle()).frame(width: 220).labelsHidden()
                TextField("Názov", text: $name).frame(width: 140)
                TextField("UDID / identifikátor", text: $udid)
                Button("Pridať") {
                    let u = udid.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !u.isEmpty else { return }
                    engine.config.devices.append(Device(name: name.isEmpty ? kind.title : name, kind: kind, udid: u))
                    name = ""; udid = ""
                }
            }
            HStack {
                Button(searching ? "Hľadám…" : "Nájsť zariadenia v sieti") {
                    searching = true
                    message = ""
                    engine.discover(kind: kind) { r, m in found = r; message = m; searching = false }
                }.disabled(searching)
                ForEach(found, id: \.self) { f in
                    Button(f) { udid = f }.font(.caption)
                }
            }
            if !message.isEmpty {
                Text(message).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                ForEach(engine.config.devices) { d in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { d.enabled },
                            set: { v in if let i = engine.config.devices.firstIndex(where: { $0.id == d.id }) { engine.config.devices[i].enabled = v } }
                        )).labelsHidden()
                        Image(systemName: d.kind == .iPhone ? "iphone" : "tv")
                        VStack(alignment: .leading) {
                            Text(d.name)
                            Text(d.udid).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Odstrániť") {
                            engine.config.devices.removeAll { $0.id == d.id }
                            for k in engine.config.sources.indices { engine.config.sources[k].deviceIDs.removeAll { $0 == d.id } }
                        }
                    }
                    Divider()
                }
                }.padding(8)
            }
            .background(Color(NSColor.textBackgroundColor))
            .cornerRadius(8)
        }
        .padding(16)
    }
}

struct SettingsView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject var updater = Updater.shared
    @State private var appleID = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Obnovovať:")
                    Picker("", selection: $engine.config.interval) {
                        ForEach(RefreshInterval.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(SegmentedPickerStyle())
                }
                Text("Aplikácie sa preinštalujú vždy po uplynutí intervalu, aj keď nevyšiel nový build.")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Spúšťať aplikáciu pri štarte Macu", isOn: Binding(
                    get: { engine.config.launchAtLogin },
                    set: { engine.config.launchAtLogin = $0; LoginItem.set(enabled: $0) }
                ))
                Text("Aktualizácie").font(.headline)
                Toggle("Aktualizovať aplikáciu automaticky", isOn: $engine.config.autoUpdate)
                HStack {
                    Text(updater.versionText).font(.caption).foregroundColor(.secondary)
                    Text(updater.status).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    if updater.availableBuild != nil {
                        Button("Aktualizovať teraz") { updater.install() }.disabled(updater.busy)
                    }
                    Button("Skontrolovať") { updater.check(install: false) }.disabled(updater.busy)
                }
                Text("Podpisovanie cez Apple ID").font(.headline)
                Text(Shell.bundledSigner
                     ? "Podpis a inštaláciu robí vstavaný nástroj plumesign (open-source). Prihlás sa raz – zadáš Apple ID, heslo a 2FA kód v Termináli. Platnosť podpisu je 7 dní, preto sa appky obnovujú podľa intervalu."
                     : "Vstavaný nástroj plumesign v tejto verzii chýba – použi príkaz podpisu nižšie (napr. zsign).")
                    .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("Apple ID e-mail", text: $appleID).frame(width: 220)
                    Button("Prihlásiť (otvorí Terminál)") {
                        let bin = (Bundle.main.resourcePath ?? "") + "/bin/plumesign"
                        Shell.inTerminal("\(Shell.quote(bin)) account login -u \(Shell.quote(appleID))")
                    }.disabled(!Shell.bundledSigner || appleID.isEmpty)
                    Button("Odhlásiť") { _ = Shell.run("plumesign account logout") }
                        .disabled(!Shell.bundledSigner)
                }
                field("GitHub token (voliteľné, proti limitu API)", $engine.config.githubToken)
                field("Príkaz inštalácie – iPhone ({udid} {ipa})", $engine.config.iphoneInstallCommand)
                field("Príkaz inštalácie – Apple TV ({udid} {ipa})", $engine.config.appleTVInstallCommand)
                field("Hľadanie iPhone v sieti", $engine.config.iphoneDiscoverCommand)
                field("Hľadanie Apple TV v sieti", $engine.config.appleTVDiscoverCommand)
                field("Podpis pred inštaláciou (voliteľné, {ipa} {out})", $engine.config.signCommand)
Text("iPhone nepotrebuje žiadne ďalšie nástroje. Apple TV (experimentálne) vyžaduje pymobiledevice3.")
                    .font(.caption).foregroundColor(.secondary)
            }.padding(16)
        }
    }

    func field(_ title: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField("", text: b)
        }
    }
}
