import Foundation

/// Zmení odkaz (priamy .ipa, GitHub repozitár/release, JSON zdroj ako AltStore/SideStore) na zoznam IPA súborov.
final class Resolver {
    let token: String
    init(token: String) { self.token = token }

    func fetch(_ url: URL, accept: String? = nil) -> Data? {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("IPALoader", forHTTPHeaderField: "User-Agent")
        if let accept = accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
        if !token.isEmpty, url.host == "api.github.com" {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let sem = DispatchSemaphore(value: 0)
        var result: Data?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) { result = data }
            sem.signal()
        }.resume()
        sem.wait()
        return result
    }

    func resolve(_ link: String) -> (items: [IPAItem], error: String?) {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host else { return ([], "Neplatný odkaz: \(trimmed)") }
        let path = url.path.lowercased()

        if path.hasSuffix(".ipa") {
            return ([IPAItem(name: url.deletingPathExtension().lastPathComponent, url: url, version: "")], nil)
        }
        if host == "github.com" || host == "www.github.com" {
            let parts = url.path.split(separator: "/").map(String.init)
            guard parts.count >= 2 else { return ([], "Neúplný GitHub odkaz: \(trimmed)") }
            return githubReleases(owner: parts[0], repo: parts[1].replacingOccurrences(of: ".git", with: ""))
        }
        // JSON zdroj (AltStore / SideStore / vlastný)
        guard let data = fetch(url) else { return ([], "Nepodarilo sa stiahnuť: \(trimmed)") }
        let items = parseJSON(data, base: url)
        if items.isEmpty { return ([], "V zdroji nie sú žiadne .ipa: \(trimmed)") }
        return (items, nil)
    }

    private func githubReleases(owner: String, repo: String) -> (items: [IPAItem], error: String?) {
        guard let api = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=100"),
              let data = fetch(api, accept: "application/vnd.github+json"),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return ([], "GitHub \(owner)/\(repo): nepodarilo sa načítať releases (limit API? doplň token v nastaveniach)")
        }
        // vždy tá najnovšia: release, ktorého .ipa bola nahraná naposledy (poradie v zozname ani dátum releasu to neurčujú –
        // napr. priebežne prepisovaný release „ios“ je v zozname až na konci). Rozpracované (draft) sa neberú.
        var best: [IPAItem] = []
        var newest = ""
        for rel in arr where (rel["draft"] as? Bool) != true {
            var found: [IPAItem] = []
            var date = ""
            for a in (rel["assets"] as? [[String: Any]]) ?? [] {
                guard let name = a["name"] as? String, name.lowercased().hasSuffix(".ipa"),
                      let s = a["browser_download_url"] as? String, let u = URL(string: s) else { continue }
                found.append(IPAItem(name: (name as NSString).deletingPathExtension, url: u,
                                     version: (rel["tag_name"] as? String) ?? ""))
                date = max(date, (a["updated_at"] as? String) ?? "")          // ISO 8601 – porovnáva sa ako text
            }
            if !found.isEmpty && (best.isEmpty || date > newest) { best = found; newest = date }
        }
        if !best.isEmpty { return (best, nil) }
        return ([], "GitHub \(owner)/\(repo): v releases nie je žiadne .ipa")
    }

    private func parseJSON(_ data: Data, base: URL) -> [IPAItem] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var out: [IPAItem] = []
        func add(_ d: [String: Any], fallbackName: String?) {
            let name = (d["name"] as? String) ?? fallbackName ?? "app"
            var dl = d["downloadURL"] as? String ?? d["download_url"] as? String ?? d["url"] as? String
            var ver = d["version"] as? String ?? ""
            if dl == nil, let versions = d["versions"] as? [[String: Any]], let first = versions.first {
                dl = first["downloadURL"] as? String
                ver = first["version"] as? String ?? ver
            }
            if let dl = dl, let u = URL(string: dl, relativeTo: base)?.absoluteURL {
                out.append(IPAItem(name: name, url: u, version: ver))
            }
        }
        if let dict = obj as? [String: Any] {
            if let apps = dict["apps"] as? [[String: Any]] { apps.forEach { add($0, fallbackName: nil) } }
            else { add(dict, fallbackName: nil) }
        } else if let arr = obj as? [Any] {
            for e in arr {
                if let s = e as? String, let u = URL(string: s, relativeTo: base)?.absoluteURL {
                    out.append(IPAItem(name: u.deletingPathExtension().lastPathComponent, url: u, version: ""))
                } else if let d = e as? [String: Any] { add(d, fallbackName: nil) }
            }
        }
        return out
    }

    /// Stiahne IPA do cache a vráti lokálnu cestu.
    func download(_ item: IPAItem) -> URL? {
        var req = URLRequest(url: item.url, timeoutInterval: 120)
        req.setValue("IPALoader", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var tmp: URL?
        URLSession.shared.downloadTask(with: req) { url, resp, _ in
            if let url = url, let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ipa")
                try? FileManager.default.moveItem(at: url, to: keep)
                tmp = keep
            }
            sem.signal()
        }.resume()
        sem.wait()
        guard let t = tmp else { return nil }
        let safe = item.name.replacingOccurrences(of: "/", with: "_")
        let dest = Store.cacheDir.appendingPathComponent(safe + ".ipa")
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: t, to: dest) } catch { return nil }
        return dest
    }
}
