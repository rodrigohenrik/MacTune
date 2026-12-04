import Foundation
import AppKit

// MARK: - Measurement

struct AppUse: Codable, Identifiable {
    var id: String { name }
    let name: String
    let mb: Int
    let count: Int
}

struct Snapshot: Codable {
    var date = Date()
    var swapGB = 0.0
    var freeGB = 0.0
    var availGB = 0.0
    var usedGB = 0.0
    var freePct = 0.0
    var pressureLevel = 1
    var procCount = 0
    var diskFreeGB = 0.0
    var topApps: [AppUse] = []
    var startupActive = 0
    var startupMB = 0
}

enum Optimizer {
    /// Background items active now (non-Apple) and how much RAM they use.
    static func startupFootprint() -> (count: Int, mb: Int) {
        let items = Startup.loadAgents().filter { $0.enabled && $0.kind != .daemon && $0.kind != .login }
        let labels = Set(items.map { $0.label })
        var pids: [String] = []
        for line in Engine.sh("launchctl list").out.split(separator: "\n") {
            let f = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
            guard f.count >= 3, f[0] != "-", labels.contains(String(f[2])) else { continue }
            pids.append(String(f[0]))
        }
        guard !pids.isEmpty else { return (0, 0) }
        let out = Engine.sh("ps -o rss= -p \(pids.joined(separator: ","))").out
        let kb = out.split(separator: "\n").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.reduce(0, +)
        return (pids.count, kb / 1024)
    }

    static func snapshot() -> Snapshot {
        let st = Stats.read()
        let g = Engine.groupedProcesses()
        let su = startupFootprint()
        var s = Snapshot()
        s.swapGB = st.swapUsedGB
        s.freeGB = st.freeGB
        s.availGB = st.availGB
        s.usedGB = st.ramUsedGB
        s.freePct = st.freePct
        s.pressureLevel = st.pressureLevel
        s.procCount = g.total
        s.diskFreeGB = st.diskFreeGB
        s.topApps = g.groups.prefix(6).map { AppUse(name: $0.name, mb: $0.mb, count: $0.count) }
        s.startupActive = su.count
        s.startupMB = su.mb
        return s
    }

    static func pressureName(_ l: Int) -> String {
        switch l { case 4: return L("critical"); case 2: return L("high"); default: return "normal" }
    }

    static var reportsDir: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MacTune/reports")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func report(before b: Snapshot, after a: Snapshot, freedBytes: Int64, steps: [String]) -> String {
        func row(_ label: String, _ x: String, _ y: String) -> String {
            label.padding(toLength: 34, withPad: " ", startingAt: 0) + x.padding(toLength: 14, withPad: " ", startingAt: 0) + y
        }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var l: [String] = []
        l.append(L("MacTune %@ - optimization report", AppInfo.version))
        l.append(L("Date: %@", f.string(from: a.date)))
        l.append("")
        l.append(row(L("Metric"), L("Before"), L("After")))
        l.append(row(L("Swap in use"), String(format: "%.2f GB", b.swapGB), String(format: "%.2f GB", a.swapGB)))
        l.append(row(L("Free RAM"), String(format: "%.2f GB", b.freeGB), String(format: "%.2f GB", a.freeGB)))
        l.append(row(L("Available RAM (free+inactive)"), String(format: "%.2f GB", b.availGB), String(format: "%.2f GB", a.availGB)))
        l.append(row(L("RAM in use (active+wired+compressed)"), String(format: "%.2f GB", b.usedGB), String(format: "%.2f GB", a.usedGB)))
        l.append(row(L("Free memory (kernel)"), String(format: "%.0f%%", b.freePct), String(format: "%.0f%%", a.freePct)))
        l.append(row(L("Memory pressure"), pressureName(b.pressureLevel), pressureName(a.pressureLevel)))
        l.append(row(L("Processes"), "\(b.procCount)", "\(a.procCount)"))
        l.append(row(L("Free disk"), String(format: "%.2f GB", b.diskFreeGB), String(format: "%.2f GB", a.diskFreeGB)))
        l.append("")
        l.append(L("Space freed by cleaning: %@", Fmt.bytes(freedBytes)))
        l.append(L("Active background agents (non-Apple): %ld, using %ld MB now", a.startupActive, a.startupMB))
        l.append("")
        l.append(L("Steps:"))
        l.append(contentsOf: steps.map { "  " + $0 })
        l.append("")
        l.append(L("Top memory consumers (before):"))
        l.append(contentsOf: b.topApps.map { L("  %@: %ld MB (%ld processes)", $0.name, $0.mb, $0.count) })
        l.append(L("Top memory consumers (after):"))
        l.append(contentsOf: a.topApps.map { L("  %@: %ld MB (%ld processes)", $0.name, $0.mb, $0.count) })
        return l.joined(separator: "\n")
    }

    /// Headless mode: `MacTune --optimize-report <folder>`. Measures, cleans (only what is safe and needs no password) and measures again.
    static func runHeadless(outputDir: String) -> Never {
        let before = snapshot()
        let enabled = Prefs.enabledSet()
        let days = Prefs.days
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.localizedName })
        var total: Int64 = 0
        var steps: [String] = []
        let skip: Set<String> = ["memory", "dns", "trash", "animations"]
        for t in CleanTask.all where enabled.contains(t.id) && !t.needsAdmin && !skip.contains(t.id) {
            let (bytes, note) = Engine.perform(t.id, days: days, running: running, apply: true)
            total += bytes
            steps.append("\(t.title): \(Fmt.bytes(bytes))" + (note.isEmpty ? "" : " (\(note))"))
        }
        Thread.sleep(forTimeInterval: 3)
        let after = snapshot()
        let text = report(before: before, after: after, freedBytes: total, steps: steps)
        let url = URL(fileURLWithPath: (outputDir as NSString).expandingTildeInPath).appendingPathComponent("optimization-headless.txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        if let data = try? JSONEncoder().encode(["before": before, "after": after]) {
            try? data.write(to: url.deletingPathExtension().appendingPathExtension("json"))
        }
        print(text)
        exit(0)
    }
}
