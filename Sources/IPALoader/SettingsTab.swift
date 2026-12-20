import AppKit

final class SettingsTab: NSObject, NSTextFieldDelegate {
    let view = NSView()
    private let engine = Engine.shared
    private let updater = Updater.shared

    private let intervalControl = NSSegmentedControl(labels: RefreshInterval.allCases.map { $0.title },
                                                     trackingMode: .selectOne, target: nil, action: nil)
    private var loginBox: NSButton!
    private var autoUpdateBox: NSButton!
    private let updateStatus = UI.label("", size: 11, secondary: true)
    private var updateNowButton: NSButton!
    private var checkButton: NSButton!
    let appleIDField = UI.field("Apple ID e-mail")
    let accountStatus = UI.label("", size: 12)
    let transferStatus = UI.label("", size: 11, secondary: true)
    private var accountTimer: Timer?
    private var loginButton: NSButton!
    private var logoutButton: NSButton!

    private let textSettings: [(title: String, key: WritableKeyPath<Config, String>)] = [
        ("Anisette server pre prihlásenie Apple ID (predvolený: https://ani.sidestore.io)", \Config.anisetteURL),
        ("GitHub token (voliteľné, proti limitu API)", \Config.githubToken),
        ("Príkaz inštalácie – iPhone ({udid} {ipa})", \Config.iphoneInstallCommand),
        ("Príkaz inštalácie – Apple TV ({udid} {ipa})", \Config.appleTVInstallCommand),
        ("Hľadanie iPhonu v sieti („builtin“ = vstavané)", \Config.iphoneDiscoverCommand),
        ("Hľadanie Apple TV v sieti (prázdne = nehľadať)", \Config.appleTVDiscoverCommand),
        ("Vlastný podpis pred inštaláciou (voliteľné, {ipa} {out})", \Config.signCommand)
    ]
    private var textFields: [NSTextField] = []

    override init() {
        super.init()
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = doc
        UI.pin(scroll, in: view)
        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: scroll.contentView.topAnchor)
        ])

        // Plán
        intervalControl.target = self
        intervalControl.action = #selector(intervalChanged)
        intervalControl.translatesAutoresizingMaskIntoConstraints = false
        loginBox = UI.checkbox("Spúšťať IPA Loader pri štarte Macu", self, #selector(loginChanged))

        // Aktualizácie
        autoUpdateBox = UI.checkbox("Aktualizovať aplikáciu automaticky", self, #selector(autoUpdateChanged))
        checkButton = UI.button("Skontrolovať aktualizácie", self, #selector(checkUpdates))
        updateNowButton = UI.button("Aktualizovať teraz", self, #selector(updateNow))
        updateStatus.lineBreakMode = .byTruncatingTail
        updateStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let updateRow = UI.row([checkButton, updateNowButton, updateStatus])

        // Apple ID
        let signerInfo = UI.wrapping(Shell.bundledSigner
            ? "Podpis a inštaláciu robí vstavaný nástroj plumesign. Prihlás sa raz: zadáš e-mail, klikneš Prihlásiť a v Termináli zadáš heslo a 2FA kód. IPA Loader heslo nevidí ani neukladá. Podpis platí 7 dní, preto sa appky obnovujú podľa intervalu."
            : "Vstavaný nástroj plumesign v tejto verzii chýba – použi vlastný príkaz podpisu nižšie.")
        appleIDField.widthAnchor.constraint(equalToConstant: 240).isActive = true
        loginButton = UI.button("Prihlásiť (otvorí Terminál)", self, #selector(loginAppleID))
        logoutButton = UI.button("Odhlásiť", self, #selector(logoutAppleID))
        let appleRow = UI.row([appleIDField, loginButton, logoutButton])
        let transferRow = UI.row([UI.button("Exportovať nastavenia…", self, #selector(exportSettings)),
                                  UI.button("Importovať nastavenia…", self, #selector(importSettings)), transferStatus])
        transferStatus.lineBreakMode = .byTruncatingTail
        transferStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let e = AppleAccount.signedInEmail { appleIDField.stringValue = e }
        // stav prihlásenia sa priebežne obnovuje (prihlásenie prebieha v Termináli)
        accountTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshAccount() }

        // Rozšírené
        var advanced: [NSView] = []
        for (i, s) in textSettings.enumerated() {
            let f = UI.field("")
            f.stringValue = engine.config[keyPath: s.key]
            f.tag = i
            f.delegate = self
            textFields.append(f)
            let col = UI.column([UI.label(s.title, size: 11, secondary: true), f], spacing: 3)
            UI.fullWidth([f], in: col)
            advanced.append(col)
        }

        let about = makeAbout()

        var items: [NSView] = [
            UI.label("Plán obnovy", bold: true),
            intervalControl,
            UI.wrapping("Appky sa preinštalujú vždy po uplynutí intervalu, aj keď nevyšiel nový build."),
            loginBox,
            separator(),
            UI.label("Aktualizácie", bold: true),
            autoUpdateBox, updateRow,
            separator(),
            UI.label("Podpisovanie cez Apple ID", bold: true),
            signerInfo, accountStatus, appleRow,
            separator(),
            UI.label("Preniesť na iný Mac", bold: true),
            UI.wrapping("Export uloží zdroje, zariadenia, plán aj prihlásenie Apple ID do jedného súboru. Na druhom Macu ho naimportuj – bude používať ten istý podpisový certifikát, takže si Macy nebudú navzájom rušiť podpis. Súbor obsahuje prihlásenie, nikomu ho neposielaj."),
            transferRow,
            separator(),
            UI.label("Rozšírené", bold: true)
        ]
        items += advanced
        items += [separator(), UI.label("O aplikácii", bold: true), about]

        let stack = UI.column(items, spacing: 10)
        doc.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -20)
        ])
        let wide = items.filter { !($0 is NSButton) && !($0 is NSSegmentedControl) }
        UI.fullWidth(wide, in: stack)
        refresh()
    }

    private func separator() -> NSView {
        let b = NSBox()
        b.boxType = .separator
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    private func makeAbout() -> NSView {
        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let name = UI.label("IPA Loader", bold: true, size: 15)
        let version = UI.label(updater.versionText + " · macOS 11 Big Sur a novší", size: 11, secondary: true)
        let desc = UI.wrapping("Automaticky sťahuje .ipa z tvojich repozitárov, podpisuje ich tvojím Apple ID a pravidelne ich preinštalováva do iPhonu a Apple TV v rovnakej sieti.")
        let credit = UI.wrapping("Podpisovanie: plumesign z projektu Impactor (open-source, licencia MIT).")
        let link = UI.button("Projekt na GitHube", self, #selector(openGitHub))
        let text = UI.column([name, version, desc, credit, link], spacing: 4)
        UI.fullWidth([desc, credit], in: text)
        let row = UI.row([icon, text], spacing: 14)
        row.alignment = .top
        return row
    }

    // MARK: akcie

    @objc func intervalChanged() {
        let i = intervalControl.selectedSegment
        guard i >= 0, i < RefreshInterval.allCases.count else { return }
        engine.config.interval = RefreshInterval.allCases[i]
    }

    @objc func loginChanged() {
        let on = loginBox.state == .on
        engine.config.launchAtLogin = on
        LoginItem.set(enabled: on)
    }

    @objc func autoUpdateChanged() { engine.config.autoUpdate = autoUpdateBox.state == .on }
    @objc func checkUpdates() { updater.check(install: false) }
    @objc func updateNow() { updater.install() }

    @objc func loginAppleID() {
        let email = appleIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { updateStatus.stringValue = ""; NSSound.beep(); return }
        let bin = (Bundle.main.resourcePath ?? "") + "/bin/plumesign"
        let u = engine.config.anisetteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = u.isEmpty ? "" : "PLUME_ANISETTE_URL=\(Shell.quote(u)) "
        Shell.inTerminal("clear; \(prefix)\(Shell.quote(bin)) account login -u \(Shell.quote(email))")
    }

    @objc func logoutAppleID() {
        DispatchQueue.global().async {
            _ = Shell.run("plumesign account logout", timeout: 30)
            DispatchQueue.main.async { self.refreshAccount() }
        }
    }

    private var lastAccount: String?? = .none
    func refreshAccount() {
        let e = AppleAccount.signedInEmail
        if case .some(let prev) = lastAccount, prev == e { return }
        lastAccount = .some(e)
        if let e = e {
            accountStatus.stringValue = "✓ Prihlásený ako \(e) – prihlásenie je uložené, netreba ho opakovať."
            accountStatus.textColor = .systemGreen
            if appleIDField.stringValue.isEmpty { appleIDField.stringValue = e }
        } else {
            accountStatus.stringValue = "Nie si prihlásený. Zadaj Apple ID e-mail a klikni Prihlásiť."
            accountStatus.textColor = .secondaryLabelColor
        }
        logoutButton.isEnabled = Shell.bundledSigner && e != nil
    }

    @objc func exportSettings() {
        Transfer.export(from: view.window) { [weak self] msg in self?.transferStatus.stringValue = msg }
    }
    @objc func importSettings() {
        Transfer.importFile(from: view.window) { [weak self] msg in
            guard let self = self else { return }
            self.transferStatus.stringValue = msg
            for (i, s) in self.textSettings.enumerated() where i < self.textFields.count {
                self.textFields[i].stringValue = Engine.shared.config[keyPath: s.key]
            }
            self.refresh()
        }
    }

    @objc func openGitHub() {
        if let u = URL(string: "https://github.com/s6f8ws6nmf-wq/ipa-loader") { NSWorkspace.shared.open(u) }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let f = obj.object as? NSTextField, f.tag >= 0, f.tag < textSettings.count else { return }
        engine.config[keyPath: textSettings[f.tag].key] = f.stringValue
    }

    // MARK: obnova (textové polia sa neprepisujú, aby sa nerušilo písanie)

    func refresh() {
        let c = engine.config
        if let i = RefreshInterval.allCases.firstIndex(of: c.interval) { intervalControl.selectedSegment = i }
        loginBox.state = c.launchAtLogin ? .on : .off
        autoUpdateBox.state = c.autoUpdate ? .on : .off
        updateStatus.stringValue = updater.status
        updateNowButton.isHidden = updater.availableBuild == nil
        updateNowButton.isEnabled = !updater.busy
        checkButton.isEnabled = !updater.busy
        loginButton.isEnabled = Shell.bundledSigner
        lastAccount = .none
        refreshAccount()
    }
}
