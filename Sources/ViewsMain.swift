import SwiftUI
import Charts
import AppKit

// MARK: - Navigation

enum Pane: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case performance = "Performance"
    case network = "Network"
    case disk = "Disk"
    case clean = "Cleaning"
    case processes = "Processes"
    case startup = "Startup"
    case uninstall = "Uninstall"
    case big = "Large files"
    case settings = "Settings"

    var id: String { rawValue }
    var title: String { L(rawValue) }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .performance: return "waveform.path.ecg"
        case .network: return "wifi"
        case .disk: return "internaldrive"
        case .clean: return "sparkles"
        case .processes: return "cpu"
        case .startup: return "power"
        case .uninstall: return "trash"
        case .big: return "externaldrive.badge.minus"
        case .settings: return "gearshape"
        }
    }

    static let monitors: [Pane] = [.overview, .performance, .network, .disk]
    static let tools: [Pane] = [.clean, .processes, .startup, .uninstall, .big]
}

struct RootView: View {
    @State private var pane: Pane = .overview

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(pane: $pane)
            Divider().overlay(Theme.border)
            Group {
                switch pane {
                case .overview: OverviewView(goto: { pane = $0 })
                case .performance: PerformanceView()
                case .network: NetworkView()
                case .disk: DiskView()
                case .clean: CleanView()
                case .processes: ProcessView()
                case .startup: StartupView()
                case .uninstall: UninstallView()
                case .big: LargeFilesView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .environment(\.locale, AppLocale.current)
    }
}

struct Sidebar: View {
    @Binding var pane: Pane
    @EnvironmentObject var monitor: Monitor
    @EnvironmentObject var updater: UpdateChecker

    private func row(_ p: Pane) -> some View {
        Button { pane = p } label: {
            HStack(spacing: 10) {
                Image(systemName: p.symbol).frame(width: 20)
                Text(p.title)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(pane == p ? Theme.cyan.opacity(0.16) : Color.clear))
            .foregroundStyle(pane == p ? Theme.cyan : Theme.text)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                AppLogo(size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text("MacTune").font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text(L("Version %@", AppInfo.version)).font(.caption2).foregroundStyle(Theme.dim)
                }
            }
            .padding(.top, 30).padding(.bottom, 12).padding(.horizontal, 8)

            Text("MONITOR").font(.caption2.weight(.semibold)).foregroundStyle(Theme.dim).padding(.horizontal, 12).padding(.bottom, 2)
            ForEach(Pane.monitors) { row($0) }
            Text(L("TOOLS")).font(.caption2.weight(.semibold)).foregroundStyle(Theme.dim)
                .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 2)
            ForEach(Pane.tools) { row($0) }
            Divider().overlay(Theme.border).padding(.horizontal, 12).padding(.vertical, 6)
            row(.settings)
            Spacer()
            UpdateBanner(compact: true)
            VStack(alignment: .leading, spacing: 8) {
                ClockCard(compact: true)
                Divider().overlay(Theme.border)
                HStack {
                    Text(L("Memory")).font(.caption).foregroundStyle(Theme.dim)
                    Spacer()
                    Text(Fmt.pct(monitor.latest.ram)).font(.caption.monospacedDigit())
                }
                ProgressView(value: min(monitor.latest.ram, 100), total: 100)
                    .tint(monitor.stats.pressureLevel >= 4 ? Theme.red : (monitor.stats.pressureLevel == 2 ? Theme.amber : Theme.green))
                HStack {
                    Text("CPU").font(.caption).foregroundStyle(Theme.dim)
                    Spacer()
                    Text(Fmt.pct(monitor.latest.cpu)).font(.caption.monospacedDigit())
                }
                ProgressView(value: min(monitor.latest.cpu, 100), total: 100).tint(Theme.level(monitor.latest.cpu))
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        }
        .padding(12)
        .frame(width: 220)
        .background(Theme.sidebar)
    }
}

// MARK: - Overview

struct Insight: Identifiable {
    let id = UUID()
    let color: Color
    let text: String
}

struct OverviewView: View {
    @EnvironmentObject var monitor: Monitor
    @EnvironmentObject var model: AppModel
    let goto: (Pane) -> Void
    @State private var showOptimize = false

    private func pressureColor(_ s: SystemStats) -> Color {
        s.pressureLevel >= 4 ? Theme.red : (s.pressureLevel == 2 ? Theme.amber : Theme.green)
    }

    private var insights: [Insight] {
        let s = monitor.stats
        let l = monitor.latest
        var list: [Insight] = []
        if s.swapUsedGB > 1.0 {
            list.append(Insight(color: Theme.red, text: L("High swap (%.1f GB): RAM is under pressure. Close heavy apps or add more memory.", s.swapUsedGB)))
        } else if s.swapUsedGB > 0.3 {
            list.append(Insight(color: Theme.amber, text: L("Swap in use (%.1f GB). Check the Processes screen.", s.swapUsedGB)))
        }
        if s.pressureLevel >= 4 {
            list.append(Insight(color: Theme.red, text: L("Critical memory pressure. Close heavy apps in Processes.")))
        } else if s.pressureLevel == 2 {
            list.append(Insight(color: Theme.amber, text: L("High memory pressure. macOS is already compressing memory and using swap.")))
        }
        let avgCPU = monitor.live.suffix(60).map { $0.cpu }
        if !avgCPU.isEmpty, avgCPU.reduce(0, +) / Double(avgCPU.count) > 70 {
            list.append(Insight(color: Theme.amber, text: L("High CPU in the last 2 minutes. See what is using it in Processes.")))
        }
        if s.diskTotalGB > 0, s.diskFreeGB / s.diskTotalGB < 0.15 {
            list.append(Insight(color: Theme.red, text: L("Less than 15% free disk. Run the cleaning or look for large files.")))
        }
        if SystemInfo.uptimeDays >= 14 {
            list.append(Insight(color: Theme.amber, text: L("Mac has been on for %ld days. Restarting clears swap and accumulated processes.", SystemInfo.uptimeDays)))
        }
        if l.ping > 150 { list.append(Insight(color: Theme.amber, text: L("High latency (%.0f ms). Check the connection.", l.ping))) }
        if list.isEmpty { list.append(Insight(color: Theme.green, text: L("All good. No problems detected right now."))) }
        return list
    }

    var body: some View {
        let s = monitor.stats
        let l = monitor.latest
        let diskPct = s.diskTotalGB > 0 ? (1 - s.diskFreeGB / s.diskTotalGB) * 100 : 0
        VStack(spacing: 14) {
            HStack(alignment: .top) {
                PageHeader(title: L("Overview"),
                           subtitle: (monitor.info?.model ?? "Mac") + " · " + (monitor.info?.os ?? "") + " · " + L("up for %@", SystemInfo.uptimeText()))
                Button {
                    showOptimize = true
                } label: { Label(L("Optimize"), systemImage: "sparkles") }
                .buttonStyle(PrimaryButtonStyle())
            }

            HStack(alignment: .top, spacing: 14) {
                HStack(spacing: 0) {
                    RingGauge(value: l.cpu, title: "CPU", subtitle: L("%ld cores", monitor.cores.count), color: Theme.level(l.cpu), size: 84)
                    RingGauge(value: l.ram, title: L("Memory"),
                              subtitle: L("%.1f of %.0f GB", s.ramUsedGB, s.ramTotalGB), color: pressureColor(s), size: 84)
                    RingGauge(value: diskPct, title: L("Disk"),
                              subtitle: L("%.0f GB free", s.diskFreeGB), color: Theme.level(diskPct), size: 84)
                }
                .padding(.vertical, 2)
                .card()
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: L("System health"))
                    ForEach(insights.prefix(4)) { i in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(i.color).frame(width: 8, height: 8).padding(.top, 5)
                            Text(i.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .card()
            }
            .frame(height: 170)

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Live CPU"), value: Fmt.pct(l.cpu), color: Theme.level(l.cpu))
                    SeriesChart(points: monitor.points(\.cpu, .live), color: Theme.cyan, yMax: 100, yFormat: { "\(Int($0))%" })
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Memory · pressure %@", s.pressureText), value: Fmt.pct(l.ram), color: pressureColor(s))
                    SeriesChart(points: monitor.points(\.ram, .live), color: Theme.violet, yMax: 100, yFormat: { "\(Int($0))%" })
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Network"), value: "↓ " + Fmt.rate(l.down) + "  ↑ " + Fmt.rate(l.up),
                              legend: [(L("Down"), Theme.cyan), (L("Up"), Theme.green)])
                    MultiChart(series: [
                        SeriesData(id: "Download", color: Theme.cyan, points: monitor.points(\.down, .live)),
                        SeriesData(id: "Upload", color: Theme.green, points: monitor.points(\.up, .live)),
                    ], yFormat: { Fmt.rate($0) })
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Disk"), value: L("R %@  W %@", Fmt.rate(l.dr), Fmt.rate(l.dw)),
                              legend: [(L("Read"), Theme.amber), (L("Write"), Theme.red)])
                    MultiChart(series: [
                        SeriesData(id: L("Read"), color: Theme.amber, points: monitor.points(\.dr, .live)),
                        SeriesData(id: L("Write"), color: Theme.red, points: monitor.points(\.dw, .live)),
                    ], yFormat: { Fmt.rate($0) })
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
            }

            MacInfoCard()
        }
        .padding(20)
        .sheet(isPresented: $showOptimize) {
            OptimizeView(goto: goto, onClose: { showOptimize = false })
        }
    }
}

struct InfoCell: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(Theme.dim)
            Text(value).font(.callout.weight(.medium)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MacInfoCard: View {
    @EnvironmentObject var monitor: Monitor

    var body: some View {
        let i = monitor.info
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: L("Your Mac"))
            if i == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(L("Reading system information")).foregroundStyle(Theme.dim) }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 4), alignment: .leading, spacing: 14) {
                    InfoCell(label: L("Model"), value: "\(i?.model ?? "") (\(i?.identifier ?? ""))")
                    InfoCell(label: L("Processor"), value: i?.chip ?? L("n/a"))
                    InfoCell(label: L("Cores"), value: i?.cores ?? L("n/a"))
                    InfoCell(label: L("Memory"), value: i?.memory ?? L("n/a"))
                    InfoCell(label: L("Graphics"), value: i?.gpu ?? L("n/a"))
                    InfoCell(label: L("Resolution"), value: i?.resolution ?? L("n/a"))
                    InfoCell(label: L("System"), value: i?.os ?? L("n/a"))
                    InfoCell(label: L("SSD health (SMART)"), value: i?.smart ?? L("n/a"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Performance

struct PerformanceView: View {
    @EnvironmentObject var monitor: Monitor
    @State private var range: HistRange = .h1

    private func stat(_ pts: [ChartPoint], _ f: (Double) -> String) -> String {
        guard !pts.isEmpty else { return L("no data yet") }
        let avg = pts.map { $0.v }.reduce(0, +) / Double(pts.count)
        let mx = pts.map { $0.v }.max() ?? 0
        return L("average %@ · peak %@", f(avg), f(mx))
    }

    var body: some View {
        let cpu = monitor.points(\.cpu, range)
        let ram = monitor.points(\.ram, range)
        let swap = monitor.points(\.swap, range)
        let days = range == .d7
        VStack(spacing: 14) {
            HStack {
                PageHeader(title: L("Performance"), subtitle: L("History is kept while MacTune is open, including in the menu bar."))
                RangePicker(range: $range)
                Button(L("Clear history")) { monitor.resetHistory() }.buttonStyle(GhostButtonStyle())
            }
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: "CPU", value: stat(cpu, { String(format: "%.0f%%", $0) }))
                SeriesChart(points: cpu, color: Theme.cyan, yMax: 100, yFormat: { "\(Int($0))%" }, dayLabels: days)
            }
            .frame(maxHeight: .infinity, alignment: .top).card()
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Memory"), value: stat(ram, { String(format: "%.0f%%", $0) }))
                    SeriesChart(points: ram, color: Theme.violet, yMax: 100, yFormat: { "\(Int($0))%" }, dayLabels: days)
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Swap in use"), value: stat(swap, { String(format: "%.2f GB", $0) }))
                    SeriesChart(points: swap, color: Theme.amber, yFormat: { String(format: "%.1f GB", $0) }, dayLabels: days)
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
            }
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: L("Per-core load (now)"))
                ForEach(Array(monitor.cores.enumerated()), id: \.offset) { i, v in
                    HStack(spacing: 10) {
                        Text("N\(i + 1)").font(.caption).foregroundStyle(Theme.dim).frame(width: 26, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06))
                                RoundedRectangle(cornerRadius: 5).fill(Theme.level(v))
                                    .frame(width: max(4, g.size.width * min(v, 100) / 100))
                            }
                        }
                        .frame(height: 14)
                        Text("\(Int(v))%").font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .padding(20)
    }
}

// MARK: - Network

struct NetworkView: View {
    @EnvironmentObject var monitor: Monitor
    @AppStorage("speedEngine") private var engine: String = "apple"
    @State private var range: HistRange = .h1
    @State private var localIP = "..."
    @State private var iface = "..."
    @State private var wifi: WifiInfo? = nil
    @State private var publicIP = L("not checked")
    @State private var testing = false
    @State private var result: SpeedResult? = nil
    @State private var testFailed = false
    @State private var ooklaInstalled = false

    private let brewCmd = "brew tap teamookla/speedtest && brew install speedtest"

    private func pingText(_ v: Double) -> String { v < 0 ? L("no response") : String(format: "%.0f ms", v) }

    private func refreshInfo() {
        DispatchQueue.global().async {
            let ip = SystemInfo.localIP()
            let ifc = SystemInfo.defaultInterface()
            let w = SystemInfo.wifi()
            let ok = SystemInfo.ooklaPath() != nil
            DispatchQueue.main.async { localIP = ip; iface = ifc; wifi = w; ooklaInstalled = ok }
        }
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.dim)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading).card()
    }

    var body: some View {
        let l = monitor.latest
        let days = range == .d7
        VStack(spacing: 14) {
            HStack {
                PageHeader(title: L("Network"), subtitle: L("Real-time speed, latency to 1.1.1.1 and connection info."))
                RangePicker(range: $range)
            }
            HStack(spacing: 14) {
                tile("Download", Fmt.rate(l.down), Theme.cyan)
                tile("Upload", Fmt.rate(l.up), Theme.green)
                tile(L("Latency"), pingText(l.ping), l.ping < 0 ? Theme.red : (l.ping > 100 ? Theme.amber : Theme.text))
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Traffic"), legend: [("Download", Theme.cyan), ("Upload", Theme.green)])
                    MultiChart(series: [
                        SeriesData(id: "Download", color: Theme.cyan, points: monitor.points(\.down, range)),
                        SeriesData(id: "Upload", color: Theme.green, points: monitor.points(\.up, range)),
                    ], yFormat: { Fmt.rate($0) }, dayLabels: days)
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: L("Latency (ms)"))
                    SeriesChart(points: monitor.points(\.ping, range), color: Theme.amber,
                                yFormat: { String(format: "%.0f", $0) }, dayLabels: days)
                }
                .frame(maxHeight: .infinity, alignment: .top).card()
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: L("Connection"))
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 10) {
                        InfoCell(label: L("Default interface"), value: iface)
                        InfoCell(label: L("Local IP"), value: localIP)
                        InfoCell(label: L("Public IP"), value: publicIP)
                        InfoCell(label: "Wi-Fi", value: wifi.map { $0.ssid ?? L("Connected (name hidden by macOS)") } ?? L("not connected"))
                        InfoCell(label: L("Signal / rate"), value: wifi.map { "\($0.rssi) dBm · \(Int($0.rate)) Mbps" } ?? L("n/a"))
                    }
                    HStack {
                        Button(L("Refresh")) { refreshInfo() }.buttonStyle(GhostButtonStyle())
                        Button(L("Check public IP")) {
                            publicIP = "consultando..."
                            Task { publicIP = await SystemInfo.publicIP() }
                        }.buttonStyle(GhostButtonStyle())
                    }
                    Text(L("The public IP comes from api.ipify.org, only when you click."))
                        .font(.caption2).foregroundStyle(Theme.dim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CardTitle(title: L("Speed test"))
                        Spacer()
                        Text(engine == "ookla" ? "Ookla" : "Apple").font(.caption.weight(.semibold)).foregroundStyle(Theme.cyan)
                        Text("·").foregroundStyle(Theme.dim)
                        Text(L("Change in Settings")).font(.caption).foregroundStyle(Theme.dim)
                    }
                    if let r = result {
                        HStack(spacing: 16) {
                            InfoCell(label: "Download", value: String(format: "%.0f Mbps", r.down))
                            InfoCell(label: "Upload", value: String(format: "%.0f Mbps", r.up))
                            InfoCell(label: L("Latency"), value: r.rtt > 0 ? String(format: "%.0f ms", r.rtt) : L("n/a"))
                        }
                        Text(L("Engine: %@", r.engine) + (r.server.isEmpty ? "" : " · \(r.server)") + (r.isp.isEmpty ? "" : " · \(r.isp)"))
                            .font(.caption).foregroundStyle(Theme.dim).lineLimit(1)
                    } else if testFailed {
                        Text(L("Could not complete the test. Check the connection.")).font(.callout).foregroundStyle(Theme.amber)
                    } else if engine == "ookla" && !ooklaInstalled {
                        Text(L("Ookla CLI not found. Install it in Terminal with the command below, or use the Apple engine."))
                            .font(.callout).foregroundStyle(Theme.amber)
                        Text(brewCmd).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    } else {
                        Text(engine == "ookla"
                             ? L("Uses the official Ookla Speedtest CLI (Speedtest servers). Uses bandwidth for about 30 seconds.")
                             : L("Uses the native macOS tool (networkQuality). Takes about 20 seconds and uses bandwidth."))
                            .font(.callout).foregroundStyle(Theme.dim)
                    }
                    HStack {
                        Button(testing ? L("Testing...") : L("Start test")) {
                            testing = true; testFailed = false; result = nil
                            let useOokla = engine == "ookla"
                            DispatchQueue.global().async {
                                let r = SystemInfo.speedTest(ookla: useOokla)
                                DispatchQueue.main.async { result = r; testFailed = (r == nil); testing = false }
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(testing || (engine == "ookla" && !ooklaInstalled))
                        if testing { ProgressView().controlSize(.small) }
                        if engine == "ookla" && !ooklaInstalled {
                            Button(L("Copy command")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(brewCmd, forType: .string)
                            }.buttonStyle(GhostButtonStyle())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
        .padding(20)
        .onAppear {
            LocationAccess.shared.request { refreshInfo() }
            refreshInfo()
        }
    }
}

// MARK: - Disk

struct DiskView: View {
    @EnvironmentObject var monitor: Monitor
    @State private var range: HistRange = .live
    @State private var categories: [DiskCategory] = []
    @State private var analyzing = false

    var body: some View {
        let s = monitor.stats
        let l = monitor.latest
        let used = max(s.diskTotalGB - s.diskFreeGB, 0)
        let usedPct = s.diskTotalGB > 0 ? used / s.diskTotalGB * 100 : 0
        VStack(spacing: 14) {
            PageHeader(title: L("Disk"), subtitle: L("Space, usage map by category and read and write activity."))
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: L("Space"), value: L("%.0f GB free", s.diskFreeGB))
                    ProgressView(value: min(usedPct, 100), total: 100).tint(Theme.level(usedPct))
                    Text(L("%.0f GB used of %.0f GB (%.0f%%)", used, s.diskTotalGB, usedPct))
                        .font(.callout).foregroundStyle(Theme.dim)
                }.frame(maxWidth: .infinity, alignment: .leading).card()
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Read")).font(.caption).foregroundStyle(Theme.dim)
                        Text(Fmt.rate(l.dr)).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(Theme.amber)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Write")).font(.caption).foregroundStyle(Theme.dim)
                        Text(Fmt.rate(l.dw)).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(Theme.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle(title: L("Disk activity"), legend: [(L("Read"), Theme.amber), (L("Write"), Theme.red)])
                    RangePicker(range: $range)
                }
                MultiChart(series: [
                    SeriesData(id: L("Read"), color: Theme.amber, points: monitor.points(\.dr, range)),
                    SeriesData(id: L("Write"), color: Theme.red, points: monitor.points(\.dw, range)),
                ], yFormat: { Fmt.rate($0) }, dayLabels: range == .d7)
            }
            .frame(maxHeight: .infinity, alignment: .top).card()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CardTitle(title: L("Usage map by category"))
                    Button(analyzing ? L("Analyzing...") : L("Analyze")) {
                        analyzing = true
                        categories = []
                        DispatchQueue.global().async {
                            _ = SystemInfo.diskCategories { c in
                                DispatchQueue.main.async { categories.append(c) }
                            }
                            DispatchQueue.main.async { analyzing = false }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(analyzing)
                    if analyzing { ProgressView().controlSize(.small) }
                }
                if categories.isEmpty {
                    Text(L("Click Analyze. It can take 1 to 3 minutes and macOS may ask for access to Documents, Downloads and Desktop."))
                        .font(.callout).foregroundStyle(Theme.dim)
                } else {
                    Chart(categories.sorted { $0.gb > $1.gb }) { c in
                        BarMark(x: .value("GB", c.gb), y: .value(L("Category"), c.id))
                            .foregroundStyle(LinearGradient(colors: [Theme.violet, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                            .cornerRadius(3)
                            .annotation(position: .trailing) {
                                Text(String(format: "%.1f GB", c.gb)).font(.caption2).foregroundStyle(Theme.dim)
                            }
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis { AxisMarks { _ in AxisValueLabel().font(.caption).foregroundStyle(Theme.text) } }
                    .frame(height: CGFloat(max(categories.count, 1)) * 22 + 6)
                    let sum = categories.reduce(0) { $0 + $1.gb }
                    Text(L("Analyzed total: %.1f GB. The rest (system, snapshots, other users) is not shown here.", sum))
                        .font(.caption2).foregroundStyle(Theme.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .padding(20)
    }
}
