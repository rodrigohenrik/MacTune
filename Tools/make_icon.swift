import AppKit

// Gera um iconset simples (quadrado arredondado com gradiente e simbolo).
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(_ px: Int) -> Data? {
    let size = NSSize(width: px, height: px)
    let img = NSImage(size: size)
    img.lockFocus()
    let p = CGFloat(px)
    let rect = NSRect(origin: .zero, size: size).insetBy(dx: p * 0.06, dy: p * 0.06)
    let path = NSBezierPath(roundedRect: rect, xRadius: p * 0.22, yRadius: p * 0.22)
    let top = NSColor(calibratedRed: 0.10, green: 0.45, blue: 0.95, alpha: 1)
    let bottom = NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.75, alpha: 1)
    NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -60)

    if let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: p * 0.5, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if let s = sym.withSymbolConfiguration(cfg) {
            let w = s.size.width, h = s.size.height
            s.draw(in: NSRect(x: (p - w) / 2, y: (p - h) / 2, width: w, height: h))
        }
    }
    img.unlockFocus()
    guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    if let data = render(px) {
        try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
    }
}
