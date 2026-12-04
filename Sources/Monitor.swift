import Foundation
import Darwin
import IOKit
import SwiftUI
import AppKit

// MARK: - Modelos

struct Sample: Codable, Identifiable {
    let t: Date
    var cpu: Double
    var ram: Double
    var swap: Double
    var down: Double
    var up: Double
    var dr: Double
    var dw: Double
    var ping: Double
    var id: Date { t }
}

struct ChartPoint: Identifiable {
    let t: Date
    let v: Double
    var id: Date { t }
}

enum HistRange: String, CaseIterable, Identifiable {
    case live = "5 min"
    case h1 = "1 h"
    case h24 = "24 h"
    case d7 = "7 days"
    var id: String { rawValue }
    var seconds: TimeInterval {
        switch self {
        case .live: return 300
        case .h1: return 3_600
        case .h24: return 86_400
        case .d7: return 604_800
        }
    }
}

// MARK: - Coletores de baixo nivel

final class CPUSampler {
    private var prev: [[UInt32]] = []

    func read() -> (total: Double, cores: [Double]) {
        var n: natural_t = 0
        var info: processor_info_array_t? = nil
        var cnt: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &info, &cnt) == KERN_SUCCESS,
              let info = info else { return (0, []) }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(cnt) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        var cur: [[UInt32]] = []
        for i in 0..<Int(n) {
            let base = Int(CPU_STATE_MAX) * i
            cur.append([
                UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]),
            ])
        }
        var cores: [Double] = []
        var busyAll = 0.0, totalAll = 0.0
        if prev.count == cur.count {
            for i in 0..<cur.count {
                let u = Double(cur[i][0] &- prev[i][0])
                let s = Double(cur[i][1] &- prev[i][1])
                let idle = Double(cur[i][2] &- prev[i][2])
                let ni = Double(cur[i][3] &- prev[i][3])
                let busy = u + s + ni
                let tot = busy + idle
                cores.append(tot > 0 ? busy / tot * 100 : 0)
                busyAll += busy
                totalAll += tot
            }
        } else {
            cores = Array(repeating: 0, count: cur.count)
        }
        prev = cur
        return (totalAll > 0 ? busyAll / totalAll * 100 : 0, cores)
    }
}

final class NetSampler {
    private var prev: [String: (UInt32, UInt32)] = [:]

    func read(dt: Double) -> (down: Double, up: Double) {
        var ptr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ptr) == 0, let first = ptr else { return (0, 0) }
        defer { freeifaddrs(ptr) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        var seen: [String: (UInt32, UInt32)] = [:]
        while let c = cur {
            let ifa = c.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                if name.hasPrefix("en") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    let i = d.ifi_ibytes, o = d.ifi_obytes
                    if let p = prev[name] {
                        rx += UInt64(i &- p.0)
                        tx += UInt64(o &- p.1)
                    }
                    seen[name] = (i, o)
                }
            }
            cur = ifa.ifa_next
        }
        let first0 = prev.isEmpty
        prev = seen
        if first0 || dt <= 0 { return (0, 0) }
        return (Double(rx) / dt, Double(tx) / dt)
    }
}

final class DiskSampler {
    private var prev: (UInt64, UInt64)? = nil

    private func counters() -> (UInt64, UInt64) {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iter) }
        var r: UInt64 = 0, w: UInt64 = 0
        var entry = IOIteratorNext(iter)
        while entry != 0 {
            if let raw = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let props = raw as? [String: Any] {
                r += (props["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                w += (props["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iter)
        }
        return (r, w)
    }

    func read(dt: Double) -> (read: Double, write: Double) {
        let cur = counters()
        defer { prev = cur }
        guard let p = prev, dt > 0 else { return (0, 0) }
        let dr = cur.0 >= p.0 ? cur.0 - p.0 : 0
        let dw = cur.1 >= p.1 ? cur.1 - p.1 : 0
        return (Double(dr) / dt, Double(dw) / dt)
    }
}

// MARK: - Monitor (amostragem + historico)

@MainActor
final class Monitor: ObservableObject {
    @Published var live: [Sample] = []
    @Published var latest = Sample(t: Date(), cpu: 0, ram: 0, swap: 0, down: 0, up: 0, dr: 0, dw: 0, ping: 0)
    @Published var cores: [Double] = []
    @Published var history: [Sample] = []
    @Published var stats = Stats.read()
    @Published var info: MacInfo? = nil

    private let cpu = CPUSampler()
    private let net = NetSampler()
    private let disk = DiskSampler()
    private var lastTick = Date()
    private var minuteBuf: [Sample] = []
    private var lastPing = 0.0
    private var tickCount = 0
    private var lastSave = Date()
    private var timer: Timer?

    static var historyURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacTune")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    init() {
        loadHistory()
        Task {
            let i = await Task.detached { SystemInfo.macInfo() }.value
            info = i
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            if #available(macOS 14.0, *) {
                MainActor.assumeIsolated { self?.saveSync() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    private func tick() {
        let now = Date()
        let dt = max(now.timeIntervalSince(lastTick), 0.5)
        lastTick = now
        let c = cpu.read()
        let n = net.read(dt: dt)
        let d = disk.read(dt: dt)
        let st = Stats.read()
        let s = Sample(t: now, cpu: c.total, ram: st.ramPercent, swap: st.swapUsedGB,
                       down: n.down, up: n.up, dr: d.read, dw: d.write, ping: lastPing)
        stats = st
        latest = s
        cores = c.cores
        AlertCenter.shared.evaluate(stats: st, cpu: c.total)
        live.append(s)
        if live.count > 150 { live.removeFirst(live.count - 150) }
        minuteBuf.append(s)
        tickCount += 1
        if tickCount % 5 == 0 { pingNow() }
        if minuteBuf.count >= 30 { commitMinute() }
    }

    private func pingNow() {
        Task {
            let v = await Task.detached { SystemInfo.ping() }.value
            lastPing = v
        }
    }

    private func commitMinute() {
        let b = minuteBuf
        minuteBuf = []
        guard !b.isEmpty else { return }
        func avg(_ kp: KeyPath<Sample, Double>) -> Double {
            b.map { $0[keyPath: kp] }.reduce(0, +) / Double(b.count)
        }
        let pings = b.map { $0.ping }.filter { $0 >= 0 }
        let m = Sample(t: b.last!.t, cpu: avg(\.cpu), ram: avg(\.ram), swap: avg(\.swap),
                       down: avg(\.down), up: avg(\.up), dr: avg(\.dr), dw: avg(\.dw),
                       ping: pings.isEmpty ? -1 : pings.reduce(0, +) / Double(pings.count))
        history.append(m)
        let cutoff = Date().addingTimeInterval(-HistRange.d7.seconds)
        if let first = history.first, first.t < cutoff {
            history.removeAll { $0.t < cutoff }
        }
        if Date().timeIntervalSince(lastSave) > 300 { save() }
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: Monitor.historyURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        if let h = try? dec.decode([Sample].self, from: data) {
            let cutoff = Date().addingTimeInterval(-HistRange.d7.seconds)
            history = h.filter { $0.t >= cutoff }
        }
    }

    private func encodeHistory(_ h: [Sample]) -> Data? {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        return try? enc.encode(h)
    }

    private func save() {
        lastSave = Date()
        let snapshot = history
        let url = Monitor.historyURL
        Task.detached {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .secondsSince1970
            if let data = try? enc.encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }

    func saveSync() {
        if let data = encodeHistory(history) { try? data.write(to: Monitor.historyURL, options: .atomic) }
    }

    func resetHistory() {
        history = []
        try? FileManager.default.removeItem(at: Monitor.historyURL)
    }

    // MARK: series para os graficos

    func samples(_ range: HistRange) -> [Sample] {
        if range == .live { return live }
        let cutoff = Date().addingTimeInterval(-range.seconds)
        return history.filter { $0.t >= cutoff }
    }

    func points(_ kp: KeyPath<Sample, Double>, _ range: HistRange, maxPts: Int = 160) -> [ChartPoint] {
        let s = samples(range)
        guard !s.isEmpty else { return [] }
        let limit = range == .live ? min(maxPts, 60) : maxPts
        let step = max(1, Int(ceil(Double(s.count) / Double(limit))))
        var out: [ChartPoint] = []
        var i = 0
        while i < s.count {
            let chunk = s[i..<min(i + step, s.count)]
            let vals = chunk.map { $0[keyPath: kp] }.filter { $0 >= 0 }
            if !vals.isEmpty, let last = chunk.last {
                out.append(ChartPoint(t: last.t, v: vals.reduce(0, +) / Double(vals.count)))
            }
            i += step
        }
        return out
    }
}
