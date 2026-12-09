// Renders the DockDock app icon: two docks, one in front of the other ("Dock" + "Dock"), each a slim
// rounded bar with four rounded-square tiles. Flat shapes, three colours, one soft shadow per layer.
// Usage: swift Tools/make_icon.swift out.png [A|B]
//   A = deep blue base (shipped), B = warm light base (alternative, see docs/images/icon-alt-b.png).
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon1024.png"
let variant = CommandLine.arguments.count > 2 ? CommandLine.arguments[2].uppercased() : "A"
let S = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)   // Apple's icon grid: 824 pt body, 100 pt margin

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Three colours per variant: the base, the front dock, and one accent blue shared by every tile. The back
// dock is a half-step off the base, so it recedes and only the front dock carries full contrast.
struct Palette { var base, front, frontTile, back, backTile: UInt32 }
let palette = variant == "B"
    ? Palette(base: 0xF1ECE2, front: 0x1E3A8A, frontTile: 0x7F9AE0, back: 0xE0D9CA, backTile: 0x7F9AE0)
    : Palette(base: 0x1B3A8C, front: 0xF5F1E8, frontTile: 0x5273CB, back: 0x3254AD, backTile: 0x5273CB)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

/// macOS-style continuous-corner squircle: straight edges, and each corner is a quarter superellipse
/// (exponent 3) spanning 1.53 x the nominal radius (r = 22.4 % of the width, as in Apple's icon grid) instead
/// of a circular arc. The curve leaves the edge with zero curvature, which is the "smooth" Big Sur corner;
/// a whole-shape superellipse looks pillowy because it never has a straight edge.
func squircle(_ r: CGRect, radius: CGFloat = 184.6, n: CGFloat = 3) -> CGPath {
    let L = radius * 1.528
    let p = CGMutablePath()
    // Corner centres are inset by L from each corner; quarter curves in angle order, anticlockwise.
    let cs: [(CGFloat, CGFloat, CGFloat)] = [   // centre x, centre y, start angle
        (r.maxX - L, r.maxY - L, 0), (r.minX + L, r.maxY - L, .pi / 2),
        (r.minX + L, r.minY + L, .pi), (r.maxX - L, r.minY + L, 3 * .pi / 2)]
    var first = true
    for (cx, cy, a0) in cs {
        for i in 0...90 {
            let t = a0 + CGFloat(i) / 90 * .pi / 2
            let ct = cos(t), st = sin(t)
            let pt = CGPoint(x: cx + L * pow(abs(ct), 2 / n) * (ct < 0 ? -1 : 1),
                             y: cy + L * pow(abs(st), 2 / n) * (st < 0 ? -1 : 1))
            if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }   // joins corners with straight edges
        }
    }
    p.closeSubpath()
    return p
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// MARK: Base

let bodyPath = squircle(body)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: c(0x000000, 0.30))
ctx.addPath(bodyPath); ctx.setFillColor(c(palette.base)); ctx.fillPath()
ctx.restoreGState()

// MARK: Docks
//
// One rule set for both bars, scaled by `k`:
//   four tiles of 96k, gap between tiles = 36k, padding around the tiles = 44k  (bar height = tile + 2 * padding)
//   tile radius = 0.29 * tile; bar radius = tile radius + padding  (concentric corners: the gap between a
//   tile and the bar edge looks the same all the way round)
// The back bar is the front bar at 72 %, centred, sitting higher and tucked behind it.

struct Dock { var rect: CGRect; var tile: CGFloat; var gap: CGFloat; var pad: CGFloat }

func dock(width k: CGFloat, centreX: CGFloat, bottom: CGFloat) -> Dock {
    let tile = 96 * k, gap = 36 * k, pad = 44 * k
    let w = 4 * tile + 3 * gap + 2 * pad
    return Dock(rect: CGRect(x: centreX - w / 2, y: bottom, width: w, height: tile + 2 * pad),
                tile: tile, gap: gap, pad: pad)
}

func draw(_ d: Dock, bar: UInt32, tiles: UInt32, shadow: CGFloat) {
    let tileRadius = d.tile * 0.29
    ctx.saveGState()
    if shadow > 0 { ctx.setShadow(offset: CGSize(width: 0, height: -shadow * 0.5), blur: shadow, color: c(0x000000, 0.28)) }
    ctx.addPath(rounded(d.rect, tileRadius + d.pad)); ctx.setFillColor(c(bar)); ctx.fillPath()
    ctx.restoreGState()
    var x = d.rect.minX + d.pad
    for _ in 0..<4 {
        ctx.addPath(rounded(CGRect(x: x, y: d.rect.minY + d.pad, width: d.tile, height: d.tile), tileRadius))
        ctx.setFillColor(c(tiles)); ctx.fillPath()
        x += d.tile + d.gap
    }
}

ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()

// Stack: front bar 184 pt high, back bar 132 pt, overlapping by 10 pt (less than the back bar's 32 pt padding,
// so its tiles are never cut). The whole group sits ~8 pt above true centre, which looks centred.
let front = dock(width: 1, centreX: 512, bottom: 372)
let back = dock(width: 0.72, centreX: 512, bottom: front.rect.maxY - 10)
draw(back, bar: palette.back, tiles: palette.backTile, shadow: 0)
draw(front, bar: palette.front, tiles: palette.frontTile, shadow: 28)

ctx.restoreGState()

// MARK: Write

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
