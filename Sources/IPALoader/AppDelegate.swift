import AppKit

/// Okno, v ktorom fungujú Cmd+C/V/X/A/Z/W aj bez viditeľného menu (appka žije len v hornej lište).
final class EditingWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased() {
            let shift = event.modifierFlags.contains(.shift)
            var action: Selector?
            switch key {
            case "x": action = #selector(NSText.cut(_:))
            case "c": action = #selector(NSText.copy(_:))
            case "v": action = #selector(NSText.paste(_:))
            case "a": action = #selector(NSText.selectAll(_:))
            case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
            case "w": performClose(nil); return true
            default: break
            }
            if let a = action, NSApp.sendAction(a, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class MainWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let tabView = NSTabView()
    let overview = OverviewTab()
    let sources = SourcesTab()
    let devices = DevicesTab()
    let settings = SettingsTab()

    override init() {
        window = EditingWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "IPA Loader"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 760, height: 520)
        window.delegate = self
        window.setFrameAutosaveName("IPALoaderMain")

        for (title, v) in [("Prehľad", overview.view), ("Zdroje", sources.view),
                           ("Zariadenia", devices.view), ("Nastavenia", settings.view)] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = v
            tabView.addTabViewItem(item)
        }
        let content = NSView()
        UI.pin(tabView, in: content, inset: 10)
        window.contentView = content
        if window.frame.origin == .zero { window.center() }

        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: .engineChanged, object: nil)
    }

    @objc func refresh() {
        overview.refresh()
        sources.refresh()
        devices.refresh()
        settings.refresh()
    }

    func show(tab: Int? = nil) {
        if let t = tab, t >= 0, t < tabView.numberOfTabViewItems { tabView.selectTabViewItem(at: t) }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let engine = Engine.shared
    var main: MainWindowController!
    var statusItem: NSStatusItem?
    var statusLine: NSMenuItem?
    var runItem: NSMenuItem?
    var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)     // bez ikony v Docku – všetko je v hornej lište
        buildMainMenu()
        main = MainWindowController()

        if CommandLine.arguments.contains("--selftest") { runSelfTest(); return }

        // Vždy len jedna kópia appky – dve kópie by si navzájom prepisovali nastavenia a obnovovali dvakrát.
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.ipaloader.app")
            .filter { $0.processIdentifier != me }
        if !others.isEmpty {
            if !CommandLine.arguments.contains("--background") {
                DistributedNotificationCenter.default().postNotificationName(.init("com.ipaloader.app.show"), object: nil, userInfo: nil, deliverImmediately: true)
                others.first?.activate(options: [.activateIgnoringOtherApps])
            }
            NSApp.terminate(nil); return
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.ipaloader.app.show"), object: nil, queue: .main) { [weak self] _ in
            self?.main.show()
        }

        // Zabráni App Nap, aby plánovač bežal aj na pozadí
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.background, .suddenTerminationDisabled, .automaticTerminationDisabled],
            reason: "IPA Loader plánovač")

        if !engine.config.loginItemConfigured {
            engine.config.launchAtLogin = true
            engine.config.loginItemConfigured = true
        }
        LoginItem.set(enabled: engine.config.launchAtLogin)

        setupStatusItem()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshStatus), name: .engineChanged, object: nil)

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.engine.checkDue() }
        }

        engine.start()
        // obnova hneď, ako sa iPhone / Apple TV objaví (kábel alebo Wi‑Fi), nie až pri ďalšej kontrole
        Usbmuxd.startListening { [weak self] udid in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.engine.deviceAppeared(udid) }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.autoCheckUpdate() }
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.autoCheckUpdate() }

        let background = CommandLine.arguments.contains("--background")
        if !background || (engine.config.sources.isEmpty && engine.config.devices.isEmpty) {
            main.show()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        main.show()
        return true
    }

    // MARK: menu aplikácie

    func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "O aplikácii IPA Loader", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Nastavenia…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Skontrolovať aktualizácie…", action: #selector(checkUpdate), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Skryť IPA Loader", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Skryť ostatné", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Zobraziť všetko", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ukončiť IPA Loader", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let edit = NSMenu(title: "Upraviť")
        edit.addItem(withTitle: "Späť", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Znova", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Vystrihnúť", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopírovať", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Vložiť", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Vybrať všetko", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let win = NSMenu(title: "Okno")
        win.addItem(withTitle: "Minimalizovať", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Zavrieť", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(.separator())
        win.addItem(withTitle: "IPA Loader", action: #selector(openWindow), keyEquivalent: "0").target = self
        windowItem.submenu = win
        NSApp.windowsMenu = win

        NSApp.mainMenu = mainMenu
    }

    @objc func showAbout() {
        let credits = NSAttributedString(
            string: "Automatické načítavanie a obnovovanie .ipa do iPhonu a Apple TV.\nPodpisovanie: plumesign (Impactor, licencia MIT).",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            NSApplication.AboutPanelOptionKey.credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "© 2026"
        ])
    }

    @objc func showSettings() { main.show(tab: 3) }
    @objc func openWindow() { main.show() }
    @objc func checkUpdate() { Updater.shared.check(install: false); main.show(tab: 3) }
    @objc func runNow() { engine.run(force: true) }
    @objc func quitApp() { NSApp.terminate(nil) }

    func autoCheckUpdate() {
        guard engine.config.autoUpdate else { return }
        Updater.shared.check(install: true, canInstallNow: { [weak self] in !(self?.engine.running ?? false) })
    }

    // MARK: horná lišta

    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let img = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "IPA Loader") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "IPA"
            }
        }
        let menu = NSMenu()
        let line = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        line.isEnabled = false
        menu.addItem(line)
        menu.addItem(.separator())
        let run = NSMenuItem(title: "Obnoviť teraz", action: #selector(runNow), keyEquivalent: "")
        run.target = self
        menu.addItem(run)
        let open = NSMenuItem(title: "Otvoriť IPA Loader…", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let settingsItem = NSMenuItem(title: "Nastavenia…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let aboutItem = NSMenuItem(title: "O aplikácii IPA Loader", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        let upd = NSMenuItem(title: "Skontrolovať aktualizácie", action: #selector(checkUpdate), keyEquivalent: "")
        upd.target = self
        menu.addItem(upd)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Ukončiť IPA Loader", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
        statusLine = line
        runItem = run
        refreshStatus()
    }

    @objc func refreshStatus() {
        let df = DateFormatter(); df.dateStyle = .short; df.timeStyle = .short
        if engine.running {
            statusLine?.title = engine.progress.isEmpty ? "Beží obnova…" : engine.progress
        } else if let last = engine.config.lastSuccess {
            statusLine?.title = "Posledná obnova: " + df.string(from: last)
        } else {
            statusLine?.title = "Zatiaľ bez obnovy"
        }
        runItem?.isEnabled = !engine.running
    }

    // MARK: test pre CI – prejde všetky obrazovky a akcie

    func runSelfTest() {
        func spin(_ t: TimeInterval = 0.4) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        func step(_ name: String) {
            main.refresh()
            spin()
            main.window.contentView?.layoutSubtreeIfNeeded()
            print("SELFTEST \(name)")
        }
        main.show()
        for i in 0..<4 { main.tabView.selectTabViewItem(at: i); step("tab \(i)") }

        main.tabView.selectTabViewItem(at: 2)
        main.devices.nameField.stringValue = "Test iPhone"
        main.devices.udidField.stringValue = "00008030-001234567890802E"
        main.devices.addDevice(); step("device added")

        main.tabView.selectTabViewItem(at: 1)
        main.sources.urlField.stringValue = "https://github.com/example/app"
        main.sources.addSource(); step("source added")
        main.sources.urlField.stringValue = "https://example.com/app.ipa"
        main.sources.addSource(); step("second source added")
        engine.config.sources[0].deviceIDs = [engine.config.devices[0].id]
        step("device assigned")

        main.tabView.selectTabViewItem(at: 3)
        engine.config.interval = .daily
        step("settings changed")
        _ = Usbmuxd.listDevices()
        step("usbmuxd")
        showAbout(); step("about")

        engine.config.devices.removeAll()
        engine.config.sources.removeAll()
        step("cleared")
        print("SELFTEST OK")
        exit(0)
    }
}
