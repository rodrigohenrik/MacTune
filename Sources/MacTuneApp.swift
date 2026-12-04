import SwiftUI

@main
struct MacTuneApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var monitor = Monitor()
    @StateObject private var uninstall = UninstallModel()

    init() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--optimize-report") {
            Optimizer.runHeadless(outputDir: a.count > i + 1 ? a[i + 1] : "~/Library/Application Support/MacTune/reports")
        }
    }

    var body: some Scene {
        WindowGroup("MacTune", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(monitor)
                .environmentObject(uninstall)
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
        } label: {
            Image(systemName: "memorychip")
            Text("\(Int(monitor.latest.ram))%")
        }
        .menuBarExtraStyle(.window)
    }
}
