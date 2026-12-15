import AppKit

// MARK: - Where a dock goes (pure geometry)
//
// Everything that turns a dock's settings, its items and a display's frames into a panel frame and a `DockGeometry`
// lives here, apart from any `NSScreen`, so the self-test can run it over made-up displays (notch, mixed positions,
// tiny and huge screens) and every edge, alignment and item count. `DockController.relayout` only looks up the screen.

struct DockPlan {
    var entries: [DockEntry]
    var geo: DockGeometry
    /// The panel, in screen coordinates.
    var frame: NSRect
}

enum DockLayout {
    /// Icons never shrink below this to fit a crowded bar; past it the bar is cut off at its far end.
    static let minIcon: CGFloat = 8
    /// Room kept free along the edge (12 pt on each side), on top of what the wave needs to grow into.
    static let edgeMargin: CGFloat = 24

    static func pad(_ size: CGFloat) -> CGFloat { max(6, (size * 0.14).rounded()) }

    /// Spacing between items: the dock's own setting, scaled down with the icons when they had to shrink to fit.
    static func spacing(_ d: DockConfig, size: CGFloat) -> CGFloat {
        CGFloat(d.spacing) * min(1, size / max(1, CGFloat(d.iconSize)))
    }

    /// Room kept free on each side of a widget (see `WidgetSpacing`), scaled down with the icons like the spacing.
    static func widgetMargin(_ d: DockConfig, size: CGFloat) -> CGFloat {
        d.widgetSpacing.margin(spacing: spacing(d, size: size), size: size)
    }

    /// How much bigger the icon under the pointer gets (1 = not at all).
    static func magRatio(_ d: DockConfig) -> CGFloat {
        d.effectiveHoverEffect == .none ? 1 : max(1, CGFloat(d.magnifiedSize / max(1, d.iconSize)))
    }

    /// The largest icon size (at most the dock's setting) at which the bar, plus the room the wave needs to grow into,
    /// fits in `room` points along the edge. Nothing grows or shrinks for a bar that already fits.
    static func fit(dock d: DockConfig, profile: Profile, running: [NSRunningApplication], room: CGFloat)
        -> (size: CGFloat, entries: [DockEntry]) {
        let icon = max(1, CGFloat(d.iconSize))
        let effect = d.effectiveHoverEffect
        let ratio = magRatio(d)
        let wave = CGFloat(min(6, max(1, d.waveWidth)))
        func entries(_ s: CGFloat) -> [DockEntry] { buildEntries(dock: d, profile: profile, running: running, size: s) }
        func length(_ es: [DockEntry], _ s: CGFloat) -> CGFloat {
            es.reduce(0) { $0 + $1.baseWidth } + spacing(d, size: s) * CGFloat(max(0, es.count - 1)) + pad(s) * 2
        }
        /// A close estimate of how much longer the bar gets while the wave is on it (the measured value follows below).
        func growth(_ es: [DockEntry], _ s: CGFloat) -> CGFloat {
            let sp = spacing(d, size: s)
            switch effect {
            case .wave:
                let magnifiable = es.filter(\.magnifies).reduce(0) { $0 + $1.baseWidth }
                return (ratio - 1) * min(magnifiable, s * (wave * s / (s + sp) + 0.5))
            case .zoom: return (ratio - 1) * s
            case .lift, .none: return 0
            }
        }
        let avail = room - edgeMargin
        func fits(_ s: CGFloat) -> Bool {
            let es = entries(s)
            return length(es, s) + growth(es, s) <= avail
        }
        var size = icon
        if !fits(icon) {
            // Largest whole size that fits (the estimate only goes up with the size, so bisecting finds it).
            var lo = minIcon, hi = floor(icon)
            if hi <= lo || !fits(lo) { size = min(lo, icon) } else {
                if fits(hi) { lo = hi } else {
                    while hi - lo > 1 {
                        let mid = floor((lo + hi) / 2)
                        if fits(mid) { lo = mid } else { hi = mid }
                    }
                }
                size = lo
            }
        }
        // The estimate is for typical bars; check the real wave and step down if it still doesn't fit.
        while size > minIcon {
            let es = entries(size)
            var g = DockGeometry()
            g.size = size; g.magSize = size * ratio; g.pad = pad(size); g.spacing = spacing(d, size: size)
            g.effect = effect; g.waveWidth = wave
            g.baseLength = length(es, size)
            g.panelSize = CGSize(width: 100_000, height: 100_000)
            if g.baseLength + maxGrowth(entries: es, g: g) <= avail { break }
            size = ceil(size) - 1
        }
        return (size, entries(size))
    }

    /// The most the bar gets longer while hovering anywhere along it (pointer swept across the whole bar).
    static func maxGrowth(entries: [DockEntry], g: DockGeometry) -> CGFloat {
        guard g.effect == .wave || g.effect == .zoom, g.magSize > g.size + 0.5, !entries.isEmpty else { return 0 }
        let n = CGFloat(max(0, entries.count - 1))
        var most: CGFloat = 0
        for x in stride(from: g.baseStart, through: g.baseStart + g.baseLength, by: max(2, g.size / 8)) {
            let lay = computeLayout(entries: entries, g: g, mag: MagState(x: x, amount: 1, inBand: true))
            let len = zip(entries, lay.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 } + g.spacing * n + g.pad * 2
            most = max(most, len - g.baseLength)
        }
        return most.rounded(.up)
    }

    /// The panel and geometry for one dock on one display. `frame` and `visible` are the display's `frame` and
    /// `visibleFrame` (the visible one is below the menu bar). `floatPos` is only used by floating docks.
    static func plan(dock d: DockConfig, profile: Profile, running: [NSRunningApplication], profileCount: Int,
                     frame: CGRect, visible vf: CGRect, floatPos: FloatPos, scale: CGFloat = 2) -> DockPlan {
        let floating = d.edge == .floating
        let vertical = d.edge.isVertical
        let effect = d.effectiveHoverEffect
        var g = DockGeometry()
        g.vertical = vertical
        g.backingScale = scale
        g.distance = floating ? 8 : CGFloat(d.distance)
        g.align = floating ? .center : d.align
        g.effect = effect
        g.waveWidth = CGFloat(min(6, max(1, d.waveWidth)))
        // Room along the edge: the screen width, or the visible height (below the menu bar) for a vertical dock.
        let mainRoom = vertical ? vf.height : frame.width
        let (size, entries) = fit(dock: d, profile: profile, running: running, room: mainRoom)
        g.size = size
        g.spacing = spacing(d, size: size)
        g.magSize = size * magRatio(d)
        g.cross = vertical ? max(size, entries.map(\.cross).max() ?? size) : 0
        g.pad = pad(size)
        let content = entries.reduce(0) { $0 + $1.baseWidth } + g.spacing * CGFloat(max(0, entries.count - 1))
        g.baseLength = content + g.pad * 2
        g.maxGrowth = maxGrowth(entries: entries, g: g)
        g.profileCount = profileCount

        // Panel length: the bar, room for it to grow while hovering, and slack for the hover labels.
        let extra = max((g.magSize - g.size) * 3.2 + 140, g.maxGrowth + 32)
        let length = min(mainRoom, (g.baseLength + extra).rounded())
        // Across the bar: the bar, room for magnified/lifted icons, then the hover labels (beside the icons in
        // a vertical dock) and the profile strip (above or below the bar in a vertical dock).
        let depth = vertical
            ? (g.distance + g.barThickness + (g.magSize - g.size) + 10 + (d.showLabels ? 260 : (profileCount > 1 ? 150 : 24))).rounded()
            : (g.distance + g.barThickness + (g.magSize - g.size) + g.labelSpace + g.stripHeight + 10).rounded()
        g.panelSize = vertical ? CGSize(width: depth, height: length) : CGSize(width: length, height: depth)

        let newFrame: NSRect
        if floating {
            newFrame = placeFloating(&g, at: floatPos, frame: frame, visible: vf)
        } else {
            // Along the edge: aligned within the screen width, or within the visible height for a vertical dock.
            let lo = vertical ? vf.minY : frame.minX, hi = vertical ? vf.maxY : frame.maxX
            let start: CGFloat   // panel origin along the main axis, in screen coordinates
            // A bar longer than the panel (more items than fit even at the smallest size) starts at the panel's
            // start and is cut off at the far end, instead of losing both ends.
            let slack = max(0, length - g.baseLength)
            switch d.align {
            case .center:
                start = (lo + hi) / 2 - length / 2
                g.baseStart = (slack / 2).rounded()
            case .leading:
                // Left end of a horizontal dock, top end of a vertical one (main-axis positions run downwards there).
                start = vertical ? hi - length : lo
                g.baseStart = min(8, slack)
            case .trailing:
                start = vertical ? lo : hi - length
                g.baseStart = max(0, (length - g.baseLength - 8).rounded())
            }
            switch d.edge {
            case .bottom, .floating: newFrame = NSRect(x: start, y: frame.minY, width: length, height: depth).integral
            case .top: newFrame = NSRect(x: start, y: vf.maxY - depth, width: length, height: depth).integral
            case .left: newFrame = NSRect(x: frame.minX, y: start, width: depth, height: length).integral
            case .right: newFrame = NSRect(x: frame.maxX - depth, y: start, width: depth, height: length).integral
            }
        }
        return DockPlan(entries: entries, geo: g, frame: newFrame)
    }

    /// Positions the panel so the bar sits at `pos` (fractions of the visible frame), kept fully on screen
    /// with room above for magnified icons. Sets `g.baseStart` and returns the panel frame.
    static func placeFloating(_ g: inout DockGeometry, at pos: FloatPos, frame: CGRect, visible vf: CGRect) -> NSRect {
        let m: CGFloat = 4
        let width = g.panelSize.width, height = g.panelSize.height
        var barLeft = vf.minX + CGFloat(pos.x) * vf.width - g.baseLength / 2
        barLeft = g.baseLength > vf.width - m * 2 ? vf.minX + m : min(max(barLeft, vf.minX + m), vf.maxX - m - g.baseLength)
        var barBottom = vf.minY + CGFloat(pos.y) * vf.height
        barBottom = min(max(barBottom, vf.minY + m), max(vf.minY + m, vf.maxY - m - g.barThickness - (g.magSize - g.size)))
        let panelX = min(max(barLeft - (width - g.baseLength) / 2, frame.minX), frame.maxX - width)
        g.baseStart = (barLeft - panelX).rounded()
        return NSRect(x: panelX, y: barBottom - g.distance, width: width, height: height).integral
    }
}

// MARK: - Display lookup (pure)

/// What the lookup needs to know about a connected display (index 0 is the main one, with the menu bar).
struct DisplayInfo: Equatable {
    var uuid: String?
    var builtin: Bool
}

extension Displays {
    /// The part of a display docks may use: the visible frame (below the menu bar), and also below a notch's safe-area
    /// inset, which is still there when the menu bar hides itself or in full screen.
    static func usable(frame: CGRect, visible vf: CGRect, safeTop: CGFloat) -> CGRect {
        let top = min(vf.maxY, frame.maxY - max(0, safeTop))
        return CGRect(x: vf.minX, y: vf.minY, width: vf.width, height: max(0, top - vf.minY))
    }

    static func usableFrame(_ s: NSScreen) -> CGRect {
        usable(frame: s.frame, visible: s.visibleFrame, safeTop: s.safeAreaInsets.top)
    }

    /// The index of the display a dock lives on, nil when the one it chose is not connected. `pointer` is the index
    /// of the display under the pointer.
    static func index(mode: ScreenMode, screenID: String?, in displays: [DisplayInfo], pointer: Int? = nil) -> Int? {
        guard !displays.isEmpty else { return nil }
        switch mode {
        case .main: return 0
        case .builtin: return displays.firstIndex { $0.builtin } ?? 0
        case .pointer: return pointer ?? 0
        case .specific: return screenID.flatMap { id in displays.firstIndex { $0.uuid == id } }
        }
    }

    /// The display a dock is drawn on: its own, or - when that one is unplugged and no other enabled dock has a display
    /// left - the main display, so the Mac never ends up without a dock. A dock that falls back goes home again as soon
    /// as its display is back. `docks` are all docks in settings order.
    static func effectiveIndex(for d: DockConfig, docks: [DockConfig], in displays: [DisplayInfo], pointer: Int? = nil) -> Int? {
        if let i = index(mode: d.screenMode, screenID: d.screenID, in: displays, pointer: pointer) { return i }
        guard !displays.isEmpty else { return nil }
        let live = docks.filter(\.enabled).filter { index(mode: $0.screenMode, screenID: $0.screenID, in: displays, pointer: pointer) != nil }
        guard live.isEmpty, let first = docks.first(where: \.enabled), first.id == d.id else { return nil }
        return 0
    }
}
