import Foundation
import AppKit

// MARK: - Definicao das funcoes

struct CleanTask: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let group: String
    var needsAdmin = false
    var defaultOn = false

    static let all: [CleanTask] = [
        CleanTask(id: "caches", title: L("App caches"),
                  detail: L("Third-party app caches in Library/Caches. Skips open apps and protected folders."),
                  symbol: "internaldrive", group: "Files", defaultOn: true),
        CleanTask(id: "logs", title: L("Logs and crash reports"),
                  detail: L("Library/Logs and CrashReporter older than 14 days."),
                  symbol: "doc.text", group: "Files", defaultOn: true),
        CleanTask(id: "dotcache", title: L("~/.cache folder"),
                  detail: L("Command-line tool caches. AI models are preserved."),
                  symbol: "folder", group: "Files", defaultOn: true),
        CleanTask(id: "trash", title: L("Empty the Trash"),
                  detail: L("Permanent. Asks for permission to control Finder."),
                  symbol: "trash", group: "Files"),

        CleanTask(id: "npm", title: L("npm cache"),
                  detail: L("~/.npm/_cacache. npm rebuilds it on its own."),
                  symbol: "shippingbox", group: "Development", defaultOn: true),
        CleanTask(id: "xcode", title: "Xcode DerivedData",
                  detail: L("Xcode build artifacts."),
                  symbol: "hammer", group: "Development", defaultOn: true),
        CleanTask(id: "brew", title: "Homebrew",
                  detail: L("brew cleanup and autoremove (orphaned packages)."),
                  symbol: "mug", group: "Development", defaultOn: true),
        CleanTask(id: "docker", title: "Docker / Colima",
                  detail: L("Removes stopped containers, dangling images and build cache. Volumes are preserved."),
                  symbol: "shippingbox.circle", group: "Development"),

        CleanTask(id: "memory", title: L("Free inactive memory"),
                  detail: L("Runs purge. Temporary effect. Asks for the administrator password."),
                  symbol: "memorychip", group: "System", needsAdmin: true),
        CleanTask(id: "dns", title: L("Flush DNS cache"),
                  detail: L("Useful when sites do not resolve. Asks for the administrator password."),
                  symbol: "network", group: "System", needsAdmin: true),
        CleanTask(id: "animations", title: L("Reduce animations"),
                  detail: L("Turns off Dock and window animations. Reversible in the Cleaning screen."),
                  symbol: "bolt", group: "System"),
    ]
}

struct ProcInfo: Identifiable {
    let id: Int32
    let name: String
    let mb: Int
}

struct AppGroup: Identifiable {
    let id: String
    let name: String
    let mb: Int
    let count: Int
    let appPath: String?
}

struct LaunchItem: Identifiable {
    let id: String          // nome do arquivo
    let label: String
    var enabled: Bool
    let url: URL
}

struct BigFile: Identifiable {
    let id: URL
    let size: Int64
}

// MARK: - Motor

enum Engine {
    static let fm = FileManager.default
    static var home: URL { fm.homeDirectoryForCurrentUser }

    static let protectedCaches: [String] = [
        "ms-playwright", "colima", "lima", "Homebrew", "huggingface", "torch",
        "whisper", "puppeteer", "selenium", "ollama", "lm-studio",
    ]

    static func isProtected(_ name: String) -> Bool {
        if name.hasPrefix("com.apple.") || name.hasPrefix("com.pokemon.") || name.hasPrefix("ms-playwright") {
            return true
        }
        if protectedCaches.contains(name) { return true }
        let extra = UserDefaults.standard.string(forKey: "protectedExtra") ?? ""
        let extras = extra.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return extras.contains(name)
    }

    static func ownerRunning(_ name: String, _ running: Set<String>) -> Bool {
        if name.hasPrefix("BraveSoftware") { return running.contains("Brave Browser") }
        if name.hasPrefix("Google") { return running.contains("Google Chrome") }
        if name.hasPrefix("Firefox") || name.hasPrefix("Mozilla") || name.hasPrefix("org.mozilla") {
            return running.contains("Firefox")
        }
        if name.hasPrefix("Microsoft") || name.hasPrefix("com.microsoft.edgemac") {
            return running.contains("Microsoft Edge")
        }
        if name.hasPrefix("company.thebrowser") { return running.contains("Arc") }
        if name.hasPrefix("com.operasoftware") { return running.contains("Opera") }
        return false
    }

    /// So permite mexer dentro do HOME e nunca no proprio HOME.
    static func isSafe(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.path
        let h = home.standardizedFileURL.path
        return p.hasPrefix(h + "/") && p != h
    }

    static func children(_ dir: URL) -> [URL] {
        let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }

    // MARK: arquivos

    static func dirSize(_ dir: URL) -> Int64 {
        guard let en = fm.enumerator(at: dir,
                                     includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey],
                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            if let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]),
               v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    static func oldFiles(in dir: URL, days: Int) -> [(URL, Int64)] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey]
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: keys,
                                     options: [], errorHandler: { _, _ in true }) else { return [] }
        var out: [(URL, Int64)] = []
        for case let url as URL in en {
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true,
                  let m = v.contentModificationDate, m < cutoff else { continue }
            out.append((url, Int64(v.totalFileAllocatedSize ?? 0)))
        }
        return out
    }

    static func removeEmptyDirs(in root: URL) {
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                     options: [], errorHandler: { _, _ in true }) else { return }
        var dirs: [URL] = []
        for case let url as URL in en {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { dirs.append(url) }
        }
        for d in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            if let c = try? fm.contentsOfDirectory(atPath: d.path), c.isEmpty {
                try? fm.removeItem(at: d)
            }
        }
    }

    /// Apaga (ou so mede) arquivos mais antigos que N dias. Retorna bytes.
    static func cleanOld(_ dir: URL, days: Int, apply: Bool) -> Int64 {
        guard isSafe(dir), fm.fileExists(atPath: dir.path) else { return 0 }
        let files = oldFiles(in: dir, days: days)
        let total = files.reduce(Int64(0)) { $0 + $1.1 }
        if apply && total > 0 {
            for (url, _) in files where isSafe(url) { try? fm.removeItem(at: url) }
            removeEmptyDirs(in: dir)
        }
        return total
    }

    /// Esvazia o conteudo de uma pasta (a pasta em si permanece).
    static func clearContents(_ dir: URL, apply: Bool) -> Int64 {
        guard isSafe(dir), fm.fileExists(atPath: dir.path) else { return 0 }
        let size = dirSize(dir)
        if apply && size > 0 {
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for item in items where isSafe(item) { try? fm.removeItem(at: item) }
        }
        return size
    }

    // MARK: shell

    @discardableResult
    static func sh(_ cmd: String) -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", cmd]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    static func firstExecutable(_ paths: [String]) -> String? {
        paths.first { fm.isExecutableFile(atPath: $0) }
    }

    @MainActor
    static func runAppleScript(_ source: String) -> String? {
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err = err {
            return (err[NSAppleScript.errorMessage] as? String) ?? L("unknown error")
        }
        return nil
    }

    @MainActor
    static func runAdmin(_ shell: String) -> String? {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return runAppleScript("do shell script \"\(escaped)\" with administrator privileges")
    }

    @MainActor
    static func emptyTrash() -> String? {
        runAppleScript("tell application \"Finder\" to empty trash")
    }

    // MARK: tarefas

    /// Executa (apply = true) ou simula uma tarefa. Retorna bytes e uma nota.
    static func perform(_ id: String, days: Int, running: Set<String>, apply: Bool) -> (Int64, String) {
        let lib = home.appendingPathComponent("Library")
        switch id {
        case "caches":
            var total: Int64 = 0
            var skipped: [String] = []
            for child in children(lib.appendingPathComponent("Caches")) {
                let name = child.lastPathComponent
                if isProtected(name) { continue }
                if ownerRunning(name, running) { skipped.append(name); continue }
                total += cleanOld(child, days: days, apply: apply)
            }
            return (total, skipped.isEmpty ? "" : L("skipped (app open): ") + skipped.joined(separator: ", "))

        case "logs":
            let a = cleanOld(lib.appendingPathComponent("Logs"), days: 14, apply: apply)
            let b = cleanOld(lib.appendingPathComponent("Application Support/CrashReporter"), days: 14, apply: apply)
            return (a + b, "")

        case "dotcache":
            var total: Int64 = 0
            for child in children(home.appendingPathComponent(".cache")) {
                if isProtected(child.lastPathComponent) { continue }
                total += cleanOld(child, days: days, apply: apply)
            }
            return (total, "")

        case "trash":
            return (dirSize(home.appendingPathComponent(".Trash")), "")

        case "npm":
            return (clearContents(home.appendingPathComponent(".npm/_cacache"), apply: apply), "")

        case "xcode":
            return (clearContents(lib.appendingPathComponent("Developer/Xcode/DerivedData"), apply: apply), "")

        case "brew":
            guard let brew = firstExecutable(["/usr/local/bin/brew", "/opt/homebrew/bin/brew"]) else {
                return (0, L("Homebrew not found"))
            }
            let size = dirSize(lib.appendingPathComponent("Caches/Homebrew"))
            if apply { sh("\(brew) cleanup -s --prune=\(days); \(brew) autoremove") }
            return (size, L("estimated value"))

        case "docker":
            guard let docker = firstExecutable(["/usr/local/bin/docker", "/opt/homebrew/bin/docker"]) else {
                return (0, L("Docker not found"))
            }
            if sh("\(docker) info").status != 0 { return (0, L("Docker/Colima stopped")) }
            if apply {
                sh("\(docker) system prune -f; \(docker) builder prune -f")
                return (0, L("prune done, volumes preserved"))
            }
            return (0, L("prune without volumes"))

        case "animations":
            if apply { setAnimations(reduced: true) }
            return (0, "")

        default:
            return (0, "")
        }
    }

    static func setAnimations(reduced: Bool) {
        if reduced {
            sh("defaults write com.apple.dock launchanim -bool false; "
               + "defaults write com.apple.dock expose-animation-duration -float 0.1; "
               + "defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false; "
               + "defaults write NSGlobalDomain NSWindowResizeTime -float 0.001; killall Dock")
        } else {
            sh("defaults delete com.apple.dock launchanim; "
               + "defaults delete com.apple.dock expose-animation-duration; "
               + "defaults delete NSGlobalDomain NSAutomaticWindowAnimationsEnabled; "
               + "defaults delete NSGlobalDomain NSWindowResizeTime; killall Dock")
        }
    }

    // MARK: processos

    static func topProcesses(limit: Int = 15) -> [ProcInfo] {
        let out = sh("ps -Ao pid=,rss=,comm= -m | head -\(limit)").out
        var list: [ProcInfo] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int32(parts[0]), let rss = Int(parts[1]) else { continue }
            let name = URL(fileURLWithPath: String(parts[2])).lastPathComponent
            list.append(ProcInfo(id: pid, name: name, mb: rss / 1024))
        }
        return list
    }

    // MARK: inicializacao

    static var agentsDir: URL { home.appendingPathComponent("Library/LaunchAgents") }
    static var disabledDir: URL { home.appendingPathComponent("Library/LaunchAgents.disabled") }

    /// Agrupa todos os processos por aplicativo (ex.: o Brave e seus dezenas de helpers viram uma linha).
    static func groupedProcesses() -> (groups: [AppGroup], total: Int) {
        let out = sh("ps -Ao pid=,rss=,comm=").out
        var mb: [String: Int] = [:]
        var cnt: [String: Int] = [:]
        var path: [String: String] = [:]
        var total = 0
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let rss = Int(parts[1]) else { continue }
            total += 1
            let cmd = String(parts[2])
            var key: String
            var appPrefix: String? = nil
            if let r = cmd.range(of: ".app/") {
                appPrefix = String(cmd[..<r.lowerBound]) + ".app"
            } else if cmd.hasSuffix(".app") {
                appPrefix = cmd
            }
            if let p = appPrefix {
                key = URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent
                if path[key] == nil { path[key] = p }
            } else {
                key = URL(fileURLWithPath: cmd).lastPathComponent
            }
            mb[key, default: 0] += rss / 1024
            cnt[key, default: 0] += 1
        }
        let groups = mb.map { AppGroup(id: $0.key, name: $0.key, mb: $0.value, count: cnt[$0.key] ?? 1, appPath: path[$0.key]) }
            .sorted { $0.mb > $1.mb }
        return (groups, total)
    }

    static func plistLabel(_ url: URL) -> String {
        if let data = try? Data(contentsOf: url),
           let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let label = obj["Label"] as? String {
            return label
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func launchItems() -> [LaunchItem] {
        var items: [LaunchItem] = []
        for (dir, enabled) in [(agentsDir, true), (disabledDir, false)] {
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "plist" {
                items.append(LaunchItem(id: f.lastPathComponent, label: plistLabel(f), enabled: enabled, url: f))
            }
        }
        return items.sorted { $0.label.lowercased() < $1.label.lowercased() }
    }

    /// Move o plist entre as pastas. Retorna mensagem de erro ou nil.
    static func setLaunchItem(_ item: LaunchItem, enabled: Bool) -> String? {
        let uid = getuid()
        do {
            if enabled {
                try fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)
                let dest = agentsDir.appendingPathComponent(item.id)
                try fm.moveItem(at: item.url, to: dest)
                sh("launchctl bootstrap gui/\(uid) '\(dest.path)'")
            } else {
                sh("launchctl bootout gui/\(uid)/\(item.label)")
                try fm.createDirectory(at: disabledDir, withIntermediateDirectories: true)
                try fm.moveItem(at: item.url, to: disabledDir.appendingPathComponent(item.id))
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: arquivos grandes

    static func largeFiles(minMB: Int) -> [BigFile] {
        let minBytes = Int64(minMB) * 1_048_576
        var found: [BigFile] = []
        for name in ["Downloads", "Desktop", "Documents", "Movies"] {
            let dir = home.appendingPathComponent(name)
            guard let en = fm.enumerator(at: dir,
                                         includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                         options: [.skipsPackageDescendants],
                                         errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in en {
                if let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   v.isRegularFile == true, let s = v.fileSize, Int64(s) >= minBytes {
                    found.append(BigFile(id: url, size: Int64(s)))
                }
            }
        }
        return Array(found.sorted { $0.size > $1.size }.prefix(40))
    }
}
