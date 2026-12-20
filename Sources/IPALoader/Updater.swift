import Foundation
import AppKit

/// Automatické aktualizácie: porovná číslo buildu s najnovším GitHub release, stiahne a vymení aplikáciu.
final class Updater {
    static let shared = Updater()
    static let base = "https://github.com/s6f8ws6nmf-wq/ipa-loader/releases/download/latest/"

    var status = "" { didSet { changed() } }
    var availableBuild: Int? { didSet { changed() } }
    var busy = false { didSet { changed() } }
    private func changed() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .engineChanged, object: nil) }
    }

    var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
    var versionText: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "Verzia \(v) (build \(currentBuild))"
    }

    private func setStatus(_ s: String) { DispatchQueue.main.async { self.status = s } }

    /// `install`: ak je k dispozícii novšia verzia, rovno ju nainštaluje.
    func check(install: Bool, canInstallNow: @escaping () -> Bool = { true }) {
        if busy { return }
        busy = true
        setStatus("Kontrolujem aktualizácie…")
        guard let url = URL(string: Updater.base + "latest.json") else { busy = false; return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            guard let data = data, let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let build = obj["build"] as? Int else {
                self.setStatus("Aktualizácie sa nepodarilo skontrolovať.")
                DispatchQueue.main.async { self.busy = false }
                return
            }
            DispatchQueue.main.async {
                self.busy = false
                if build > self.currentBuild {
                    self.availableBuild = build
                    self.status = "Dostupná nová verzia (build \(build))."
                    if install && canInstallNow() { self.install() }
                } else {
                    self.availableBuild = nil
                    self.status = "Používaš najnovšiu verziu."
                }
            }
        }.resume()
    }

    func install() {
        if busy { return }
        let dest = Bundle.main.bundleURL
        let parent = dest.deletingLastPathComponent().path
        guard dest.pathExtension == "app", FileManager.default.isWritableFile(atPath: parent) else {
            status = "Aplikáciu nemožno vymeniť na tomto mieste. Presuň IPALoader.app do priečinka Aplikácie."
            return
        }
        busy = true
        status = "Sťahujem aktualizáciu…"
        guard let url = URL(string: Updater.base + "IPALoader.zip") else { busy = false; return }
        URLSession.shared.downloadTask(with: URLRequest(url: url, timeoutInterval: 300)) { [weak self] tmp, resp, _ in
            guard let self = self else { return }
            func fail(_ m: String) { DispatchQueue.main.async { self.busy = false; self.status = m } }
            guard let tmp = tmp, let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return fail("Stiahnutie aktualizácie zlyhalo.") }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("ipaloader-update-\(UUID().uuidString)")
            let zip = work.appendingPathComponent("u.zip")
            let out = work.appendingPathComponent("out")
            do {
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: tmp, to: zip)
            } catch { return fail("Príprava aktualizácie zlyhala.") }
            let r = Shell.run("/usr/bin/ditto -x -k \(Shell.quote(zip.path)) \(Shell.quote(out.path))")
            let newApp = out.appendingPathComponent("IPALoader.app")
            guard r.status == 0, FileManager.default.isExecutableFile(atPath: newApp.appendingPathComponent("Contents/MacOS/IPALoader").path) else {
                return fail("Aktualizácia je poškodená.")
            }
            let script = """
            #!/bin/bash
            PID="$1"; NEW="$2"; DEST="$3"
            while kill -0 "$PID" 2>/dev/null; do sleep 0.5; done
            rm -rf "$DEST.old"
            if mv "$DEST" "$DEST.old"; then
              if mv "$NEW" "$DEST"; then rm -rf "$DEST.old"; else mv "$DEST.old" "$DEST"; fi
            fi
            xattr -dr com.apple.quarantine "$DEST" 2>/dev/null
            open "$DEST" --args --background
            """
            let sh = work.appendingPathComponent("update.sh")
            do { try script.write(to: sh, atomically: true, encoding: .utf8) } catch { return fail("Príprava aktualizácie zlyhala.") }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [sh.path, String(ProcessInfo.processInfo.processIdentifier), newApp.path, dest.path]
            do { try p.run() } catch { return fail("Spustenie aktualizácie zlyhalo.") }
            DispatchQueue.main.async {
                self.status = "Inštalujem aktualizáciu, appka sa reštartuje…"
                NSApp.terminate(nil)
            }
        }.resume()
    }
}
