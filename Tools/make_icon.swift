// Renders the DockDock app icon: two glass docks – a floating one above the main one – on a deep
// gradient squircle. The main dock's middle icon is magnified, like hovering in DockDock.
// Usage: swift Tools/make_icon.swift out.png
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon1024.png"
let S = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)   // Apple's icon grid: 824 pt body

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

/// Superellipse ("squircle") like macOS icons, exponent 5.
func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = cx + a * (ct < 0 ? -1 : 1) * pow(abs(ct), 2 / n)
        let y = cy + b * (st < 0 ? -1 : 1) * pow(abs(st), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func linear(_ colors: [CGColor], _ locs: [CGFloat], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func radial(_ color: CGColor, at p: CGPoint, radius: CGFloat) {
    let clear = color.copy(alpha: 0)!
    let g = CGGradient(colorsSpace: space, colors: [color, clear] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
}

// MARK: Body

let bodyPath = squircle(body)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: c(0x000000, 0.35))
ctx.addPath(bodyPath); ctx.setFillColor(c(0x1A1240)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
linear([c(0x3A1C8C), c(0x1B1250), c(0x0B0B24)], [0, 0.55, 1],
       from: CGPoint(x: body.minX, y: body.maxY), to: CGPoint(x: body.maxX, y: body.minY))
radial(c(0xFF3D8B, 0.55), at: CGPoint(x: 300, y: 170), radius: 560)
radial(c(0x26D0FF, 0.42), at: CGPoint(x: 900, y: 880), radius: 560)
radial(c(0x8B5CFF, 0.38), at: CGPoint(x: 512, y: 620), radius: 420)
// Soft top sheen
linear([c(0xFFFFFF, 0.16), c(0xFFFFFF, 0)], [0, 1],
       from: CGPoint(x: 512, y: body.maxY), to: CGPoint(x: 512, y: body.maxY - 300))
ctx.restoreGState()

// Thin inner rim
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.addPath(bodyPath); ctx.setStrokeColor(c(0xFFFFFF, 0.14)); ctx.setLineWidth(4); ctx.strokePath()
ctx.restoreGState()

// MARK: Docks

struct Tile { var size: CGFloat; var top: UInt32; var bottom: UInt32; var symbol: String?; var running: Bool }

func glassBar(_ r: CGRect, radius: CGFloat) {
    let path = rounded(r, radius)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: c(0x05030F, 0.55))
    ctx.addPath(path); ctx.setFillColor(c(0x2A2160, 0.55)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    linear([c(0xFFFFFF, 0.30), c(0xFFFFFF, 0.10), c(0xFFFFFF, 0.06)], [0, 0.5, 1],
           from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
    ctx.restoreGState()
    ctx.addPath(rounded(r.insetBy(dx: 1.5, dy: 1.5), radius - 1.5))
    ctx.setStrokeColor(c(0xFFFFFF, 0.42)); ctx.setLineWidth(3); ctx.strokePath()
}

func drawSymbol(_ name: String, in r: CGRect, weight: NSFont.Weight) {
    let cfg = NSImage.SymbolConfiguration(pointSize: r.height * 0.5, weight: weight)
        .applying(.init(paletteColors: [.white]))
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
    let s = img.size
    let k = min(r.width * 0.56 / s.width, r.height * 0.56 / s.height)
    let w = s.width * k, h = s.height * k
    let dst = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    var rect = NSRect(origin: .zero, size: s)
    guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: c(0x000000, 0.25))
    ctx.draw(cg, in: dst)
    ctx.restoreGState()
}

func drawLetter(_ text: String, in r: CGRect) {
    let font = NSFont.systemFont(ofSize: r.height * 0.62, weight: .black)
    let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: font.pointSize) } ?? font
    let attr = NSAttributedString(string: text, attributes: [.font: rounded, .foregroundColor: NSColor.white])
    let line = CTLineCreateWithAttributedString(attr)
    let b = CTLineGetImageBounds(line, ctx)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: c(0x5A0A2E, 0.45))
    ctx.textPosition = CGPoint(x: r.midX - b.width / 2 - b.minX, y: r.midY - b.height / 2 - b.minY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func drawTile(_ t: Tile, at origin: CGPoint, letter: String? = nil, glow: Bool = false) {
    let r = CGRect(origin: origin, size: CGSize(width: t.size, height: t.size))
    let radius = t.size * 0.27
    let path = rounded(r, radius)
    if glow {
        ctx.saveGState()
        radial(c(t.top, 0.55), at: CGPoint(x: r.midX, y: r.midY), radius: t.size * 0.95)
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -t.size * 0.06), blur: t.size * 0.16, color: c(0x05030F, 0.5))
    ctx.addPath(path); ctx.setFillColor(c(t.bottom)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    linear([c(t.top), c(t.bottom)], [0, 1], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
    // Glossy top half
    linear([c(0xFFFFFF, 0.32), c(0xFFFFFF, 0)], [0, 1], from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.midY))
    ctx.restoreGState()
    ctx.addPath(rounded(r.insetBy(dx: 1.2, dy: 1.2), radius - 1.2))
    ctx.setStrokeColor(c(0xFFFFFF, 0.35)); ctx.setLineWidth(2.4); ctx.strokePath()
    if let letter { drawLetter(letter, in: r) } else if let s = t.symbol { drawSymbol(s, in: r, weight: .bold) }
}

func dock(tiles: [Tile], baseY: CGFloat, centerX: CGFloat, spacing: CGFloat, pad: CGFloat, barHeight: CGFloat,
          rest: CGFloat, letterIndex: Int? = nil) {
    let width = tiles.reduce(0) { $0 + $1.size } + spacing * CGFloat(tiles.count - 1)
    // The bar keeps its resting width (like DockDock: it grows around a fixed centre while magnifying).
    let restWidth = rest * CGFloat(tiles.count) + spacing * CGFloat(tiles.count - 1) + pad * 2
    let barW = max(restWidth, width + pad * 2)
    let bar = CGRect(x: centerX - barW / 2, y: baseY - pad * 0.8, width: barW, height: barHeight)
    glassBar(bar, radius: barHeight * 0.34)
    var x = centerX - width / 2
    let tileBase = baseY + pad * 0.15
    for (i, t) in tiles.enumerated() {
        drawTile(t, at: CGPoint(x: x, y: tileBase), letter: i == letterIndex ? "D" : nil, glow: i == letterIndex)
        if t.running {
            let d: CGFloat = max(8, rest * 0.1)
            ctx.addEllipse(in: CGRect(x: x + t.size / 2 - d / 2, y: bar.minY + pad * 0.28, width: d, height: d))
            ctx.setFillColor(c(0xFFFFFF, 0.9)); ctx.fillPath()
        }
        x += t.size + spacing
    }
}

ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()

// Floating dock (upper, smaller)
dock(tiles: [
    Tile(size: 84, top: 0x5EF2C2, bottom: 0x10A37F, symbol: "leaf.fill", running: false),
    Tile(size: 84, top: 0xFFD36E, bottom: 0xFF8A1F, symbol: "sun.max.fill", running: true),
    Tile(size: 84, top: 0x7FB8FF, bottom: 0x3A5BFF, symbol: "cloud.fill", running: false),
    Tile(size: 84, top: 0xC79BFF, bottom: 0x7A3CFF, symbol: "moon.stars.fill", running: true),
], baseY: 590, centerX: 512, spacing: 20, pad: 26, barHeight: 128, rest: 84)

// Main dock (lower, magnified in the middle)
dock(tiles: [
    Tile(size: 92, top: 0x6FE3FF, bottom: 0x1E7BFF, symbol: "message.fill", running: true),
    Tile(size: 118, top: 0xB18CFF, bottom: 0x6A2CFF, symbol: "music.note", running: false),
    Tile(size: 160, top: 0xFF7AB6, bottom: 0xFF4B2B, symbol: nil, running: true),
    Tile(size: 118, top: 0xFFE07A, bottom: 0xFF9F1C, symbol: "bolt.fill", running: false),
    Tile(size: 92, top: 0x7CF0A8, bottom: 0x14B86A, symbol: "checkmark", running: true),
], baseY: 252, centerX: 512, spacing: 18, pad: 28, barHeight: 136, rest: 92, letterIndex: 2)

ctx.restoreGState()

// MARK: Write

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
