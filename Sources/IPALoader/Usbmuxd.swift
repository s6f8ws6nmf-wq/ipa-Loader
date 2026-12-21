import Foundation
import Darwin

/// Vstavané hľadanie iPhonov/iPadov cez systémový usbmuxd (bez Homebrew a bez ďalších nástrojov).
/// Zobrazí zariadenia pripojené káblom aj cez Wi‑Fi (ak majú zapnuté Wi‑Fi synchronizáciu a sú spárované s Macom).
enum Usbmuxd {
    struct Found { var udid: String; var wifi: Bool }

    static func listDevices() -> (devices: [Found], error: String?) {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { return ([], "socket() zlyhal") }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = "/var/run/usbmuxd"
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < maxLen else { return ([], "cesta k usbmuxd je príliš dlhá") }
        withUnsafeMutablePointer(to: &addr.sun_path) { p in
            p.withMemoryRebound(to: CChar.self, capacity: maxLen) { cp in
                _ = path.withCString { strncpy(cp, $0, maxLen - 1) }
            }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) }
        }
        if rc != 0 { return ([], "Nepodarilo sa pripojiť k usbmuxd (služba macOS pre iPhone).") }

        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let payload: [String: Any] = [
            "MessageType": "ListDevices",
            "ClientVersionString": "IPALoader",
            "ProgName": "IPALoader"
        ]
        guard let body = try? PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0) else {
            return ([], "serializácia zlyhala")
        }
        var header = Data()
        func le32(_ v: UInt32) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 4)) }
        le32(UInt32(16 + body.count)); le32(1); le32(8); le32(1)
        let packet = header + body
        let sent = packet.withUnsafeBytes { send(fd, $0.baseAddress, packet.count, 0) }
        if sent != packet.count { return ([], "odoslanie na usbmuxd zlyhalo") }

        func readExactly(_ n: Int) -> Data? {
            var buf = [UInt8](repeating: 0, count: n)
            var got = 0
            while got < n {
                let r = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, n - got, 0) }
                if r <= 0 { return nil }
                got += r
            }
            return Data(buf)
        }
        guard let h = readExactly(16) else { return ([], "usbmuxd neodpovedal") }
        let total = Int(h.withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian)
        guard total >= 16, total < 4_000_000, let resp = readExactly(total - 16) else { return ([], "neplatná odpoveď usbmuxd") }
        guard let plist = (try? PropertyListSerialization.propertyList(from: resp, options: [], format: nil)) as? [String: Any],
              let list = plist["DeviceList"] as? [[String: Any]] else { return ([], "neplatná odpoveď usbmuxd") }

        var out: [Found] = []
        for d in list {
            guard let props = d["Properties"] as? [String: Any], let udid = props["SerialNumber"] as? String else { continue }
            let type = (props["ConnectionType"] as? String) ?? ""
            out.append(Found(udid: udid, wifi: type == "Network"))
        }
        return (out, nil)
    }
}

extension Usbmuxd {
    private static func connectSocket() -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = "/var/run/usbmuxd"
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        withUnsafeMutablePointer(to: &addr.sun_path) { p in
            p.withMemoryRebound(to: CChar.self, capacity: maxLen) { cp in
                _ = path.withCString { strncpy(cp, $0, maxLen - 1) }
            }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) }
        }
        if rc != 0 { close(fd); return nil }
        return fd
    }

    /// Trvalo počúva usbmuxd a pri pripojení zariadenia (kábel alebo Wi‑Fi) zavolá `onAttach(udid)` na hlavnom vlákne.
    static func startListening(onAttach: @escaping (String) -> Void) {
        let t = Thread {
            while true {
                if let fd = connectSocket() {
                    listen(fd: fd, onAttach: onAttach)
                    close(fd)
                }
                Thread.sleep(forTimeInterval: 10)
            }
        }
        t.name = "usbmuxd-listen"
        t.start()
    }

    private static func listen(fd: Int32, onAttach: @escaping (String) -> Void) {
        let payload: [String: Any] = ["MessageType": "Listen", "ClientVersionString": "IPALoader", "ProgName": "IPALoader"]
        guard let body = try? PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0) else { return }
        var header = Data()
        func le32(_ v: UInt32) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 4)) }
        le32(UInt32(16 + body.count)); le32(1); le32(8); le32(2)
        let packet = header + body
        let sent = packet.withUnsafeBytes { send(fd, $0.baseAddress, packet.count, 0) }
        if sent != packet.count { return }

        func readExactly(_ n: Int) -> Data? {
            var buf = [UInt8](repeating: 0, count: n)
            var got = 0
            while got < n {
                let r = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, n - got, 0) }
                if r <= 0 { return nil }
                got += r
            }
            return Data(buf)
        }
        while true {
            guard let h = readExactly(16) else { return }
            let total = Int(h.withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian)
            guard total >= 16, total < 4_000_000, let resp = readExactly(total - 16) else { return }
            guard let plist = (try? PropertyListSerialization.propertyList(from: resp, options: [], format: nil)) as? [String: Any],
                  (plist["MessageType"] as? String) == "Attached",
                  let props = plist["Properties"] as? [String: Any],
                  let udid = props["SerialNumber"] as? String else { continue }
            DispatchQueue.main.async { onAttach(udid) }
        }
    }
}
