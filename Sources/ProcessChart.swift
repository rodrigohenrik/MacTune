import SwiftUI
import AppKit

// MARK: - Treemap layout (squarified)

enum Treemap {
    /// Splits `rect` into one rectangle per value, with areas proportional to the values.
    /// Values must be sorted in descending order for the best aspect ratios.
    static func layout(_ vals: [Double], in rect: CGRect) -> [CGRect] {
        var rects = [CGRect](repeating: .zero, count: vals.count)
        let total = vals.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return rects }
        let scale = Double(rect.width * rect.height) / total
        let areas = vals.map { $0 * scale }
        var r = rect
        var i = 0

        func worst(_ slice: ArraySlice<Double>, _ sum: Double, _ side: Double) -> Double {
            guard let mx = slice.max(), let mn = slice.min(), mn > 0, side > 0 else { return .infinity }
            return max(side * side * mx / (sum * sum), sum * sum / (side * side * mn))
        }

        while i < areas.count {
            let side = Double(min(r.width, r.height))
            var j = i + 1
            var rowSum = areas[i]
            var best = worst(areas[i...i], rowSum, side)
            while j < areas.count {
                let s = rowSum + areas[j]
                let w = worst(areas[i...j], s, side)
                if w <= best { rowSum = s; best = w; j += 1 } else { break }
            }
            if r.width >= r.height {
                let w = CGFloat(rowSum / Double(r.height))
                var y = r.minY
                for k in i..<j {
                    let h = CGFloat(areas[k] / Double(w))
                    rects[k] = CGRect(x: r.minX, y: y, width: w, height: h)
                    y += h
                }
                r = CGRect(x: r.minX + w, y: r.minY, width: max(0, r.width - w), height: r.height)
            } else {
                let h = CGFloat(rowSum / Double(r.width))
                var x = r.minX
                for k in i..<j {
                    let w = CGFloat(areas[k] / Double(h))
                    rects[k] = CGRect(x: x, y: r.minY, width: w, height: h)
                    x += w
                }
                r = CGRect(x: r.minX, y: r.minY + h, width: r.width, height: max(0, r.height - h))
            }
            i = j
        }
        return rects
    }
}

// MARK: - Process chart

struct ProcessTile: Identifiable {
    let id: String
    let name: String
    let mb: Int
    let count: Int
    let appPath: String?
    let isOthers: Bool
}

enum ProcessPalette {
    static let colors: [Color] = [
        Theme.cyan, Theme.violet, Theme.green, Theme.amber,
        Color(red: 0.38, green: 0.65, blue: 0.98), Color(red: 0.96, green: 0.45, blue: 0.71),
        Color(red: 0.99, green: 0.60, blue: 0.35), Color(red: 0.45, green: 0.85, blue: 0.85)
    ]
    static func color(_ i: Int) -> Color { colors[i % colors.count] }
}

func processSizeText(_ mb: Int) -> String { mb >= 1024 ? String(format: "%.1f GB", Double(mb) / 1024) : "\(mb) MB" }

func appIcon(_ path: String?) -> NSImage? {
    guard let p = path else { return nil }
    return NSWorkspace.shared.icon(forFile: p)
}

struct ProcessTreemap: View {
    let tiles: [ProcessTile]
    let total: Int
    @Binding var selection: String?
    @State private var hover: String?

    var body: some View {
        GeometryReader { geo in
            let rects = Treemap.layout(tiles.map { Double(max($0.mb, 1)) }, in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { idx, t in
                    let r = rects[idx].insetBy(dx: 2, dy: 2)
                    if r.width > 4 && r.height > 4 {
                        tile(t, idx, r)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ t: ProcessTile, _ idx: Int, _ r: CGRect) -> some View {
        let base = t.isOthers ? Theme.dim : ProcessPalette.color(idx)
        let selected = selection == t.id
        let hovered = hover == t.id
        let share = total > 0 ? Double(t.mb) / Double(total) * 100 : 0
        Button { selection = (selection == t.id) ? nil : t.id } label: {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [base.opacity(hovered || selected ? 0.50 : 0.36), base.opacity(hovered || selected ? 0.24 : 0.14)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? Color.white.opacity(0.9) : base.opacity(0.55), lineWidth: selected ? 2 : 1)
            if r.width > 70 && r.height > 46 {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let img = appIcon(t.appPath) {
                            Image(nsImage: img).resizable().frame(width: r.width > 120 ? 22 : 16, height: r.width > 120 ? 22 : 16)
                        } else if !t.isOthers {
                            Image(systemName: "gearshape.2").foregroundStyle(base)
                        }
                        Text(t.name).font(.system(size: r.width > 120 ? 13 : 11, weight: .semibold)).lineLimit(1)
                    }
                    if r.height > 62 {
                        Text(processSizeText(t.mb)).font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
                        if r.height > 84 {
                            Text(String(format: "%.0f%%", share)).font(.caption2).foregroundStyle(Theme.text.opacity(0.7))
                        }
                    }
                }
                .foregroundStyle(Theme.text)
                .padding(8)
            } else if r.width > 30 && r.height > 30, let img = appIcon(t.appPath) {
                Image(nsImage: img).resizable().frame(width: 18, height: 18).padding(6)
            }
        }
        .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? t.id : (hover == t.id ? nil : hover) }
        .help("\(t.name): \(processSizeText(t.mb))")
    }
}

/// Stacked bar with the share of the biggest apps in the total.
struct ProcessShareBar: View {
    let tiles: [ProcessTile]
    let total: Int

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { idx, t in
                    let w = total > 0 ? geo.size.width * CGFloat(t.mb) / CGFloat(total) : 0
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(t.isOthers ? Theme.dim.opacity(0.5) : ProcessPalette.color(idx))
                        .frame(width: max(w - 2, 0))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 10)
    }
}
