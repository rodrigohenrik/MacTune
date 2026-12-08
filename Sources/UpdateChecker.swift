import Foundation
import AppKit
import SwiftUI

struct ReleaseInfo: Equatable {
    let version: String
    let url: URL
}

/// Checks GitHub Releases for a newer version. Read-only: it never downloads or installs anything,
/// it only tells the user and opens the release page.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published var available: ReleaseInfo?
    @Published var checking = false
    @Published var status = ""

    nonisolated private static let repo = "rodrigohenrik/MacTune"
    private let interval: TimeInterval = 24 * 3600
    private var timer: Timer?

    private var d: UserDefaults { .standard }
    var autoEnabled: Bool { d.object(forKey: "updateCheckOn") as? Bool ?? true }

    /// Call once at launch. Checks now if the last check is older than 24 h, then re-checks every 6 h while running.
    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in UpdateChecker.shared.checkIfDue() }
        }
    }

    func checkIfDue() {
        guard autoEnabled else { return }
        let last = d.double(forKey: "updateLastCheck")
        if Date().timeIntervalSince1970 - last > interval { Task { await check(manual: false) } }
    }

    func check(manual: Bool, currentOverride: String? = nil) async {
        guard !checking else { return }
        checking = true
        if manual { status = L("Checking...") }
        defer { checking = false }
        let current = currentOverride ?? AppInfo.version
        do {
            let latest = try await Self.fetchLatest()
            d.set(Date().timeIntervalSince1970, forKey: "updateLastCheck")
            if Self.isNewer(latest.version, than: current) {
                available = latest
                if manual { status = L("Version %@ is available.", latest.version) }
                notifyOnce(latest)
            } else {
                available = nil
                if manual { status = L("You are up to date (version %@).", current) }
            }
        } catch {
            if manual { status = L("Could not check for updates. Try again later.") }
        }
    }

    func openDownload() {
        guard let u = available?.url else { return }
        NSWorkspace.shared.open(u)
    }

    private func notifyOnce(_ r: ReleaseInfo) {
        guard d.string(forKey: "updateNotifiedVersion") != r.version else { return }
        d.set(r.version, forKey: "updateNotifiedVersion")
        AlertCenter.shared.requestAuth()
        AlertCenter.shared.send(L("MacTune %@ is available", r.version),
                                L("Open MacTune and use the update card to download it."))
    }

    /// Headless mode for testing: `MacTune --check-update [current-version]`.
    nonisolated static func runHeadless(current: String) -> Never {
        let sem = DispatchSemaphore(value: 0)
        var code: Int32 = 0
        Task.detached {
            do {
                let r = try await fetchLatest()
                print("current: \(current)\nlatest: \(r.version)\nupdate available: \(isNewer(r.version, than: current))\nurl: \(r.url.absoluteString)")
            } catch {
                print("check failed: \(error.localizedDescription)"); code = 1
            }
            sem.signal()
        }
        sem.wait()
        exit(code)
    }

    // MARK: - Network and version logic

    nonisolated static func fetchLatest() async throws -> ReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacTune/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["draft"] as? Bool) != true, (json["prerelease"] as? Bool) != true,
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              page.scheme == "https", page.host == "github.com",
              page.path.hasPrefix("/\(repo)/")
        else { throw URLError(.cannotParseResponse) }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return ReleaseInfo(version: v, url: page)
    }

    /// Numeric dotted comparison: "1.10.0" > "1.9.2". Non-numeric parts count as 0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

/// Card shown in the sidebar and in the menu bar popup when an update exists.
struct UpdateBanner: View {
    @EnvironmentObject var updater: UpdateChecker
    var compact = false

    var body: some View {
        if let r = updater.available {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.cyan)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L("Update available")).font(.caption.weight(.semibold))
                        Text(L("Version %@", r.version)).font(.caption2).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                }
                Button(L("Download update")) { updater.openDownload() }
                    .buttonStyle(MiniButtonStyle(primary: true))
            }
            .padding(compact ? 8 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cyan.opacity(0.12)))
        }
    }
}
