import Foundation
import AppKit
import SwiftUI

struct AppEntry: Identifiable, Hashable {
    let id: URL
    let name: String
    let bundleID: String
    var size: Int64
    let protected: Bool
    let protectedReason: String
    var url: URL { id }
}

struct Leftover: Identifiable {
    let id: URL
    let size: Int64
    let byBundleID: Bool
    var selected: Bool
    var label: String { id.path.replacingOccurrences(of: Engine.home.path, with: "~") }
}

enum Uninstaller {
    static let fm = FileManager.default

    /// Apps da Apple que podem ser removidos pelo usuario.
    static let removableApplePrefixes = ["com.apple.dt.", "com.apple.iWork.", "com.apple.iMovie", "com.apple.garageband"]

    static func protection(for bundleID: String, url: URL) -> (Bool, String) {
        if bundleID == Bundle.main.bundleIdentifier { return (true, "Este é o próprio MacTune") }
        if url.path.hasPrefix("/System/") { return (true, "App do sistema") }
        if bundleID.hasPrefix("com.apple.") {
            if removableApplePrefixes.contains(where: { bundleID.hasPrefix($0) }) { return (false, "") }
            return (true, "App da Apple protegido")
        }
        return (false, "")
    }

    static func listApps() -> [AppEntry] {
        var found: [AppEntry] = []
        let roots = [URL(fileURLWithPath: "/Applications"), Engine.home.appendingPathComponent("Applications")]
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for item in items {
                if item.pathExtension == "app" {
                    if let e = entry(for: item) { found.append(e) }
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let sub = (try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
                    for s in sub where s.pathExtension == "app" {
                        if let e = entry(for: s) { found.append(e) }
                    }
                }
            }
        }
        return found.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private static func entry(for url: URL) -> AppEntry? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        var bid = ""
        var name = url.deletingPathExtension().lastPathComponent
        if let data = try? Data(contentsOf: plist),
           let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            bid = obj["CFBundleIdentifier"] as? String ?? ""
            if let n = obj["CFBundleDisplayName"] as? String, !n.isEmpty { name = n }
            else if let n = obj["CFBundleName"] as? String, !n.isEmpty { name = n }
        }
        let (prot, reason) = protection(for: bid, url: url)
        return AppEntry(id: url, name: name, bundleID: bid, size: -1, protected: prot, protectedReason: reason)
    }

    static func sizeOf(_ url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if isDir.boolValue { return Engine.dirSize(url) }
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Procura restos do app na biblioteca do usuario.
    /// Itens achados pelo bundle ID ficam marcados; itens achados so pelo nome ficam desmarcados.
    static func leftovers(bundleID: String, name: String) -> [Leftover] {
        let lib = Engine.home.appendingPathComponent("Library")
        var byID: [URL] = []
        var byName: [URL] = []

        if !bundleID.isEmpty {
            let rel = [
                "Application Support/\(bundleID)", "Caches/\(bundleID)", "Preferences/\(bundleID).plist",
                "Containers/\(bundleID)", "Saved Application State/\(bundleID).savedState",
                "HTTPStorages/\(bundleID)", "HTTPStorages/\(bundleID).binarycookies",
                "WebKit/\(bundleID)", "Cookies/\(bundleID).binarycookies",
                "Application Scripts/\(bundleID)", "Logs/\(bundleID)", "LaunchAgents/\(bundleID).plist",
            ]
            for r in rel {
                let u = lib.appendingPathComponent(r)
                if fm.fileExists(atPath: u.path) { byID.append(u) }
            }
            // Preferencias por maquina (ByHost): nome-<UUID>.plist
            let byHost = lib.appendingPathComponent("Preferences/ByHost")
            for f in (try? fm.contentsOfDirectory(at: byHost, includingPropertiesForKeys: nil)) ?? []
            where f.lastPathComponent.hasPrefix(bundleID + ".") && f.pathExtension == "plist" {
                byID.append(f)
            }
            // Group Containers: "group.<id>" ou "<TEAM>.<id>"
            let gc = lib.appendingPathComponent("Group Containers")
            for f in (try? fm.contentsOfDirectory(at: gc, includingPropertiesForKeys: nil)) ?? [] {
                let n = f.lastPathComponent
                if n == bundleID || n == "group." + bundleID || n.hasSuffix("." + bundleID) { byID.append(f) }
            }
        }

        if name.count >= 4 {
            for r in ["Application Support", "Caches", "Logs"] {
                let dir = lib.appendingPathComponent(r)
                for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                    if f.lastPathComponent.lowercased() == name.lowercased(), !byID.contains(f) { byName.append(f) }
                }
            }
        }

        var out: [Leftover] = []
        for u in byID { out.append(Leftover(id: u, size: sizeOf(u), byBundleID: true, selected: true)) }
        for u in byName { out.append(Leftover(id: u, size: sizeOf(u), byBundleID: false, selected: false)) }
        return out.sorted { $0.size > $1.size }
    }

    /// Move para a Lixeira. Retorna (movidos, erros).
    static func trash(_ urls: [URL]) -> (Int, [String]) {
        var moved = 0
        var errors: [String] = []
        for u in urls {
            do {
                try fm.trashItem(at: u, resultingItemURL: nil)
                moved += 1
            } catch {
                errors.append("\(u.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (moved, errors)
    }
}

@MainActor
final class UninstallModel: ObservableObject {
    @Published var apps: [AppEntry] = []
    @Published var loading = false
    @Published var selected: AppEntry? = nil
    @Published var leftovers: [Leftover] = []
    @Published var scanningLeftovers = false
    @Published var message = ""
    @Published var busy = false

    func load() {
        guard !loading else { return }
        loading = true
        message = ""
        Task {
            let list = await Task.detached { Uninstaller.listApps() }.value
            apps = list
            loading = false
            // tamanhos em segundo plano, um por vez
            for app in list {
                let size = await Task.detached { Engine.dirSize(app.url) }.value
                if let idx = apps.firstIndex(where: { $0.id == app.id }) { apps[idx].size = size }
            }
        }
    }

    func select(_ app: AppEntry) {
        selected = app
        leftovers = []
        message = ""
        scanningLeftovers = true
        let bid = app.bundleID, name = app.name
        Task {
            let l = await Task.detached { Uninstaller.leftovers(bundleID: bid, name: name) }.value
            if selected?.id == app.id { leftovers = l }
            scanningLeftovers = false
        }
    }

    var selectedBytes: Int64 {
        (selected.map { $0.size > 0 ? $0.size : 0 } ?? 0)
            + leftovers.filter { $0.selected }.reduce(Int64(0)) { $0 + $1.size }
    }

    func isRunning(_ app: AppEntry) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == app.bundleID && !app.bundleID.isEmpty }
    }

    func uninstall() {
        guard let app = selected, !app.protected, !busy else { return }
        if let running = isRunning(app) {
            running.terminate()
            message = "O app estava aberto e recebeu o pedido para fechar. Aguarde alguns segundos e clique de novo."
            return
        }
        busy = true
        let urls = [app.url] + leftovers.filter { $0.selected }.map { $0.id }
        let total = selectedBytes
        Task {
            let (moved, errors) = await Task.detached { Uninstaller.trash(urls) }.value
            busy = false
            if errors.isEmpty {
                message = "\(app.name): \(moved) item(ns) movido(s) para a Lixeira (\(Fmt.bytes(total))). Esvazie a Lixeira para liberar o espaço."
                apps.removeAll { $0.id == app.id }
                selected = nil
                leftovers = []
            } else {
                message = "Movidos: \(moved). Falhas: " + errors.joined(separator: " | ")
                    + ". Apps instalados por pacote podem exigir remoção manual."
            }
        }
    }
}
