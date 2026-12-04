import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Limpeza

struct CleanView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("enabledTasks") private var enabledRaw: String = Prefs.defaultEnabled
    @AppStorage("cacheDays") private var days: Int = 7
    @AppStorage("protectedExtra") private var protectedExtra: String = ""
    @AppStorage("alertsOn") private var alertsOn = true
    @AppStorage("alertSwapGB") private var alertSwap = 2.0
    @AppStorage("alertDiskPct") private var alertDisk = 10.0
    @AppStorage("alertCPU") private var alertCPU = 85.0
    @State private var confirm = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    private let groups = ["Arquivos", "Desenvolvimento", "Sistema"]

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
                    PageHeader(title: "Limpeza", subtitle: "Marque as funções, use Simular para ver o resultado e depois execute.")
                    Button("Simular") { model.scan() }.buttonStyle(GhostButtonStyle()).disabled(model.busy)
                    Button("Executar limpeza") { confirm = true }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                    if model.busy { ProgressView().controlSize(.small) }
                }

                ForEach(groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: g.uppercased())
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
                    CardTitle(title: "PARÂMETROS")
                    Stepper("Apagar caches com mais de \(days) dias", value: $days, in: 1...90)
                    TextField("Pastas de cache protegidas (separadas por vírgula)", text: $protectedExtra)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Abrir o MacTune ao iniciar sessão (mantém o histórico completo)", isOn: Binding(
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
                    Button("Restaurar animações padrão do macOS") {
                        DispatchQueue.global().async { Engine.setAnimations(reduced: false) }
                    }.buttonStyle(GhostButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "ALERTAS")
                    Toggle("Avisar por notificação quando algo sair do normal", isOn: $alertsOn)
                        .toggleStyle(.switch).tint(Theme.cyan)
                    if alertsOn {
                        Stepper(String(format: "Swap acima de %.1f GB", alertSwap), value: $alertSwap, in: 0.5...8, step: 0.5)
                        Stepper(String(format: "Disco livre abaixo de %.0f%%", alertDisk), value: $alertDisk, in: 3...30, step: 1)
                        Stepper(String(format: "CPU acima de %.0f%% por 3 minutos", alertCPU), value: $alertCPU, in: 50...100, step: 5)
                        Text("Pressão de memória crítica também avisa. No máximo um aviso de cada tipo a cada 30 minutos, sempre citando o maior consumidor.")
                            .font(.caption).foregroundStyle(Theme.dim)
                        Button("Testar notificação") { AlertCenter.shared.test() }.buttonStyle(GhostButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                if !model.log.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        CardTitle(title: "REGISTRO")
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
        .confirmationDialog("Executar a limpeza com as funções marcadas?", isPresented: $confirm) {
            Button("Executar", role: .destructive) { model.run() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Arquivos apagados não voltam. Use Simular antes se tiver dúvida.")
        }
    }
}

// MARK: - Processos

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
                PageHeader(title: "Processos",
                           subtitle: "Memória por aplicativo, somando todos os processos de cada um. \(total) processos no total.")
                Button("Atualizar") { load() }.buttonStyle(GhostButtonStyle())
            }
            VStack(spacing: 0) {
                ForEach(groups.prefix(11)) { g in
                    HStack {
                        Text(g.name).lineLimit(1)
                        if g.count > 1 {
                            Text("\(g.count) processos").font(.caption).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Text(sizeText(g.mb)).monospacedDigit().foregroundStyle(g.mb > 1500 ? Theme.amber : Theme.dim)
                        if runningApp(g) != nil {
                            Button("Encerrar") { target = g }.buttonStyle(GhostButtonStyle())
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
        .confirmationDialog("Encerrar \(target?.name ?? "")?", isPresented: Binding(
            get: { target != nil }, set: { if !$0 { target = nil } })) {
            Button("Encerrar", role: .destructive) {
                if let t = target { runningApp(t)?.terminate() }
                target = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { load() }
            }
            Button("Cancelar", role: .cancel) { target = nil }
        } message: {
            Text("O app e todos os seus processos serão fechados normalmente. Salve seu trabalho antes.")
        }
    }
}

// MARK: - Arquivos grandes

struct LargeFilesView: View {
    @State private var minMB = 500
    @State private var files: [BigFile] = []
    @State private var scanning = false

    var body: some View {
        VStack(spacing: 16) {
                PageHeader(title: "Arquivos grandes",
                           subtitle: "Procura em Downloads, Desktop, Documents e Movies. Nada é apagado: use Mostrar no Finder e decida.")
                HStack {
                    Stepper("Maiores que \(minMB) MB", value: $minMB, in: 50...5000, step: 50)
                    Button(scanning ? "Procurando..." : "Procurar") {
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
                            Button("Mostrar no Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([f.id])
                            }.buttonStyle(GhostButtonStyle())
                        }
                        .padding(.vertical, 8)
                        Divider().overlay(Theme.border)
                    }
                    if files.isEmpty { Text("Nenhum resultado ainda.").foregroundStyle(Theme.dim).padding(.vertical, 8) }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .card()
        }
        .padding(24)
    }
}

// MARK: - Desinstalar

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
                PageHeader(title: "Desinstalar aplicativos",
                           subtitle: "Move o app e os arquivos associados para a Lixeira. Nada é apagado de forma definitiva.")
                Button("Recarregar") { um.apps = []; um.load() }.buttonStyle(GhostButtonStyle())
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 8) {
                    TextField("Buscar aplicativo", text: $query).textFieldStyle(.roundedBorder)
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
                        Text("Arquivos associados").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim)
                        if um.scanningLeftovers {
                            ProgressView().controlSize(.small)
                        } else if um.leftovers.isEmpty {
                            Text("Nenhum arquivo associado encontrado na sua Biblioteca.").foregroundStyle(Theme.dim)
                        } else {
                            Text("Os marcados foram achados pelo identificador do app. Os desmarcados foram achados só pelo nome: confira antes de marcar.")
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
                            Text(app.protectedReason + ". Não pode ser desinstalado por aqui.").foregroundStyle(Theme.amber)
                        } else {
                            HStack {
                                Button(um.busy ? "Movendo..." : "Mover para a Lixeira") { confirm = true }
                                    .buttonStyle(PrimaryButtonStyle(color: Theme.red))
                                    .disabled(um.busy)
                                if um.busy { ProgressView().controlSize(.small) }
                            }
                            Text("Restos em /Library (nível de sistema) exigem administrador e não são tocados.")
                                .font(.caption2).foregroundStyle(Theme.dim)
                        }
                    } else {
                        Text("Selecione um aplicativo à esquerda.").foregroundStyle(Theme.dim)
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
        .confirmationDialog("Mover \(um.selected?.name ?? "") e os itens marcados para a Lixeira?", isPresented: $confirm) {
            Button("Mover para a Lixeira", role: .destructive) { um.uninstall() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Total: \(Fmt.bytes(um.selectedBytes)). Você pode restaurar pela Lixeira até esvaziá-la.")
        }
    }
}

// MARK: - Barra de menus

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
                    Text("Versão \(AppInfo.version)").font(.caption2).foregroundStyle(Theme.dim)
                }
            }
            Divider().overlay(Theme.border)
            ClockCard(compact: true, longDate: true)
            Divider().overlay(Theme.border)
            row("CPU", Fmt.pct(l.cpu), l.cpu)
            row("Memória", String(format: "%.1f / %.0f GB", s.ramUsedGB, s.ramTotalGB), l.ram)
            row("Swap", String(format: "%.2f GB", s.swapUsedGB), min(s.swapUsedGB / 4 * 100, 100))
            row("Disco livre", String(format: "%.0f GB", s.diskFreeGB),
                s.diskTotalGB > 0 ? (1 - s.diskFreeGB / s.diskTotalGB) * 100 : 0)
            HStack {
                Text("↓ " + Fmt.rate(l.down)).font(.caption.monospacedDigit()).foregroundStyle(Theme.cyan)
                Spacer()
                Text("↑ " + Fmt.rate(l.up)).font(.caption.monospacedDigit()).foregroundStyle(Theme.green)
            }
            Divider().overlay(Theme.border)
            HStack(spacing: 8) {
                Button("Limpar agora") { model.run() }
                    .buttonStyle(MiniButtonStyle(primary: true))
                    .disabled(model.busy)
                    .help("Executa as funções marcadas na tela Limpeza")
                Button("Abrir app") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                .buttonStyle(MiniButtonStyle())
                Button("Sair") { NSApplication.shared.terminate(nil) }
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
