import Foundation
import AppKit
import SwiftUI

// MARK: - Modelo

struct StartItem: Identifiable {
    enum Kind: String {
        case login, userAgent, systemAgent, registered, daemon
    }
    let id: String
    let label: String
    let detail: String
    let kind: Kind
    var enabled: Bool
    var canToggle: Bool
    var url: URL? = nil
    var legacyURL: URL? = nil
}

// MARK: - Agentes (launchd)

enum Startup {
    static let fm = FileManager.default

    /// Le o banco de overrides do launchd (o mesmo que os Ajustes do Sistema usam).
    static func disabledMap() -> [String: Bool] {
        let out = Engine.sh("launchctl print-disabled gui/\(getuid())").out
        var map: [String: Bool] = [:]
        for line in out.split(separator: "\n") {
            guard let q1 = line.firstIndex(of: "\"") else { continue }
            let rest = line[line.index(after: q1)...]
            guard let q2 = rest.firstIndex(of: "\"") else { continue }
            let label = String(rest[..<q2])
            if line.contains("=> disabled") || line.contains("=> true") {
                map[label] = true
            } else if line.contains("=> enabled") || line.contains("=> false") {
                map[label] = false
            }
        }
        return map
    }

    static func plists(in dir: URL) -> [(URL, String)] {
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "plist" }.map { ($0, Engine.plistLabel($0)) }
    }

    private static func short(_ url: URL) -> String {
        url.path.replacingOccurrences(of: Engine.home.path, with: "~")
    }

    static func loadAgents() -> [StartItem] {
        let map = disabledMap()
        var items: [StartItem] = []
        var seen = Set<String>()

        for (url, label) in plists(in: Engine.agentsDir) {
            seen.insert(label)
            items.append(StartItem(id: "u:" + url.lastPathComponent, label: label, detail: short(url),
                                   kind: .userAgent, enabled: map[label] != true, canToggle: true, url: url))
        }

        // Arquivos movidos por versoes anteriores do MacTune.
        let userNames = Set(items.compactMap { $0.url?.lastPathComponent })
        for (url, label) in plists(in: Engine.disabledDir) where !userNames.contains(url.lastPathComponent) {
            seen.insert(label)
            items.append(StartItem(id: "l:" + url.lastPathComponent, label: label, detail: short(url),
                                   kind: .userAgent, enabled: false, canToggle: true, url: nil, legacyURL: url))
        }

        for (url, label) in plists(in: URL(fileURLWithPath: "/Library/LaunchAgents")) where !label.hasPrefix("com.apple.") {
            seen.insert(label)
            items.append(StartItem(id: "s:" + url.lastPathComponent, label: label, detail: url.path,
                                   kind: .systemAgent, enabled: map[label] != true, canToggle: true, url: url))
        }

        for (label, disabled) in map where !seen.contains(label) && !label.hasPrefix("com.apple.") {
            items.append(StartItem(id: "r:" + label, label: label, detail: "Registrado pelo próprio aplicativo",
                                   kind: .registered, enabled: !disabled, canToggle: true))
        }

        for (url, label) in plists(in: URL(fileURLWithPath: "/Library/LaunchDaemons")) where !label.hasPrefix("com.apple.") {
            items.append(StartItem(id: "d:" + url.lastPathComponent, label: label, detail: url.path,
                                   kind: .daemon, enabled: true, canToggle: false))
        }
        return items.sorted { $0.label.lowercased() < $1.label.lowercased() }
    }

    /// Liga ou desliga pelo launchd, sem mover arquivos. Retorna mensagem de erro ou nil.
    static func set(_ item: StartItem, enabled on: Bool) -> String? {
        let uid = getuid()
        var plist = item.url

        if on, let legacy = item.legacyURL {
            try? fm.createDirectory(at: Engine.agentsDir, withIntermediateDirectories: true)
            let dest = Engine.agentsDir.appendingPathComponent(legacy.lastPathComponent)
            do {
                if fm.fileExists(atPath: dest.path) {
                    try fm.trashItem(at: legacy, resultingItemURL: nil)   // copia antiga duplicada vai para a Lixeira
                } else {
                    try fm.moveItem(at: legacy, to: dest)
                }
                plist = dest
            } catch {
                return error.localizedDescription
            }
        }

        if on {
            Engine.sh("launchctl enable gui/\(uid)/\(item.label)")
            if let p = plist { Engine.sh("launchctl bootstrap gui/\(uid) '\(p.path)'") }
        } else {
            Engine.sh("launchctl disable gui/\(uid)/\(item.label)")
            Engine.sh("launchctl bootout gui/\(uid)/\(item.label)")
        }

        let nowDisabled = disabledMap()[item.label] == true
        if on != nowDisabled { return nil }
        return "O macOS não aplicou a mudança em \(item.label)."
    }
}

// MARK: - Itens de login (System Events)

@MainActor
enum LoginItems {
    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func list(_ source: String) -> [String]? {
        var err: NSDictionary?
        guard let d = NSAppleScript(source: source)?.executeAndReturnError(&err), err == nil else { return nil }
        var out: [String] = []
        if d.numberOfItems > 0 {
            for i in 1...d.numberOfItems { out.append(d.atIndex(i)?.stringValue ?? "") }
        }
        return out
    }

    static func current() -> [(String, String)]? {
        guard let names = list("tell application \"System Events\" to get the name of every login item"),
              let paths = list("tell application \"System Events\" to get the path of every login item") else { return nil }
        return Array(zip(names, paths))
    }

    private static func run(_ source: String) -> String? {
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err = err { return (err[NSAppleScript.errorMessage] as? String) ?? "erro desconhecido" }
        return nil
    }

    static func remove(name: String) -> String? {
        run("tell application \"System Events\" to delete (every login item whose name is \"\(esc(name))\")")
    }

    static func add(path: String) -> String? {
        run("tell application \"System Events\" to make login item at end with properties {path:\"\(esc(path))\", hidden:false}")
    }
}

@MainActor
final class StartupModel: ObservableObject {
    @Published var items: [StartItem] = []
    @Published var message = ""
    @Published var loginNote = ""
    @Published var loading = false

    private let rememberKey = "disabledLoginItems"

    private var remembered: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: rememberKey) as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: rememberKey) }
    }

    func load() {
        guard !loading else { return }
        loading = true
        Task {
            var all = await Task.detached { Startup.loadAgents() }.value
            loginNote = ""
            if let current = LoginItems.current() {
                let names = Set(current.map { $0.0 })
                for (n, p) in current {
                    all.append(StartItem(id: "login:" + n, label: n, detail: p, kind: .login, enabled: true, canToggle: true))
                }
                for (n, p) in remembered where !names.contains(n) {
                    all.append(StartItem(id: "login:" + n, label: n, detail: p, kind: .login, enabled: false, canToggle: true))
                }
            } else {
                loginNote = "Não consegui ler os itens de login. Permita o MacTune controlar o System Events em Ajustes do Sistema, Privacidade e Segurança, Automação."
            }
            items = all
            loading = false
        }
    }

    func items(_ kind: StartItem.Kind) -> [StartItem] {
        items.filter { $0.kind == kind }.sorted { $0.label.lowercased() < $1.label.lowercased() }
    }

    func set(_ item: StartItem, enabled on: Bool) {
        message = ""
        if item.kind == .login {
            var r = remembered
            if on {
                if let err = LoginItems.add(path: item.detail) { message = err } else { r.removeValue(forKey: item.label) }
            } else {
                if let err = LoginItems.remove(name: item.label) { message = err } else { r[item.label] = item.detail }
            }
            remembered = r
            loading = false
            load()
            return
        }
        Task {
            let err = await Task.detached { Startup.set(item, enabled: on) }.value
            if let err = err { message = err }
            loading = false
            load()
        }
    }
}

// MARK: - Tela

struct StartRow: View {
    let item: StartItem
    let onToggle: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).lineLimit(1).truncationMode(.middle)
                Text(item.detail).font(.caption).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.canToggle {
                Toggle("", isOn: Binding(get: { item.enabled }, set: { onToggle($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Theme.cyan)
            } else {
                Text("somente leitura").font(.caption).foregroundStyle(Theme.dim)
            }
        }
        .padding(.vertical, 6)
    }
}

struct StartupView: View {
    @StateObject private var sm = StartupModel()

    private func section(_ title: String, _ note: String, _ kind: StartItem.Kind) -> some View {
        let list = sm.items(kind)
        return Group {
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: title.uppercased(), value: "\(list.count)")
                    Text(note).font(.caption).foregroundStyle(Theme.dim).padding(.bottom, 4)
                    ForEach(list) { it in
                        StartRow(item: it) { on in sm.set(it, enabled: on) }
                        if it.id != list.last?.id { Divider().overlay(Theme.border) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    var body: some View {
        ScrollPage {
            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    PageHeader(title: "Inicialização",
                               subtitle: "Os mesmos itens de Ajustes do Sistema, Geral, Itens de Login e Extensões, com chave para ligar e desligar.")
                    Button("Atualizar") { sm.load() }.buttonStyle(GhostButtonStyle())
                    Button("Abrir Ajustes do Sistema") {
                        if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                            NSWorkspace.shared.open(u)
                        }
                    }.buttonStyle(GhostButtonStyle())
                }
                if sm.loading && sm.items.isEmpty { ProgressView().controlSize(.small) }
                if !sm.message.isEmpty { Text(sm.message).font(.callout).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading) }
                if !sm.loginNote.isEmpty { Text(sm.loginNote).font(.callout).foregroundStyle(Theme.amber).frame(maxWidth: .infinity, alignment: .leading) }

                section("Abrir ao iniciar sessão", "Apps que abrem sozinhos quando você entra no Mac.", .login)
                section("Segundo plano: agentes do usuário", "Arquivos em ~/Library/LaunchAgents. Desligar não apaga nada.", .userAgent)
                section("Segundo plano: agentes para todos os usuários", "Arquivos em /Library/LaunchAgents (Adobe, Google, Epson e outros). Desligar vale só para a sua conta.", .systemAgent)
                section("Segundo plano: itens registrados por apps", "Ajudantes que os próprios apps cadastraram (aparecem em Permitir em Segundo Plano).", .registered)
                section("Daemons de sistema", "Rodam para todo o Mac e exigem administrador para mudar. Gerencie em Ajustes do Sistema.", .daemon)

                Text("Itens da Apple não aparecem. Desligar um agente pode quebrar o recurso do app (por exemplo, atualizações automáticas ou plugin de certificado digital).")
                    .font(.caption).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
        .onAppear { sm.load() }
    }
}
