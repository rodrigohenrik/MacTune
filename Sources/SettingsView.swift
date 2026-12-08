import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Settings (all app preferences live here)

struct SettingsView: View {
    @EnvironmentObject private var updater: UpdateChecker
    @State private var langChoice = AppLanguage.stored
    @State private var langChanged = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""
    @AppStorage("updateCheckOn") private var updateCheckOn = true
    @AppStorage("cacheDays") private var days: Int = 7
    @AppStorage("protectedExtra") private var protectedExtra: String = ""
    @AppStorage("alertsOn") private var alertsOn = true
    @AppStorage("alertSwapGB") private var alertSwap = 2.0
    @AppStorage("alertDiskPct") private var alertDisk = 10.0
    @AppStorage("alertCPU") private var alertCPU = 85.0
    @AppStorage("speedEngine") private var engine: String = "apple"
    @State private var testMessage = ""
    @State private var testBlocked = false

    var body: some View {
        ScrollPage {
            VStack(spacing: 16) {
                PageHeader(title: L("Settings"), subtitle: L("Language, startup, updates, cleaning rules, alerts and speed test."))

                card(L("GENERAL")) {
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
                    Text(L("Dates and times follow the region set in System Settings, General, Language & Region."))
                        .font(.caption).foregroundStyle(Theme.dim)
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
                }

                card(L("UPDATES")) {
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
                }

                card(L("CLEANING")) {
                    Stepper(L("Delete caches older than %ld days", days), value: $days, in: 1...90)
                    TextField(L("Protected cache folders (comma separated)"), text: $protectedExtra)
                        .textFieldStyle(.roundedBorder)
                    Button(L("Restore default macOS animations")) {
                        DispatchQueue.global().async { Engine.setAnimations(reduced: false) }
                    }.buttonStyle(GhostButtonStyle())
                }

                card(L("ALERTS")) {
                    Toggle(L("Notify me when something goes out of the ordinary"), isOn: $alertsOn)
                        .toggleStyle(.switch).tint(Theme.cyan)
                    if alertsOn {
                        Stepper(L("Swap above %.1f GB", alertSwap), value: $alertSwap, in: 0.5...8, step: 0.5)
                        Stepper(L("Free disk below %.0f%%", alertDisk), value: $alertDisk, in: 3...30, step: 1)
                        Stepper(L("CPU above %.0f%% for 3 minutes", alertCPU), value: $alertCPU, in: 50...100, step: 5)
                        Text(L("Critical memory pressure also triggers an alert. At most one alert of each kind every 30 minutes, always naming the top consumer."))
                            .font(.caption).foregroundStyle(Theme.dim)
                        HStack(spacing: 10) {
                            Button(L("Test notification")) {
                                AlertCenter.shared.test { msg, blocked in testMessage = msg; testBlocked = blocked }
                            }.buttonStyle(GhostButtonStyle())
                            if testBlocked {
                                Button(L("Open Notification Settings")) { AlertCenter.openNotificationSettings() }
                                    .buttonStyle(GhostButtonStyle())
                            }
                        }
                        if !testMessage.isEmpty {
                            Text(testMessage).font(.caption).foregroundStyle(testBlocked ? Theme.amber : Theme.dim)
                        }
                    }
                }

                card(L("SPEED TEST")) {
                    HStack {
                        Text(L("Speed test engine"))
                        Spacer()
                        Picker("", selection: $engine) {
                            Text("Apple").tag("apple")
                            Text("Ookla").tag("ookla")
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 160)
                    }
                    Text(L("Apple uses the tool built into macOS. Ookla needs its command-line tool, with install steps on the Network screen."))
                        .font(.caption).foregroundStyle(Theme.dim)
                }
            }
            .padding(24)
        }
    }

    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
