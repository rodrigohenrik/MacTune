import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Cleaning

struct CleanView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("enabledTasks") private var enabledRaw: String = Prefs.defaultEnabled
    @AppStorage("cacheDays") private var days: Int = 7
    @AppStorage("protectedExtra") private var protectedExtra: String = ""
    @State private var langChoice = AppLanguage.stored
    @State private var langChanged = false
    @AppStorage("alertsOn") private var alertsOn = true
    @AppStorage("updateCheckOn") private var updateCheckOn = true
    @EnvironmentObject private var updater: UpdateChecker
    @AppStorage("alertSwapGB") private var alertSwap = 2.0
    @AppStorage("alertDiskPct") private var alertDisk = 10.0
    @AppStorage("alertCPU") private var alertCPU = 85.0
    @State private var confirm = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    private let groups = ["Files", "Development", "System"]

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { Set(enabledRaw.split(separator: ",").map(String.init)).contains(id) },
            set: { on in
                var s = Set(enabledRaw.split(separator: ",").map(String.init))
                if on { s.insert(id) } else { s.remove(id) }
                enabledRaw = s.sorted().joined(separator: ",")
            }
        )
    }

    var body: some View {
        ScrollPage {
            VStack(spacing: 16) {
                HStack {
                    PageHeader(title: L("Cleaning"), subtitle: L("Select the functions, use Simulate to preview the result, then run."))
                    Button(L("Simulate")) { model.scan() }.buttonStyle(GhostButtonStyle()).disabled(model.busy)
                    Button(L("Run cleaning")) { confirm = true }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                    if model.busy { ProgressView().controlSize(.small) }
                }

                ForEach(groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: L(g).uppercased())
                        ForEach(CleanTask.all.filter { $0.group == g }) { t in
                            Toggle(isOn: binding(t.id)) {
                                HStack(spacing: 10) {
                                    Image(systemName: t.symbol).frame(width: 22).foregroundStyle(Theme.cyan)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title).foregroundStyle(Theme.text)
                                        Text(t.detail).font(.caption).foregroundStyle(Theme.dim)
                                    }
                                    Spacer()
                                    if let e = model.estimates[t.id] {
                                        Text(e).font(.caption.weight(.semibold)).foregroundStyle(Theme.green)
                                    }
                                }
                            }
                            .toggleStyle(.switch)
                            .tint(Theme.cyan)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: L("SETTINGS"))
                    HStack {
                        Text(L("Language"))
                        Spacer()
                        Picker("", selection: $langChoice) {
                            ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                    }
                    .onChange(of: langChoice) { v in
                        AppLanguage.apply(v)
                        langChanged = true
                    }
                    if langChanged {
                        HStack {
                            Text(L("Restart MacTune to apply the language.")).font(.caption).foregroundStyle(Theme.amber)
                            Spacer()
                            Button(L("Restart now")) { AppLanguage.relaunch() }.buttonStyle(GhostButtonStyle())
                        }
                    }
                    Stepper(L("Delete caches older than %ld days", days), value: $days, in: 1...90)
                    TextField(L("Protected cache folders (comma separated)"), text: $protectedExtra)
                        .textFieldStyle(.roundedBorder)
                    Toggle(L("Open MacTune at login (keeps the full history)"), isOn: Binding(
                        get: { launchAtLogin },
                        set: { on in
                            do {
                                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                launchAtLogin = on
                                loginError = ""
                            } catch {
                                loginError = error.localizedDescription
                            }
                        }))
                        .toggleStyle(.switch).tint(Theme.cyan)
                    if !loginError.isEmpty { Text(loginError).font(.caption).foregroundStyle(Theme.red) }
                    Toggle(L("Check for updates automatically"), isOn: $updateCheckOn)
                        .toggleStyle(.switch).tint(Theme.cyan)
                    HStack(spacing: 10) {
                        Button(L("Check now")) { Task { await updater.check(manual: true) } }
                            .buttonStyle(GhostButtonStyle()).disabled(updater.checking)
                        if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(Theme.dim) }
                        if updater.available != nil {
                            Button(L("Download update")) { updater.openDownload() }.buttonStyle(GhostButtonStyle())
                        }
                    }
                    Text(L("Checks GitHub once a day for a new release. Nothing is downloaded or installed without you."))
                        .font(.caption).foregroundStyle(Theme.dim)
                    Button(L("Restore default macOS animations")) {
                        DispatchQueue.global().async { Engine.setAnimations(reduced: false) }
                    }.buttonStyle(GhostButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: L("ALERTS"))
                    Toggle(L("Notify me when something goes out of the ordinary"), isOn: $alertsOn)
                        .toggleStyle(.switch).tint(Theme.cyan)
                    if alertsOn {
                        Stepper(L("Swap above %.1f GB", alertSwap), value: $alertSwap, in: 0.5...8, step: 0.5)
                        Stepper(L("Free disk below %.0f%%", alertDisk), value: $alertDisk, in: 3...30, step: 1)
                        Stepper(L("CPU above %.0f%% for 3 minutes", alertCPU), value: $alertCPU, in: 50...100, step: 5)
                        Text(L("Critical memory pressure also triggers an alert. At most one alert of each kind every 30 minutes, always naming the top consumer."))
                            .font(.caption).foregroundStyle(Theme.dim)
                        Button(L("Test notification")) { AlertCenter.shared.test() }.buttonStyle(GhostButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                if !model.log.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        CardTitle(title: L("LOG"))
                        ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.text)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            }
            .padding(24)
        }
        .confirmationDialog(L("Run the cleaning with the selected functions?"), isPresented: $confirm) {
            Button(L("Run"), role: .destructive) { model.run() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Deleted files do not come back. Use Simulate first if in doubt."))
        }
    }
}

// MARK: - Processes

struct ProcessView: View {
    @State private var groups: [AppGroup] = []
    @State private var total = 0
    @State private var target: AppGroup?

    private func runningApp(_ g: AppGroup) -> NSRunningApplication? {
        guard let path = g.appPath else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.path == path && $0.activationPolicy == .regular
                && $0.bundleIdentifier != "com.apple.finder"
                && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
    }

    private func load() {
        DispatchQueue.global().async {
            let r = Engine.groupedProcesses()
            DispatchQueue.main.async { groups = r.groups; total = r.total }
        }
    }

    private func sizeText(_ mb: Int) -> String { mb >= 1024 ? String(format: "%.1f GB", Double(mb) / 1024) : "\(mb) MB" }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                PageHeader(title: L("Processes"),
                           subtitle: L("Memory by application, adding up all of each app's processes. %ld processes in total.", total))
                Button(L("Refresh")) { load() }.buttonStyle(GhostButtonStyle())
            }
            VStack(spacing: 0) {
                ForEach(groups.prefix(11)) { g in
                    HStack {
                        Text(g.name).lineLimit(1)
                        if g.count > 1 {
                            Text(L("%ld processes", g.count)).font(.caption).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Text(sizeText(g.mb)).monospacedDigit().foregroundStyle(g.mb > 1500 ? Theme.amber : Theme.dim)
                        if runningApp(g) != nil {
                            Button(L("Close app")) { target = g }.buttonStyle(GhostButtonStyle())
                        } else {
                            Color.clear.frame(width: 82, height: 1)
                        }
                    }
                    .padding(.vertical, 5)
                    Divider().overlay(Theme.border)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .card()
        }
        .padding(24)
        .onAppear { load() }
        .confirmationDialog(L("Close %@?", target?.name ?? ""), isPresented: Binding(
            get: { target != nil }, set: { if !$0 { target = nil } })) {
            Button(L("Close app"), role: .destructive) {
                if let t = target { runningApp(t)?.terminate() }
                target = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { load() }
            }
            Button(L("Cancel"), role: .cancel) { target = nil }
        } message: {
            Text(L("The app and all its processes will be closed normally. Save your work first."))
        }
    }
}

// MARK: - Large files

struct LargeFilesView: View {
    @State private var minMB = 500
    @State private var files: [BigFile] = []
    @State private var scanning = false

    var body: some View {
        VStack(spacing: 16) {
                PageHeader(title: L("Large files"),
                           subtitle: L("Searches Downloads, Desktop, Documents and Movies. Nothing is deleted: use Show in Finder and decide."))
                HStack {
                    Stepper(L("Larger than %ld MB", minMB), value: $minMB, in: 50...5000, step: 50)
                    Button(scanning ? L("Searching...") : L("Search")) {
                        scanning = true
                        let mb = minMB
                        DispatchQueue.global().async {
                            let r = Engine.largeFiles(minMB: mb)
                            DispatchQueue.main.async { files = r; scanning = false }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(scanning)
                    if scanning { ProgressView().controlSize(.small) }
                    Spacer()
                }
                .card()
                ScrollView {
                  VStack(spacing: 0) {
                    ForEach(files) { f in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.id.lastPathComponent).lineLimit(1)
                                Text(f.id.deletingLastPathComponent().path).font(.caption).foregroundStyle(Theme.dim).lineLimit(1)
                            }
                            Spacer()
                            Text(Fmt.bytes(f.size)).monospacedDigit().foregroundStyle(Theme.amber)
                            Button(L("Show in Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([f.id])
                            }.buttonStyle(GhostButtonStyle())
                        }
                        .padding(.vertical, 8)
                        Divider().overlay(Theme.border)
                    }
                    if files.isEmpty { Text(L("No results yet.")).foregroundStyle(Theme.dim).padding(.vertical, 8) }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .card()
        }
        .padding(24)
    }
}

// MARK: - Uninstall

struct UninstallView: View {
    @EnvironmentObject var um: UninstallModel
    @State private var query = ""
    @State private var confirm = false

    private var filtered: [AppEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = um.apps.sorted { a, b in
            if a.size != b.size { return a.size > b.size }
            return a.name.lowercased() < b.name.lowercased()
        }
        return q.isEmpty ? list : list.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                PageHeader(title: L("Uninstall apps"),
                           subtitle: L("Moves the app and its associated files to the Trash. Nothing is permanently deleted."))
                Button(L("Reload")) { um.apps = []; um.load() }.buttonStyle(GhostButtonStyle())
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 8) {
                    TextField(L("Search apps"), text: $query).textFieldStyle(.roundedBorder)
                    if um.loading { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filtered) { app in
                                Button { um.select(app) } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                            .resizable().frame(width: 28, height: 28)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(app.name).lineLimit(1)
                                            if app.protected {
                                                Text(app.protectedReason).font(.caption2).foregroundStyle(Theme.amber)
                                            }
                                        }
                                        Spacer()
                                        Text(app.size >= 0 ? Fmt.bytes(app.size) : "...")
                                            .font(.caption.monospacedDigit()).foregroundStyle(Theme.dim)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(um.selected?.id == app.id ? Theme.cyan.opacity(0.16) : Color.clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    if let app = um.selected {
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(.title3.weight(.semibold))
                                Text(app.bundleID.isEmpty ? app.url.path : app.bundleID).font(.caption).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            Text(Fmt.bytes(um.selectedBytes)).font(.title3.weight(.semibold)).foregroundStyle(Theme.green)
                        }
                        Text(L("Associated files")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim)
                        if um.scanningLeftovers {
                            ProgressView().controlSize(.small)
                        } else if um.leftovers.isEmpty {
                            Text(L("No associated files found in your Library.")).foregroundStyle(Theme.dim)
                        } else {
                            Text(L("Checked items were found by the app identifier. Unchecked ones were found by name only: review before checking."))
                                .font(.caption).foregroundStyle(Theme.dim)
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach($um.leftovers) { $l in
                                        Toggle(isOn: $l.selected) {
                                            HStack {
                                                Text(l.label).font(.caption).lineLimit(1).truncationMode(.middle)
                                                Spacer()
                                                Text(Fmt.bytes(l.size)).font(.caption.monospacedDigit()).foregroundStyle(Theme.dim)
                                            }
                                        }
                                        .toggleStyle(.checkbox)
                                    }
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        if app.protected {
                            Text(app.protectedReason + L(". It cannot be uninstalled here.")).foregroundStyle(Theme.amber)
                        } else {
                            HStack {
                                Button(um.busy ? L("Moving...") : L("Move to Trash")) { confirm = true }
                                    .buttonStyle(PrimaryButtonStyle(color: Theme.red))
                                    .disabled(um.busy)
                                if um.busy { ProgressView().controlSize(.small) }
                            }
                            Text(L("Leftovers in /Library (system level) need an administrator and are not touched."))
                                .font(.caption2).foregroundStyle(Theme.dim)
                        }
                    } else {
                        Text(L("Select an app on the left.")).foregroundStyle(Theme.dim)
                        Spacer()
                    }
                    if !um.message.isEmpty {
                        Text(um.message).font(.callout).foregroundStyle(Theme.text)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .card()
            }
        }
        .padding(24)
        .onAppear { um.load() }
        .confirmationDialog(L("Move %@ and the selected items to the Trash?", um.selected?.name ?? ""), isPresented: $confirm) {
            Button(L("Move to Trash"), role: .destructive) { um.uninstall() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Total: %@. You can restore from the Trash until you empty it.", Fmt.bytes(um.selectedBytes)))
        }
    }
}

// MARK: - Menu bar

struct MenuBarView: View {
    @EnvironmentObject var monitor: Monitor
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private func row(_ label: String, _ value: String, _ pct: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption).foregroundStyle(Theme.dim)
                Spacer()
                Text(value).font(.caption.monospacedDigit())
            }
            ProgressView(value: min(max(pct, 0), 100), total: 100).tint(Theme.level(pct))
        }
    }

    var body: some View {
        let s = monitor.stats
        let l = monitor.latest
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AppLogo(size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("MacTune").font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(L("Version %@", AppInfo.version)).font(.caption2).foregroundStyle(Theme.dim)
                }
            }
            UpdateBanner(compact: true)
            Divider().overlay(Theme.border)
            ClockCard(compact: true, longDate: true)
            Divider().overlay(Theme.border)
            row("CPU", Fmt.pct(l.cpu), l.cpu)
            row(L("Memory"), String(format: "%.1f / %.0f GB", s.ramUsedGB, s.ramTotalGB), l.ram)
            row("Swap", String(format: "%.2f GB", s.swapUsedGB), min(s.swapUsedGB / 4 * 100, 100))
            row(L("Free disk"), String(format: "%.0f GB", s.diskFreeGB),
                s.diskTotalGB > 0 ? (1 - s.diskFreeGB / s.diskTotalGB) * 100 : 0)
            HStack {
                Text("↓ " + Fmt.rate(l.down)).font(.caption.monospacedDigit()).foregroundStyle(Theme.cyan)
                Spacer()
                Text("↑ " + Fmt.rate(l.up)).font(.caption.monospacedDigit()).foregroundStyle(Theme.green)
            }
            Divider().overlay(Theme.border)
            HStack(spacing: 8) {
                Button(L("Clean now")) { model.run() }
                    .buttonStyle(MiniButtonStyle(primary: true))
                    .disabled(model.busy)
                    .help(L("Runs the functions selected in the Cleaning screen"))
                Button(L("Open app")) {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                .buttonStyle(MiniButtonStyle())
                Button(L("Quit")) { NSApplication.shared.terminate(nil) }
                    .buttonStyle(MiniButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 310)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }
}
