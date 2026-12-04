import Foundation
import AppKit
import SwiftUI

enum Prefs {
    static let enabledKey = "enabledTasks"

    static var defaultEnabled: String {
        CleanTask.all.filter { $0.defaultOn }.map { $0.id }.sorted().joined(separator: ",")
    }

    static func enabledSet() -> Set<String> {
        let raw = UserDefaults.standard.string(forKey: enabledKey) ?? defaultEnabled
        return Set(raw.split(separator: ",").map(String.init))
    }

    static var days: Int {
        let d = UserDefaults.standard.integer(forKey: "cacheDays")
        return d > 0 ? d : 7
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var log: [String] = []
    @Published var busy = false
    @Published var estimates: [String: String] = [:]
    @Published var summary = ""

    private func runningNames() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.localizedName })
    }

    private func add(_ line: String) { log.append(line) }

    /// Simulacao: mede quanto seria liberado, sem apagar nada.
    func scan() {
        guard !busy else { return }
        busy = true
        estimates = [:]
        summary = ""
        log = ["Simulando. Nada será apagado."]
        let enabled = Prefs.enabledSet()
        let days = Prefs.days
        let running = runningNames()
        Task {
            var result: [String: String] = [:]
            for t in CleanTask.all where enabled.contains(t.id) && !t.needsAdmin && t.id != "animations" {
                let id = t.id
                let (bytes, note) = await Task.detached {
                    Engine.perform(id, days: days, running: running, apply: false)
                }.value
                if bytes > 0 {
                    result[id] = Fmt.bytes(bytes)
                } else {
                    result[id] = note.isEmpty ? "nada a limpar" : note
                }
            }
            estimates = result
            busy = false
            add("Simulação concluída.")
        }
    }

    /// Executa as funcoes marcadas.
    func run() {
        guard !busy else { return }
        busy = true
        log = []
        summary = ""
        estimates = [:]
        let enabled = Prefs.enabledSet()
        let days = Prefs.days
        let running = runningNames()
        let before = Stats.read()

        Task {
            var total: Int64 = 0
            for t in CleanTask.all where enabled.contains(t.id) {
                let id = t.id
                switch id {
                case "memory", "dns":
                    continue
                case "trash":
                    add("Executando: \(t.title)")
                    let size = await Task.detached {
                        Engine.dirSize(Engine.home.appendingPathComponent(".Trash"))
                    }.value
                    if let err = Engine.emptyTrash() {
                        add("Lixeira: \(err)")
                    } else {
                        total += size
                        add("Lixeira esvaziada (\(Fmt.bytes(size)))")
                    }
                default:
                    add("Executando: \(t.title)")
                    let (bytes, note) = await Task.detached {
                        Engine.perform(id, days: days, running: running, apply: true)
                    }.value
                    total += bytes
                    var line = "\(t.title): \(Fmt.bytes(bytes))"
                    if !note.isEmpty { line += " (\(note))" }
                    add(line)
                }
            }

            var cmds: [String] = []
            if enabled.contains("memory") { cmds.append("/usr/sbin/purge") }
            if enabled.contains("dns") {
                cmds.append("/usr/bin/dscacheutil -flushcache")
                cmds.append("/usr/bin/killall -HUP mDNSResponder")
            }
            if !cmds.isEmpty {
                add("Pedindo permissão de administrador")
                if let err = Engine.runAdmin(cmds.joined(separator: "; ")) {
                    add("Memória/DNS: \(err)")
                } else {
                    add("Memória/DNS: concluído")
                }
            }

            let after = Stats.read()
            let diskGain = max(0, after.diskFreeGB - before.diskFreeGB)
            summary = String(format: "Estimado liberado: %@. Disco livre +%.2f GB. RAM em uso: %.1f GB -> %.1f GB.",
                             Fmt.bytes(total), diskGain, before.ramUsedGB, after.ramUsedGB)
            add(summary)
            busy = false
        }
    }
}
