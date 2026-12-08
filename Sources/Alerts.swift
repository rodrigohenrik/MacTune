import Foundation
import AppKit
import UserNotifications

/// Automatic alerts (macOS notifications) when something goes out of range.
@MainActor
final class AlertCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertCenter()

    private override init() {
        super.init()
        if available { UNUserNotificationCenter.current().delegate = self }
    }

    /// Without this delegate macOS hides notifications while MacTune is the active app,
    /// so "Test notification" would show nothing.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    private var lastFired: [String: Date] = [:]
    private var cpuTicks = 0
    private var asked = false
    private let cooldown: TimeInterval = 30 * 60

    private var d: UserDefaults { .standard }
    private var enabled: Bool { d.object(forKey: "alertsOn") as? Bool ?? true }
    private var swapLimit: Double { d.object(forKey: "alertSwapGB") as? Double ?? 2.0 }
    private var diskLimit: Double { d.object(forKey: "alertDiskPct") as? Double ?? 10.0 }
    private var cpuLimit: Double { d.object(forKey: "alertCPU") as? Double ?? 85.0 }

    var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    func requestAuth() {
        guard available, !asked else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func send(_ title: String, _ body: String) {
        guard available else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    /// Asks for permission if needed, sends a test notification and reports the outcome.
    func test(_ done: @escaping @MainActor (_ message: String, _ blocked: Bool) -> Void) {
        guard available else { done(L("Notifications need the installed app (MacTune.app)."), false); return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in
            center.getNotificationSettings { settings in
                let status = settings.authorizationStatus
                Task { @MainActor in
                    if status == .denied {
                        done(L("Notifications are blocked for MacTune. Enable them in System Settings, Notifications."), true)
                        return
                    }
                    if settings.alertStyle == .none {
                        done(L("Alert style is None for MacTune. In System Settings, Notifications, choose Banners or Alerts."), true)
                        return
                    }
                    let c = UNMutableNotificationContent()
                    c.title = "MacTune"
                    c.body = L("Alerts are working.")
                    c.sound = .default
                    let req = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
                    center.add(req) { error in
                        Task { @MainActor in
                            if let e = error { done(L("Could not send the notification: %@", e.localizedDescription), false) }
                            else { done(L("Test notification sent. If you do not see it, check System Settings, Notifications, MacTune."), false) }
                        }
                    }
                }
            }
        }
    }

    /// `MacTune --test-notification`: prints the notification permission state and sends a test notification.
    nonisolated static func runHeadlessTest() -> Never {
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound]) { granted, err in
            c.getNotificationSettings { st in
                print("granted: \(granted) error: \(String(describing: err))")
                print("status: \(st.authorizationStatus.rawValue) (0 undetermined, 1 denied, 2 authorized) alertStyle: \(st.alertStyle.rawValue) (0 none, 1 banner, 2 alert) alert: \(st.alertSetting.rawValue) sound: \(st.soundSetting.rawValue) center: \(st.notificationCenterSetting.rawValue)")
                let n = UNMutableNotificationContent()
                n.title = "MacTune"
                n.body = "Test notification"
                n.sound = .default
                c.add(UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: nil)) { e in
                    print("added: \(String(describing: e))")
                    fflush(stdout)
                    Thread.sleep(forTimeInterval: 3)
                    exit(0)
                }
            }
        }
        RunLoop.main.run(until: Date().addingTimeInterval(15))
        exit(1)
    }

    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    private func ready(_ key: String) -> Bool {
        if let t = lastFired[key], Date().timeIntervalSince(t) < cooldown { return false }
        return true
    }

    private func fire(_ key: String, title: String, message: String) {
        lastFired[key] = Date()
        Task {
            let top = await Task.detached { Engine.groupedProcesses().groups.first }.value
            var body = message
            if let t = top { body += L(" Top consumer: %@ (%@).", t.name, Fmt.bytes(Int64(t.mb) * 1_048_576)) }
            send(title, body)
        }
    }

    /// Called on every monitor cycle (2 s).
    func evaluate(stats s: SystemStats, cpu: Double) {
        guard enabled else { return }
        requestAuth()

        if s.pressureLevel >= 4, ready("pressure") {
            fire("pressure", title: L("Critical memory pressure"),
                 message: L("Swap at %.1f GB. Close heavy apps.", s.swapUsedGB))
        } else if s.swapUsedGB > swapLimit, ready("swap") {
            fire("swap", title: L("High swap"),
                 message: L("%.1f GB in swap (limit %.1f GB). The Mac is using the disk as memory.", s.swapUsedGB, swapLimit))
        }

        if s.diskTotalGB > 0, s.diskFreeGB / s.diskTotalGB * 100 < diskLimit, ready("disk") {
            fire("disk", title: L("Low disk space"),
                 message: L("%.0f GB free (%.0f%%). Run the cleaning or look for large files.",
                                 s.diskFreeGB, s.diskFreeGB / s.diskTotalGB * 100))
        }

        if cpu > cpuLimit { cpuTicks += 1 } else { cpuTicks = max(0, cpuTicks - 2) }
        if cpuTicks >= 90, ready("cpu") {   // ~3 minutes in a row
            cpuTicks = 0
            fire("cpu", title: L("High CPU for 3 minutes"),
                 message: L("Usage at %.0f%%.", cpu))
        }
    }
}
