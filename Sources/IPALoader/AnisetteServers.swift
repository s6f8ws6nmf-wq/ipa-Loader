import Foundation

/// Záložné anisette servery – keď nastavený server nefunguje, skúsia sa ďalšie (verejný zoznam SideStore).
enum AnisetteServers {
    static let builtin = [
        "https://ani.sidestore.io",
        "https://ani.sidestore.app",
        "https://ani.sidestore.zip",
        "https://ani.846969.xyz",
        "https://new.ani.sidestore.io",
        "https://mac-ani.jkcoxson.com"
    ]

    /// Kandidáti v poradí: aktuálny server, potom zoznam zo servers.sidestore.io (v3 servery), potom vstavané.
    static func candidates(current: String) -> [String] {
        var list: [String] = []
        func add(_ s: String) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if t.hasPrefix("https://"), !list.contains(t) { list.append(t) }
        }
        add(current)
        if let url = URL(string: "https://servers.sidestore.io/servers.json") {
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.setValue("IPALoader", forHTTPHeaderField: "User-Agent")
            let sem = DispatchSemaphore(value: 0)
            var data: Data?
            URLSession.shared.dataTask(with: req) { d, _, _ in data = d; sem.signal() }.resume()
            _ = sem.wait(timeout: .now() + 20)
            if let d = data,
               let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
               let servers = obj["servers"] as? [[String: Any]] {
                // kind 2 = servery s rozhraním v3, ktoré používa podpisovací nástroj
                for s in servers where (s["kind"] as? Int) == 2 { if let a = s["address"] as? String { add(a) } }
            }
        }
        builtin.forEach(add)
        return list
    }
}
