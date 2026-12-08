import SwiftUI
import Charts
import AppKit

// MARK: - Dark theme

enum Theme {
    static let bg = Color(red: 0.043, green: 0.055, blue: 0.078)
    static let sidebar = Color(red: 0.060, green: 0.072, blue: 0.098)
    static let card = Color(red: 0.086, green: 0.102, blue: 0.140)
    static let cardHi = Color(red: 0.110, green: 0.130, blue: 0.178)
    static let border = Color.white.opacity(0.07)
    static let text = Color(red: 0.90, green: 0.92, blue: 0.95)
    static let dim = Color(red: 0.55, green: 0.60, blue: 0.69)
    static let cyan = Color(red: 0.24, green: 0.84, blue: 0.96)
    static let violet = Color(red: 0.55, green: 0.49, blue: 1.00)
    static let green = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let amber = Color(red: 0.98, green: 0.75, blue: 0.14)
    static let red = Color(red: 0.97, green: 0.44, blue: 0.44)

    static func level(_ pct: Double) -> Color {
        pct < 60 ? green : (pct < 85 ? amber : red)
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

struct PageHeader: View {
    let title: String
    var subtitle: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CardTitle: View {
    let title: String
    var value: String = ""
    var color: Color = Theme.text
    var legend: [(String, Color)] = []
    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim)
            if !legend.isEmpty { Legend(items: legend).padding(.leading, 6) }
            Spacer()
            if !value.isEmpty {
                Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(color)
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.cyan
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(color.opacity(configuration.isPressed ? 0.7 : 1)))
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.07)))
            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
    }
}

// MARK: - Ring gauge

struct RingGauge: View {
    let value: Double
    let title: String
    let subtitle: String
    var color: Color = Theme.cyan
    var size: CGFloat = 104

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(value, 0), 100) / 100))
                    .stroke(AngularGradient(colors: [color.opacity(0.45), color], center: .center),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(value))%")
                    .font(.system(size: size * 0.23, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
            }
            .frame(width: size, height: size)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            Text(subtitle).font(.caption).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Charts

struct SeriesData: Identifiable {
    let id: String
    let color: Color
    let points: [ChartPoint]
}

struct MultiChart: View {
    let series: [SeriesData]
    var yMax: Double? = nil
    var yFormat: (Double) -> String = { String(format: "%.0f", $0) }
    var dayLabels = false
    var height: CGFloat? = nil

    private var autoMax: Double {
        let m = series.flatMap { $0.points }.map { $0.v }.max() ?? 1
        return max(m * 1.25, 1)
    }

    var body: some View {
        Chart {
            ForEach(series) { s in
                ForEach(s.points) { p in
                    AreaMark(x: .value("Tempo", p.t), y: .value("Valor", p.v),
                             series: .value("Serie", s.id), stacking: .unstacked)
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [s.color.opacity(0.28), s.color.opacity(0.0)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Tempo", p.t), y: .value("Valor", p.v),
                             series: .value("Serie", s.id))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(s.color)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }
        }
        .chartYScale(domain: 0...(yMax ?? autoMax))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    Text(yFormat(value.as(Double.self) ?? 0)).font(.caption2).foregroundStyle(Theme.dim)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                if dayLabels {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Theme.dim)
                } else {
                    AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(Theme.dim)
                }
            }
        }
        .frame(minHeight: height ?? 50, maxHeight: height ?? .infinity)
    }
}

struct SeriesChart: View {
    let points: [ChartPoint]
    var color: Color = Theme.cyan
    var yMax: Double? = nil
    var yFormat: (Double) -> String = { String(format: "%.0f", $0) }
    var dayLabels = false
    var height: CGFloat? = nil

    var body: some View {
        MultiChart(series: [SeriesData(id: "v", color: color, points: points)],
                   yMax: yMax, yFormat: yFormat, dayLabels: dayLabels, height: height)
    }
}

struct Legend: View {
    let items: [(String, Color)]
    var body: some View {
        HStack(spacing: 14) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Circle().fill(items[i].1).frame(width: 8, height: 8)
                    Text(items[i].0).font(.caption).foregroundStyle(Theme.dim)
                }
            }
        }
    }
}

struct RangePicker: View {
    @Binding var range: HistRange
    var body: some View {
        Picker("", selection: $range) {
            ForEach(HistRange.allCases) { r in Text(L(r.rawValue)).tag(r) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 260)
    }
}

// MARK: - Formatting

extension Fmt {
    static func rate(_ bytesPerSec: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(bytesPerSec, 0)), countStyle: .file) + "/s"
    }

    static func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }
}

// MARK: - Scroll with hint

struct ScrollMetrics: PreferenceKey {
    struct Value: Equatable {
        var height: CGFloat = 0
        var minY: CGFloat = 0
    }
    static var defaultValue = Value()
    static func reduce(value: inout Value, nextValue: () -> Value) { value = nextValue() }
}

/// ScrollView that shows a "Scroll for more" hint when there is content below the visible area.
struct ScrollPage<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var contentH: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var viewH: CGFloat = 0

    private var hasMore: Bool { contentH - (offset + viewH) > 24 }

    var body: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        content
                        Color.clear.frame(height: 1).id("page-bottom")
                    }
                    .background(
                        GeometryReader { g in
                            Color.clear.preference(key: ScrollMetrics.self,
                                                   value: ScrollMetrics.Value(height: g.size.height,
                                                                              minY: g.frame(in: .named("scrollpage")).minY))
                        }
                    )
                }
                .scrollIndicators(.visible)
                .coordinateSpace(name: "scrollpage")
                .onPreferenceChange(ScrollMetrics.self) { v in
                    contentH = v.height
                    offset = -v.minY
                }
                .overlay(alignment: .bottom) {
                    if hasMore {
                        ZStack(alignment: .bottom) {
                            LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg.opacity(0.95)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: 90)
                                .allowsHitTesting(false)
                            Button {
                                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo("page-bottom", anchor: .bottom) }
                            } label: {
                                Label(L("Scroll for more"), systemImage: "chevron.down")
                            }
                            .buttonStyle(GhostButtonStyle())
                            .padding(.bottom, 14)
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: hasMore)
            }
            .onAppear { viewH = outer.size.height }
            .onChange(of: outer.size.height) { viewH = $0 }
        }
    }
}

// MARK: - Clock

enum AppLang {
    /// Language in use (set when the app opens: system or the user's choice).
    static var code: String { Bundle.main.preferredLocalizations.first ?? "en" }
    static var isPT: Bool { code.hasPrefix("pt") }
    static var isES: Bool { code.hasPrefix("es") }
}

enum DateText {
    private static let months = ["Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez"]

    private static func formatter(_ pattern: String, _ locale: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.dateFormat = pattern
        f.timeZone = TimeZone.autoupdatingCurrent
        return f
    }

    private static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// pt: "Quinta-feira, 3/Dez/26". en: "Thursday, 3/Dec/26".
    static func short(_ d: Date) -> String {
        if AppLang.isES { return cap(formatter("EEEE, d/MMM/yy", "es_ES").string(from: d).replacingOccurrences(of: ".", with: "")) }
        guard AppLang.isPT else { return formatter("EEEE, d/MMM/yy", "en_US").string(from: d) }
        let c = Calendar.autoupdatingCurrent.dateComponents([.day, .month, .year], from: d)
        let w = cap(formatter("EEEE", "pt_BR").string(from: d))
        return "\(w), \(c.day ?? 1)/\(months[((c.month ?? 1) - 1) % 12])/\(String(format: "%02d", (c.year ?? 2026) % 100))"
    }

    /// pt: "Quinta-feira, 3 de Dezembro de 2026". en: "Thursday, December 3, 2026".
    static func long(_ d: Date) -> String {
        if AppLang.isES { return cap(formatter("EEEE, d 'de' MMMM 'de' yyyy", "es_ES").string(from: d)) }
        guard AppLang.isPT else { return formatter("EEEE, MMMM d, yyyy", "en_US").string(from: d) }
        let c = Calendar.autoupdatingCurrent.dateComponents([.day, .year], from: d)
        let wd = cap(formatter("EEEE", "pt_BR").string(from: d))
        let mo = cap(formatter("MMMM", "pt_BR").string(from: d))
        return "\(wd), \(c.day ?? 1) de \(mo) de \(c.year ?? 2026)"
    }
}

struct MiniButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(primary ? Color.black.opacity(0.85) : Theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Capsule().fill(primary ? Theme.cyan.opacity(configuration.isPressed ? 0.7 : 1)
                                                : Color.white.opacity(configuration.isPressed ? 0.14 : 0.07)))
            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
    }
}

enum AppInfo {
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }
}

struct AppLogo: View {
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [Theme.cyan, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "sparkles").font(.system(size: size * 0.5)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct ClockCard: View {
    var compact = false
    var longDate = false

    /// autoupdatingCurrent follows system timezone changes (travel, automatic adjustment) without restarting the app.
    private static func currentZone() -> TimeZone { TimeZone.autoupdatingCurrent }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let tz = Self.currentZone()
            VStack(alignment: .leading, spacing: 2) {
                Text(ctx.date.formatted(Date.FormatStyle(timeZone: tz).hour().minute().second()))
                    .font(.system(size: compact ? 22 : 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                Text(longDate ? DateText.long(ctx.date) : DateText.short(ctx.date))
                    .font(.caption)
                    .foregroundStyle(Theme.dim)
                Text("\(tz.identifier) (\(tz.abbreviation() ?? ""))")
                    .font(.caption2)
                    .foregroundStyle(Theme.dim.opacity(0.8))
            }
        }
    }
}

// MARK: - Window

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(Theme.bg)
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
