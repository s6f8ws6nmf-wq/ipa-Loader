import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    let engine = Engine.shared
    var statusItem: NSStatusItem!
    var window: NSWindow?
    var statusLine: NSMenuItem!
    var runItem: NSMenuItem!
    var activity: NSObjectProtocol?
    var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--selftest") { runSelfTest(); return }
        // Beží na pozadí: bez ikony v Docku, len v hornej lište
        NSApp.setActivationPolicy(.accessory)
        // Zabráni App Nap, aby plánovač bežal aj na pozadí
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.background, .suddenTerminationDisabled, .automaticTerminationDisabled],
            reason: "IPA Loader plánovač")

        // Spúšťanie pri štarte Macu je predvolene zapnuté
        if !engine.config.loginItemConfigured {
            engine.config.launchAtLogin = true
            engine.config.loginItemConfigured = true
        }
        LoginItem.set(enabled: engine.config.launchAtLogin)

        setupStatusItem()
        installKeyShortcuts()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // po prebudení Macu chvíľu počkaj na sieť
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.engine.checkDue() }
        }

        engine.start()

        // Automatické aktualizácie: pri štarte (po chvíli) a potom každých 6 hodín
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.autoCheckUpdate() }
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.autoCheckUpdate() }

        // Okno ukáž len pri ručnom spustení alebo pri prvom nastavení
        let background = CommandLine.arguments.contains("--background")
        if !background || (engine.config.sources.isEmpty && engine.config.devices.isEmpty) {
            showWindow()
        }

        engine.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshMenu() }
        }.store(in: &cancellables)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(); return true
    }

    // Aplikácia nemá menu „Upraviť“ (beží v lište), preto Cmd+V/C/X/A/Z/W riešime ručne
    func installKeyShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, let c = e.charactersIgnoringModifiers else { return e }
            var sel: Selector?
            switch c {
            case "v": sel = #selector(NSText.paste(_:))
            case "c": sel = #selector(NSText.copy(_:))
            case "x": sel = #selector(NSText.cut(_:))
            case "a": sel = #selector(NSText.selectAll(_:))
            case "z": sel = Selector(("undo:"))
            case "w": self?.window?.performClose(nil); return nil
            case "q": NSApp.terminate(nil); return nil
            default: break
            }
            if let sel = sel, NSApp.sendAction(sel, to: nil, from: self) { return nil }
            return e
        }
    }

    /// Headless test pre CI: vykreslí všetky záložky a zmení konfiguráciu.
    func runSelfTest() {
        NSApp.setActivationPolicy(.accessory)
        func spin(_ t: TimeInterval = 0.6) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        func show<V: View>(_ name: String, _ v: V) {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
                             styleMask: [.titled], backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: v.environmentObject(engine))
            w.makeKeyAndOrderFront(nil)
            spin()
            w.contentView?.layoutSubtreeIfNeeded()
            print("SELFTEST rendered \(name)")
            window = w
        }
        show("Overview", OverviewView())
        show("Sources", SourcesView())
        show("Devices", DevicesView())
        show("Settings", SettingsView())
        engine.config.devices.append(Device(name: "Test iPhone", kind: .iPhone, udid: "00008030-001234567890802E"))
        show("Sources+device", SourcesView())
        engine.config.sources.append(SourceLink(url: "https://github.com/example/app"))
        show("Sources+source", SourcesView())
        let sid = engine.config.sources[0].id
        engine.config.sources[0].deviceIDs = [engine.config.devices[0].id]
        show("Sources+assigned", SourcesView())
        _ = sid
        engine.config.interval = .daily
        engine.config.githubToken = "x"
        show("Settings+changed", SettingsView())
        show("ContentView", ContentView())
        print("SELFTEST OK")
        exit(0)
    }

    // MARK: horná lišta

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "IPA Loader") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "IPA"
            }
        }
        let menu = NSMenu()
        statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        runItem = NSMenuItem(title: "Obnoviť teraz", action: #selector(runNow), keyEquivalent: "r")
        runItem.target = self
        menu.addItem(runItem)
        let open = NSMenuItem(title: "Otvoriť IPA Loader…", action: #selector(openWindow), keyEquivalent: "o")
        open.target = self
        menu.addItem(open)
        let upd = NSMenuItem(title: "Skontrolovať aktualizácie", action: #selector(checkUpdate), keyEquivalent: "")
        upd.target = self
        menu.addItem(upd)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Ukončiť", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        refreshMenu()
    }

    func refreshMenu() {
        let df = DateFormatter(); df.dateStyle = .short; df.timeStyle = .short
        if engine.running {
            statusLine.title = engine.progress.isEmpty ? "Beží obnova…" : engine.progress
        } else if let last = engine.config.lastSuccess {
            statusLine.title = "Posledná obnova: " + df.string(from: last)
        } else {
            statusLine.title = "Zatiaľ bez obnovy"
        }
        runItem.isEnabled = !engine.running
    }

    func autoCheckUpdate() {
        guard engine.config.autoUpdate else { return }
        Updater.shared.check(install: true, canInstallNow: { [weak self] in !(self?.engine.running ?? false) })
    }
    @objc func checkUpdate() { Updater.shared.check(install: false); showWindow() }
    @objc func runNow() { engine.run(force: true) }
    @objc func openWindow() { showWindow() }
    @objc func quitApp() { NSApp.terminate(nil) }

    func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "IPA Loader"
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 760, height: 520)
            w.contentView = NSHostingView(rootView: ContentView().environmentObject(engine))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct IPALoaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
