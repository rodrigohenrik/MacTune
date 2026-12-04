import SwiftUI
import AppKit

@MainActor
final class OptimizeModel: ObservableObject {
    enum Phase { case idle, running, done }
    enum StepState { case pending, running, done, note }

    struct Step: Identifiable {
        let id: String
        let title: String
        let symbol: String
        var state: StepState = .pending
        var result = ""
    }

    @Published var phase: Phase = .idle
    @Published var steps: [Step] = []
    @Published var progress = 0.0
    @Published var freed: Int64 = 0
    @Published var before: Snapshot? = nil
    @Published var after: Snapshot? = nil
    @Published var reportURL: URL? = nil
    @Published var ranPurge = false
    @Published var afterDate = Date()
    @Published var remeasuring = false

    /// Mede de novo (mostra se o ganho de memoria se manteve).
    func remeasure() {
        guard !remeasuring else { return }
        remeasuring = true
        Task {
            let a = await Task.detached { Optimizer.snapshot() }.value
            after = a
            afterDate = a.date
            remeasuring = false
        }
    }

    private func set(_ id: String, _ state: OptimizeModel.StepState, _ result: String = "") {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            steps[i].state = state
            if !result.isEmpty { steps[i].result = result }
        }
    }

    private func advance(_ done: Int, _ total: Int) {
        withAnimation(.easeInOut(duration: 0.35)) { progress = Double(done) / Double(max(total, 1)) }
    }

    private func pause(_ ms: UInt64 = 350) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    func start() {
        guard phase == .idle else { return }
        phase = .running
        let enabled = Prefs.enabledSet()
        let days = Prefs.days
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.localizedName })

        var list: [Step] = [Step(id: "before", title: L("Measuring current state"), symbol: "gauge")]
        let tasks = CleanTask.all.filter { enabled.contains($0.id) && $0.id != "memory" && $0.id != "dns" }
        for t in tasks { list.append(Step(id: t.id, title: t.title, symbol: t.symbol)) }
        let needsAdmin = enabled.contains("memory") || enabled.contains("dns")
        if needsAdmin { list.append(Step(id: "admin", title: L("Memory and DNS (asks for admin password)"), symbol: "lock.shield")) }
        list.append(Step(id: "startup", title: L("Analyzing startup items"), symbol: "power"))
        list.append(Step(id: "after", title: L("Measuring the result"), symbol: "chart.bar"))
        steps = list
        let total = list.count

        Task {
            var done = 0
            var lines: [String] = []

            set("before", .running)
            let b = await Task.detached { Optimizer.snapshot() }.value
            before = b
            set("before", .done, L("%ld processes", b.procCount))
            done += 1; advance(done, total); await pause()

            for t in tasks {
                let id = t.id
                set(id, .running)
                var bytes: Int64 = 0
                var note = ""
                if id == "trash" {
                    let size = await Task.detached { Engine.dirSize(Engine.home.appendingPathComponent(".Trash")) }.value
                    if let err = Engine.emptyTrash() { note = err } else { bytes = size }
                } else {
                    (bytes, note) = await Task.detached {
                        Engine.perform(id, days: days, running: running, apply: true)
                    }.value
                }
                withAnimation(.easeOut(duration: 0.4)) { freed += bytes }
                let txt = bytes > 0 ? Fmt.bytes(bytes) : (note.isEmpty ? L("nothing to clean") : note)
                set(id, bytes > 0 ? .done : .note, txt)
                lines.append("\(t.title): \(txt)")
                done += 1; advance(done, total); await pause()
            }

            if needsAdmin {
                set("admin", .running)
                var cmds: [String] = []
                if enabled.contains("memory") { cmds.append("/usr/sbin/purge") }
                if enabled.contains("dns") {
                    cmds.append("/usr/bin/dscacheutil -flushcache")
                    cmds.append("/usr/bin/killall -HUP mDNSResponder")
                }
                let err = Engine.runAdmin(cmds.joined(separator: "; "))
                ranPurge = err == nil && enabled.contains("memory")
                set("admin", err == nil ? .done : .note, err ?? L("done"))
                lines.append(L("Memory/DNS: %@", err ?? L("done")))
                done += 1; advance(done, total); await pause()
            }

            set("startup", .running)
            let su = await Task.detached { Optimizer.startupFootprint() }.value
            set("startup", .note, L("%ld active agents, %ld MB", su.count, su.mb))
            lines.append(L("Startup: %ld active agents using %ld MB (nothing was changed)", su.count, su.mb))
            done += 1; advance(done, total); await pause()

            set("after", .running)
            try? await Task.sleep(nanoseconds: 2_500_000_000)   // deixa a memoria assentar
            let a = await Task.detached { Optimizer.snapshot() }.value
            after = a
            afterDate = a.date
            set("after", .done)
            done += 1; advance(done, total)

            let text = Optimizer.report(before: b, after: a, freedBytes: freed, steps: lines)
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            let url = Optimizer.reportsDir.appendingPathComponent("optimization-\(f.string(from: a.date)).txt")
            try? text.write(to: url, atomically: true, encoding: .utf8)
            reportURL = url
            await pause(300)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { phase = .done }
        }
    }
}

// MARK: - Tela

struct OptimizeView: View {
    @StateObject private var m = OptimizeModel()
    let goto: (Pane) -> Void
    let onClose: () -> Void

    private var running: Bool { m.phase == .running }

    private var orb: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !running)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 8)
                if running {
                    Circle().trim(from: 0, to: 0.3)
                        .stroke(AngularGradient(colors: [Theme.cyan.opacity(0), Theme.cyan, Theme.violet], center: .center),
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(t * 240))
                    Circle().trim(from: 0, to: 0.18)
                        .stroke(Theme.violet.opacity(0.6), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-t * 150))
                        .padding(14)
                } else {
                    Circle().stroke(Theme.green, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                }
                Image(systemName: running ? "sparkles" : "checkmark")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(running ? Theme.cyan : Theme.green)
                    .scaleEffect(running ? 1 + 0.10 * sin(t * 5) : 1)
            }
        }
        .frame(width: 110, height: 110)
    }

    private func stepRow(_ s: OptimizeModel.Step) -> some View {
        HStack(spacing: 10) {
            ZStack {
                switch s.state {
                case .pending: Circle().stroke(Theme.dim.opacity(0.5), lineWidth: 1.5).frame(width: 16, height: 16)
                case .running: ProgressView().controlSize(.small).scaleEffect(0.7)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                case .note: Image(systemName: "minus.circle.fill").foregroundStyle(Theme.dim)
                }
            }
            .frame(width: 20)
            Text(s.title).font(.callout)
                .foregroundStyle(s.state == .pending ? Theme.dim : Theme.text)
                .lineLimit(1)
            Spacer()
            Text(s.result).font(.caption.monospacedDigit()).foregroundStyle(s.state == .done ? Theme.green : Theme.dim)
                .lineLimit(1)
        }
        .padding(.vertical, 3)
    }

    private func verdict(_ b: Snapshot, _ a: Snapshot) -> String {
        func g(_ v: Double) -> String { String(format: "%.2f GB", abs(v)) }
        let used = a.usedGB - b.usedGB
        let usedTxt = abs(used) < 0.05 ? L("memory in use unchanged") : (used < 0 ? L("memory in use −%@", g(used)) : L("memory in use +%@", g(used)))
        let sw = a.swapGB - b.swapGB
        let swTxt = abs(sw) < 0.02 ? L("swap unchanged") : (sw < 0 ? L("swap −%@", g(sw)) : L("swap +%@", g(sw)))
        let dk = a.diskFreeGB - b.diskFreeGB
        let dkTxt = abs(dk) < 0.005 ? L("disk unchanged") : L("disk %@%.2f GB", dk > 0 ? "+" : "−", abs(dk))
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        return L("Result: %@, %@, %@. Measured at %@.", usedTxt, swTxt, dkTxt, f.string(from: m.afterDate))
    }

    private func metric(_ label: String, _ b: Double, _ a: Double, _ fmt: String, lowerBetter: Bool, unit: String = "") -> some View {
        let diff = a - b
        let tiny = abs(diff) < (fmt.contains(".0f") ? 0.5 : 0.005)
        let good = lowerBetter ? diff < 0 : diff > 0
        let color: Color = tiny ? Theme.dim : (good ? Theme.green : Theme.amber)
        let sign = diff > 0 ? "+" : ""
        return HStack {
            Text(label).font(.callout).foregroundStyle(Theme.text)
            Spacer()
            Text(String(format: fmt, b) + unit).font(.callout.monospacedDigit()).foregroundStyle(Theme.dim).frame(width: 84, alignment: .trailing)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(Theme.dim)
            Text(String(format: fmt, a) + unit).font(.callout.monospacedDigit().weight(.semibold)).frame(width: 84, alignment: .trailing)
            Text(tiny ? "igual" : sign + String(format: fmt, diff) + unit)
                .font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(color).frame(width: 78, alignment: .trailing)
        }
        .padding(.vertical, 5)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                orb
                VStack(alignment: .leading, spacing: 6) {
                    Text(running ? L("Optimizing your Mac") : L("Optimization complete"))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text(running ? L("Each step appears below as it runs.") : L("See what changed, measured before and after."))
                        .font(.subheadline).foregroundStyle(Theme.dim)
                    HStack(spacing: 6) {
                        Text(L("Freed")).font(.caption).foregroundStyle(Theme.dim)
                        Text(Fmt.bytes(m.freed))
                            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.green)
                            .contentTransition(.numericText())
                    }
                }
                Spacer()
            }

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.cyan, Theme.violet], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, g.size.width * m.progress))
                }
            }
            .frame(height: 8)

            if m.phase != .done {
                VStack(spacing: 0) {
                    ForEach(m.steps) { s in
                        stepRow(s)
                        if s.id != m.steps.last?.id { Divider().overlay(Theme.border) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .card()
            } else if let b = m.before, let a = m.after {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        CardTitle(title: L("BEFORE → AFTER"))
                        Text(verdict(b, a)).font(.callout.weight(.semibold))
                        Text(L("Green = improved · gray = same · amber = worse. For free memory and disk, more is better; for memory in use, swap and processes, less is better."))
                            .font(.caption).foregroundStyle(Theme.dim)
                        Divider().overlay(Theme.border)
                        metric(L("RAM in use"), b.usedGB, a.usedGB, "%.2f", lowerBetter: true, unit: " GB")
                        Divider().overlay(Theme.border)
                        metric(L("Swap in use"), b.swapGB, a.swapGB, "%.2f", lowerBetter: true, unit: " GB")
                        Divider().overlay(Theme.border)
                        metric(L("Free RAM"), b.freeGB, a.freeGB, "%.2f", lowerBetter: false, unit: " GB")
                        Divider().overlay(Theme.border)
                        metric(L("Available RAM"), b.availGB, a.availGB, "%.2f", lowerBetter: false, unit: " GB")
                        Divider().overlay(Theme.border)
                        metric(L("Free memory (kernel)"), b.freePct, a.freePct, "%.0f", lowerBetter: false, unit: "%")
                        Divider().overlay(Theme.border)
                        metric(L("Processes"), Double(b.procCount), Double(a.procCount), "%.0f", lowerBetter: true)
                        Divider().overlay(Theme.border)
                        metric(L("Free disk"), b.diskFreeGB, a.diskFreeGB, "%.2f", lowerBetter: false, unit: " GB")
                        Divider().overlay(Theme.border)
                        HStack {
                            Text(L("Memory pressure")).font(.callout)
                            Spacer()
                            Text("\(Optimizer.pressureName(b.pressureLevel)) → \(Optimizer.pressureName(a.pressureLevel))")
                                .font(.callout.weight(.semibold))
                        }
                        Text(m.ranPurge
                             ? L("The memory gain comes from the purge: it discards the file cache. It is temporary, because macOS goes back to using free RAM as cache within minutes. What stays is the disk space.")
                             : L("RAM and swap fluctuate with normal Mac use. The guaranteed gain is disk space; memory gains only show up when something heavy was quit."))
                            .font(.caption).foregroundStyle(Theme.dim)
                        if a.startupActive > 0 {
                            Divider().overlay(Theme.border)
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "power").foregroundStyle(Theme.amber)
                                Text(L("%ld background agents are active and use %ld MB now. Turning off the ones you do not use reduces this on every startup.", a.startupActive, a.startupMB))
                                    .font(.callout)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            HStack {
                if m.phase == .done {
                    Button(m.remeasuring ? L("Measuring...") : L("Measure again")) { m.remeasure() }
                        .buttonStyle(GhostButtonStyle()).disabled(m.remeasuring)
                    if let u = m.reportURL {
                        Button(L("Open report")) { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(GhostButtonStyle())
                    }
                    Button(L("Review startup")) { onClose(); goto(.startup) }.buttonStyle(GhostButtonStyle())
                }
                Spacer()
                Button(m.phase == .done ? L("Close") : L("Please wait...")) { onClose() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(m.phase != .done)
            }
        }
        .padding(22)
        .frame(width: 600, height: 640)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(m.phase != .done)
        .onAppear { m.start() }
    }
}
