import AppKit

final class SourcesTab: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let view = NSView()
    private let engine = Engine.shared
    let urlField = UI.field("https://github.com/autor/aplikacia")
    private let table: NSTableView
    private let scroll: NSScrollView
    private var shownSources: [SourceLink] = []
    private var shownDevices: [Device] = []

    override init() {
        (scroll, table) = UI.table(columns: [
            ("on", "Zap.", 44, false),
            ("url", "Odkaz", 380, true),
            ("dev", "Zariadenia", 240, false),
            ("del", "", 100, false)
        ])
        super.init()
        table.dataSource = self
        table.delegate = self

        let title = UI.label("Odkazy na repozitáre / aplikácie", bold: true)
        let help = UI.wrapping("Podporované: priamy odkaz na .ipa, GitHub repozitár (berie sa najnovší release s .ipa) a JSON zdroj (AltStore / SideStore). Zariadenie sa vyberie automaticky: appka pre Apple TV (tvOS) ide na Apple TV, appka pre iPhone (iOS) na iPhone/iPad. V stĺpci Zariadenia to môžeš zmeniť ručne.")
        urlField.target = self
        urlField.action = #selector(addSource)
        let add = UI.button("Pridať", self, #selector(addSource))
        let inputRow = UI.row([urlField, add])
        urlField.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let header = UI.column([title, help, inputRow], spacing: 8)
        UI.fullWidth([help, inputRow], in: header)
        view.addSubview(header); view.addSubview(scroll)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16)
        ])
        refresh()
    }

    // MARK: akcie

    @objc func addSource() {
        let t = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        engine.config.sources.append(SourceLink(url: t))
        urlField.stringValue = ""
    }

    private func index(_ sender: NSView) -> Int? {
        guard let id = sender.identifier?.uuid else { return nil }
        return engine.config.sources.firstIndex { $0.id == id }
    }

    @objc func toggleEnabled(_ sender: NSButton) {
        guard let i = index(sender) else { return }
        engine.config.sources[i].enabled = sender.state == .on
    }

    @objc func remove(_ sender: NSButton) {
        guard let i = index(sender) else { return }
        engine.config.sources.remove(at: i)
    }

    @objc func pickDevice(_ sender: NSPopUpButton) {
        guard let i = index(sender), let item = sender.selectedItem else { return }
        let rep = item.representedObject as? String ?? ""
        if rep == "all" {
            engine.config.sources[i].deviceIDs = []
        } else if let did = UUID(uuidString: rep) {
            var ids = engine.config.sources[i].deviceIDs
            if let k = ids.firstIndex(of: did) { ids.remove(at: k) } else { ids.append(did) }
            engine.config.sources[i].deviceIDs = ids
        }
    }

    // MARK: tabuľka

    func refresh() {
        let s = engine.config.sources, d = engine.config.devices
        if s != shownSources || d != shownDevices {
            shownSources = s; shownDevices = d
            table.reloadData()
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shownSources.count }

    private func autoText(_ s: SourceLink) -> String {
        let kinds = s.detected.map { $0 == "tvos" ? "Apple TV" : "iPhone/iPad" }
        return kinds.isEmpty ? "Automaticky" : "Automaticky → " + Array(Set(kinds)).sorted().joined(separator: " + ")
    }

    private func summary(_ s: SourceLink) -> String {
        if s.deviceIDs.isEmpty { return autoText(s) }
        let names = shownDevices.filter { s.deviceIDs.contains($0.id) }.map { $0.name }
        return names.isEmpty ? autoText(s) : names.joined(separator: ", ")
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < shownSources.count, let col = tableColumn?.identifier.rawValue else { return nil }
        let s = shownSources[row]
        switch col {
        case "on":
            let b = UI.checkbox("", self, #selector(toggleEnabled(_:)))
            b.state = s.enabled ? .on : .off
            b.identifier = NSUserInterfaceItemIdentifier(uuid: s.id)
            return UI.cell(b)
        case "url":
            return UI.cellLabel(s.url)
        case "dev":
            let p = NSPopUpButton(frame: .zero, pullsDown: true)
            p.identifier = NSUserInterfaceItemIdentifier(uuid: s.id)
            p.addItem(withTitle: summary(s))
            let all = NSMenuItem(title: "Automaticky (podľa typu appky)", action: nil, keyEquivalent: "")
            all.representedObject = "all"
            all.state = s.deviceIDs.isEmpty ? .on : .off
            p.menu?.addItem(all)
            if !shownDevices.isEmpty { p.menu?.addItem(.separator()) }
            for d in shownDevices {
                let it = NSMenuItem(title: d.name, action: nil, keyEquivalent: "")
                it.representedObject = d.id.uuidString
                it.state = s.deviceIDs.contains(d.id) ? .on : .off
                p.menu?.addItem(it)
            }
            p.target = self
            p.action = #selector(pickDevice(_:))
            p.translatesAutoresizingMaskIntoConstraints = false
            p.widthAnchor.constraint(equalToConstant: 226).isActive = true
            return UI.cell(p)
        case "del":
            let b = UI.button("Odstrániť", self, #selector(remove(_:)))
            b.identifier = NSUserInterfaceItemIdentifier(uuid: s.id)
            return UI.cell(b)
        default:
            return nil
        }
    }
}
