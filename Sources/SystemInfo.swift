import Foundation
import Darwin
import CoreWLAN

struct MacInfo {
    var model = L("n/a")
    var identifier = L("n/a")
    var chip = L("n/a")
    var cores = L("n/a")
    var memory = L("n/a")
    var gpu = L("n/a")
    var resolution = L("n/a")
    var smart = L("n/a")
    var os = L("n/a")
}

struct SpeedResult {
    var down: Double   // Mbps
    var up: Double     // Mbps
    var rtt: Double    // ms
    var engine: String = "Apple"
    var server: String = ""
    var isp: String = ""
}

struct WifiInfo {
    var ssid: String?
    var rssi: Int
    var rate: Double
}

struct DiskCategory: Identifiable {
    let id: String
    var gb: Double
}

enum SystemInfo {
    // MARK: Mac

    private static func field(_ text: String, _ key: String) -> String {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(key + ":") {
                return t.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            }
        }
        return L("n/a")
    }

    static func macInfo() -> MacInfo {
        var i = MacInfo()
        let hw = Engine.sh("system_profiler SPHardwareDataType").out
        i.model = field(hw, "Model Name")
        i.identifier = field(hw, "Model Identifier")
        let proc = field(hw, "Processor Name")
        let speed = field(hw, "Processor Speed")
        if proc == L("n/a") {
            i.chip = field(hw, "Chip")   // Apple Silicon reports "Chip: Apple M1" instead
        } else {
            i.chip = speed == L("n/a") ? proc : "\(proc) \(speed)"
        }
        i.cores = field(hw, "Total Number of Cores")
        i.memory = field(hw, "Memory")
        let gp = Engine.sh("system_profiler SPDisplaysDataType").out
        i.gpu = field(gp, "Chipset Model")
        i.resolution = field(gp, "Resolution")
        let sm = Engine.sh("diskutil info disk0").out
        i.smart = field(sm, "SMART Status")
        let v = ProcessInfo.processInfo.operatingSystemVersion
        i.os = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        return i
    }

    static func uptimeText() -> String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let d = s / 86_400, h = (s % 86_400) / 3_600, m = (s % 3_600) / 60
        if d > 0 { return "\(d) d \(h) h" }
        return "\(h) h \(m) min"
    }

    static var uptimeDays: Int { Int(ProcessInfo.processInfo.systemUptime) / 86_400 }

    // MARK: Network

    static func ping(host: String = "1.1.1.1") -> Double {
        let out = Engine.sh("/sbin/ping -c 1 -t 2 \(host)").out
        guard let r = out.range(of: "time=") else { return -1 }
        let num = out[r.upperBound...].prefix { "0123456789.".contains($0) }
        return Double(num) ?? -1
    }

    static func localIP() -> String {
        var ptr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ptr) == 0, let first = ptr else { return L("n/a") }
        defer { freeifaddrs(ptr) }
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let c = cur {
            let ifa = c.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
               String(cString: ifa.ifa_name).hasPrefix("en") {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("169.254") { return ip }
                }
            }
            cur = ifa.ifa_next
        }
        return L("n/a")
    }

    static func defaultInterface() -> String {
        let out = Engine.sh("route -n get default 2>/dev/null | awk '/interface:/ {print $2}'").out
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? L("n/a") : t
    }

    static func wifi() -> WifiInfo? {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn() else { return nil }
        // Not associated: RSSI is 0. Without Location permission, macOS hides the name (ssid is nil).
        guard iface.rssiValue() != 0 || iface.ssid() != nil else { return nil }
        return WifiInfo(ssid: iface.ssid(), rssi: iface.rssiValue(), rate: iface.transmitRate())
    }

    static func publicIP() async -> String {
        guard let url = URL(string: "https://api.ipify.org") else { return L("n/a") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let s = String(data: data, encoding: .utf8), !s.isEmpty {
            return s
        }
        return L("unavailable")
    }

    /// Uses the native macOS networkQuality (takes about 15 to 25 seconds).
    static func ooklaPath() -> String? {
        for p in ["/opt/homebrew/bin/speedtest", "/usr/local/bin/speedtest"] where FileManager.default.isExecutableFile(atPath: p) {
            // confirms it is the Ookla CLI (not the third-party speedtest-cli)
            let v = Engine.sh("'\(p)' --version 2>&1").out
            if v.contains("Ookla") { return p }
        }
        return nil
    }

    static func speedTest(ookla: Bool = false) -> SpeedResult? {
        if ookla {
            guard let path = ooklaPath() else { return nil }
            let out = Engine.sh("'\(path)' --accept-license --accept-gdpr -f json 2>/dev/null").out
            guard let data = out.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dl = (obj["download"] as? [String: Any])?["bandwidth"] as? NSNumber,
                  let ul = (obj["upload"] as? [String: Any])?["bandwidth"] as? NSNumber else { return nil }
            let rtt = ((obj["ping"] as? [String: Any])?["latency"] as? NSNumber)?.doubleValue ?? 0
            let srv = obj["server"] as? [String: Any]
            let server = [srv?["name"] as? String, srv?["location"] as? String].compactMap { $0 }.joined(separator: ", ")
            return SpeedResult(down: dl.doubleValue * 8 / 1_000_000, up: ul.doubleValue * 8 / 1_000_000, rtt: rtt,
                               engine: "Ookla", server: server, isp: (obj["isp"] as? String) ?? "")
        }
        let out = Engine.sh("/usr/bin/networkQuality -c").out
        guard let data = out.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dl = (obj["dl_throughput"] as? NSNumber)?.doubleValue ?? 0
        let ul = (obj["ul_throughput"] as? NSNumber)?.doubleValue ?? 0
        let rtt = (obj["base_rtt"] as? NSNumber)?.doubleValue ?? 0
        if dl == 0 && ul == 0 { return nil }
        return SpeedResult(down: dl / 1_000_000, up: ul / 1_000_000, rtt: rtt)
    }

    // MARK: Disk

    static func duGB(_ path: String) -> Double {
        let out = Engine.sh("du -sk '\(path)' 2>/dev/null | awk '{print $1}'").out
        let kb = Double(out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        return kb / 1_048_576
    }

    /// Analyzes disk usage by category. Can take 1 to 3 minutes.
    static func diskCategories(progress: @escaping (DiskCategory) -> Void) -> [DiskCategory] {
        let home = Engine.home
        var result: [DiskCategory] = []
        func add(_ name: String, _ gb: Double) {
            let c = DiskCategory(id: name, gb: gb)
            result.append(c)
            progress(c)
        }
        add(L("Applications"), duGB("/Applications"))
        let named: [(String, String)] = [
            (L("Documents"), "Documents"), ("Downloads", "Downloads"), ("Desktop", "Desktop"),
            (L("Movies"), "Movies"), (L("Music"), "Music"), (L("Pictures"), "Pictures"),
        ]
        for (label, dir) in named { add(label, duGB(home.appendingPathComponent(dir).path)) }
        add(L("Library"), duGB(home.appendingPathComponent("Library").path))

        let known = Set(named.map { $0.1 } + ["Library", "Applications"])
        var hidden = 0.0, others = 0.0
        let items = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        for name in items where !known.contains(name) && name != ".Trash" {
            let gb = duGB(home.appendingPathComponent(name).path)
            if name.hasPrefix(".") { hidden += gb } else { others += gb }
        }
        add(L("Dev tools and hidden files"), hidden)
        add(L("Projects and other"), others)
        return result
    }
}
