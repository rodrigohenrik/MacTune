import Foundation
import AppKit
import UserNotifications

/// Avisos automaticos (notificacoes do macOS) quando algo sai do normal.
@MainActor
final class AlertCenter {
    static let shared = AlertCenter()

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

    func test() {
        requestAuth()
        send("MacTune", "Os alertas estão funcionando.")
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
            if let t = top { body += " Maior consumidor: \(t.name) (\(Fmt.bytes(Int64(t.mb) * 1_048_576)))." }
            send(title, body)
        }
    }

    /// Chamado a cada ciclo do monitor (2 s).
    func evaluate(stats s: SystemStats, cpu: Double) {
        guard enabled else { return }
        requestAuth()

        if s.pressureLevel >= 4, ready("pressure") {
            fire("pressure", title: "Memória sob pressão crítica",
                 message: String(format: "Swap em %.1f GB. Feche apps pesados.", s.swapUsedGB))
        } else if s.swapUsedGB > swapLimit, ready("swap") {
            fire("swap", title: "Swap alto",
                 message: String(format: "%.1f GB em swap (limite %.1f GB). O Mac está usando o disco como memória.", s.swapUsedGB, swapLimit))
        }

        if s.diskTotalGB > 0, s.diskFreeGB / s.diskTotalGB * 100 < diskLimit, ready("disk") {
            fire("disk", title: "Pouco espaço em disco",
                 message: String(format: "Restam %.0f GB livres (%.0f%%). Rode a limpeza ou procure arquivos grandes.",
                                 s.diskFreeGB, s.diskFreeGB / s.diskTotalGB * 100))
        }

        if cpu > cpuLimit { cpuTicks += 1 } else { cpuTicks = max(0, cpuTicks - 2) }
        if cpuTicks >= 90, ready("cpu") {   // ~3 minutos seguidos
            cpuTicks = 0
            fire("cpu", title: "CPU alta há 3 minutos",
                 message: String(format: "Uso em %.0f%%.", cpu))
        }
    }
}
