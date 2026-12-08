import SwiftUI

@main
struct MacTuneApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var monitor = Monitor()
    @StateObject private var uninstall = UninstallModel()
    @StateObject private var updater = UpdateChecker.shared

    init() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--optimize-report") {
            Optimizer.runHeadless(outputDir: a.count > i + 1 ? a[i + 1] : "~/Library/Application Support/MacTune/reports")
        }
        if let i = a.firstIndex(of: "--check-update") {
            UpdateChecker.runHeadless(current: a.count > i + 1 ? a[i + 1] : AppInfo.version)
        }
        if a.contains("--test-notification") { AlertCenter.runHeadlessTest() }
        Task { @MainActor in UpdateChecker.shared.start() }
    }

    var body: some Scene {
        Window("MacTune", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(monitor)
                .environmentObject(uninstall)
                .environmentObject(updater)
                .frame(minWidth: 1040, minHeight: 760)
                .preferredColorScheme(.dark)
                .background(WindowConfigurator())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 860)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
                .environmentObject(monitor)
                .environmentObject(updater)
                .environment(\.locale, AppLocale.current)
        } label: {
            Image(systemName: "memorychip")
            Text("\(Int(monitor.latest.ram))%")
        }
        .menuBarExtraStyle(.window)
    }
}
