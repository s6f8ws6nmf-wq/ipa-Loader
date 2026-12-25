import AppKit

final class DevicesTab: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let view = NSView()
    private let engine = Engine.shared
    let kindPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let nameField = UI.field("Názov (napr. Môj iPhone)")
    let udidField = UI.field("UDID / identifikátor")
    private let foundPopup = NSPopUpButton(frame: .zero, pullsDown: true)
    private let message = UI.wrapping("")
    private var searchButton: NSButton!
    private let table: NSTableView
    private let scroll: NSScrollView
    private var shown: [Device] = []
    private var found: [String] = []
    /// UDID (veľkými) → Wi‑Fi? pre zariadenia, ktoré Mac práve vidí
    private var present: [String: Bool] = [:]
    private var presenceTimer: Timer?
    private var checking = false

    override init() {
        (scroll, table) = UI.table(columns: [
            ("on", "Zap.", 44, false),
            ("kind", "Typ", 110, false),
            ("name", "Názov", 160, false),
            ("udid", "UDID", 260, true),
            ("state", "Stav", 150, false),
            ("del", "", 100, false)
        ])
        super.init()
        table.dataSource = self
        table.delegate = self

        for k in DeviceKind.allCases { kindPopup.addItem(withTitle: k.title) }
        kindPopup.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        udidField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        udidField.target = self
        udidField.action = #selector(addDevice)
        let add = UI.button("Pridať", self, #selector(addDevice))
        let inputRow = UI.row([kindPopup, nameField, udidField, add])

        searchButton = UI.button("Nájsť zariadenia v sieti", self, #selector(search))
        foundPopup.translatesAutoresizingMaskIntoConstraints = false
        foundPopup.target = self
        foundPopup.action = #selector(pickFound(_:))
        foundPopup.isHidden = true
        let searchRow = UI.row([searchButton, foundPopup])

        let title = UI.label("Zariadenia", bold: true)
        let help = UI.wrapping("iPhone spáruj raz káblom (na iPhone ťukni „Dôverovať“) a vo Finderi pri iPhone zapni „Zobraziť tento iPhone pri pripojení cez Wi‑Fi“. Mac a iPhone musia byť v rovnakej sieti. Zariadenie stačí pridať raz – cez Wi‑Fi je viditeľné, keď je odomknuté alebo na nabíjačke; vtedy sa obnoví samo. Apple TV sa nájde rovnako, ak je s Macom spárovaná. Žiadne ďalšie nástroje netreba.")
        let header = UI.column([title, help, inputRow, searchRow, message], spacing: 8)
        UI.fullWidth([help, inputRow, message], in: header)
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
        presenceTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in self?.updatePresence() }
    }

    /// Živý stav: či Mac zariadenie práve vidí (kontroluje sa len pri otvorenom okne).
    func updatePresence() {
        guard !checking, view.window?.isVisible == true else { return }
        checking = true
        DispatchQueue.global().async {
            let r = Usbmuxd.listDevices()
            var map: [String: Bool] = [:]
            for f in r.devices { map[f.udid.uppercased()] = (map[f.udid.uppercased()] ?? true) && f.wifi }
            DispatchQueue.main.async {
                self.checking = false
                if map != self.present { self.present = map; self.table.reloadData() }
            }
        }
    }

    private var selectedKind: DeviceKind {
        let i = kindPopup.indexOfSelectedItem
        return i >= 0 && i < DeviceKind.allCases.count ? DeviceKind.allCases[i] : .iPhone
    }

    // MARK: akcie

    @objc func addDevice() {
        let u = udidField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { message.stringValue = "Zadaj UDID alebo ho nájdi tlačidlom „Nájsť zariadenia v sieti“."; return }
        let n = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        engine.config.devices.append(Device(name: n.isEmpty ? selectedKind.title : n, kind: selectedKind, udid: u))
        nameField.stringValue = ""
        udidField.stringValue = ""
        message.stringValue = ""
    }

    @objc func search() {
        searchButton.isEnabled = false
        searchButton.title = "Hľadám…"
        message.stringValue = ""
        engine.discover(kind: selectedKind) { [weak self] ids, msg in
            guard let self = self else { return }
            self.searchButton.isEnabled = true
            self.searchButton.title = "Nájsť zariadenia v sieti"
            self.message.stringValue = msg
            self.found = ids
            self.foundPopup.removeAllItems()
            if ids.isEmpty {
                self.foundPopup.isHidden = true
            } else {
                self.foundPopup.addItem(withTitle: "Vybrať nájdené zariadenie (\(ids.count))")
                for id in ids { self.foundPopup.addItem(withTitle: id) }
                self.foundPopup.isHidden = false
            }
        }
    }

    @objc func pickFound(_ sender: NSPopUpButton) {
        guard let t = sender.selectedItem?.title, found.contains(t) else { return }
        udidField.stringValue = t
    }

    private func index(_ sender: NSView) -> Int? {
        guard let id = sender.identifier?.uuid else { return nil }
        return engine.config.devices.firstIndex { $0.id == id }
    }

    @objc func toggleEnabled(_ sender: NSButton) {
        guard let i = index(sender) else { return }
        engine.config.devices[i].enabled = sender.state == .on
    }

    @objc func remove(_ sender: NSButton) {
        guard let i = index(sender) else { return }
        let id = engine.config.devices[i].id
        var c = engine.config
        c.devices.remove(at: i)
        for k in c.sources.indices { c.sources[k].deviceIDs.removeAll { $0 == id } }
        engine.config = c
    }

    // MARK: tabuľka

    func refresh() {
        if engine.config.devices != shown {
            shown = engine.config.devices
            table.reloadData()
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < shown.count, let col = tableColumn?.identifier.rawValue else { return nil }
        let d = shown[row]
        switch col {
        case "on":
            let b = UI.checkbox("", self, #selector(toggleEnabled(_:)))
            b.state = d.enabled ? .on : .off
            b.identifier = NSUserInterfaceItemIdentifier(uuid: d.id)
            return UI.cell(b)
        case "kind": return UI.cellLabel(d.kind.title)
        case "name": return UI.cellLabel(d.name)
        case "udid": return UI.cellLabel(d.udid, secondary: true)
        case "state":
            if let wifi = present[d.udid.uppercased()] {
                let l = UI.cellLabel(wifi ? "● v sieti (Wi‑Fi)" : "● pripojené (USB)")
                if let t = l.subviews.compactMap({ $0 as? NSTextField }).first { t.textColor = .systemGreen }
                return l
            }
            return UI.cellLabel("○ teraz nedostupné", secondary: true)
        case "del":
            let b = UI.button("Odstrániť", self, #selector(remove(_:)))
            b.identifier = NSUserInterfaceItemIdentifier(uuid: d.id)
            return UI.cell(b)
        default: return nil
        }
    }
}
