import AppKit

/// Self-test checks for dock geometry: where the panel and bar land for every edge, alignment, effect and item count on
/// made-up displays (a notch screen, a display with negative coordinates, tiny, portrait and ultrawide ones), how the
/// bar shrinks to fit, the hover labels at the ends of the panel, which display a dock falls back to when its own is
/// unplugged, and the small rules around the running-apps section. Called from `SelfTest.run`.
enum SelfTestGeometry {
    struct Screen {
        var name: String
        var frame: CGRect
        var visible: CGRect
    }

    static let screens: [Screen] = [
        Screen(name: "1440×900", frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 0, width: 1440, height: 876)),
        Screen(name: "notch 1728×1117", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), visible: CGRect(x: 0, y: 0, width: 1728, height: 1085)),
        Screen(name: "right-above 1920×1080", frame: CGRect(x: 1440, y: 200, width: 1920, height: 1080), visible: CGRect(x: 1440, y: 200, width: 1920, height: 1056)),
        Screen(name: "negative origin 1280×800", frame: CGRect(x: -1280, y: -100, width: 1280, height: 800), visible: CGRect(x: -1280, y: -100, width: 1280, height: 776)),
        Screen(name: "small 1024×600", frame: CGRect(x: 0, y: 0, width: 1024, height: 600), visible: CGRect(x: 0, y: 0, width: 1024, height: 576)),
        Screen(name: "portrait 1080×1920", frame: CGRect(x: 0, y: 0, width: 1080, height: 1920), visible: CGRect(x: 0, y: 0, width: 1080, height: 1896)),
        Screen(name: "ultrawide 3440×1440", frame: CGRect(x: 0, y: 0, width: 3440, height: 1440), visible: CGRect(x: 0, y: 0, width: 3440, height: 1416)),
    ]

    /// A profile with `n` items: mostly apps, with a few widgets, a folder and separators among them.
    static func profile(_ n: Int, trash: Bool = false) -> Profile {
        var items: [DockItem] = []
        for i in 0..<n {
            switch i % 11 {
            case 4: items.append(.separator)
            case 6: items.append(.widget(i % 22 == 6 ? .nowPlaying : .clock))
            case 9: items.append(.folder("/tmp/f\(i)"))
            default: items.append(.app("/Applications/App\(i).app"))
            }
        }
        if trash { items.append(.widget(.trash)) }
        return Profile(name: "t", items: items)
    }

    static func dock(edge: DockEdge, align: DockAlign, icon: Double = 50, magnified: Double? = nil, effect: HoverEffect = .wave,
                     wave: Double = 2.7, spacing: Double = 6, labels: Bool = true) -> DockConfig {
        var d = DockConfig()
        d.edge = edge; d.align = align; d.iconSize = icon; d.magnifiedSize = magnified ?? (icon * 1.52)
        d.hoverEffect = effect; d.waveWidth = wave; d.spacing = spacing; d.showLabels = labels
        d.showRunning = false
        return d
    }

    static func run(_ check: (Bool, String) -> Void) {
        layoutMatrix(check)
        profileStrip(check)
        labels(check)
        entries(check)
        fallback(check)
        edgeAndNotch(check)
        runningOrder(check)
        motion(check)
    }

    // MARK: Layout matrix

    private static func layoutMatrix(_ check: (Bool, String) -> Void) {
        let started = Date()
        var plans = 0
        var failures: [String] = []
        var worstShrink: (String, CGFloat) = ("", 1)
        func fail(_ s: String) { if failures.count < 12 { failures.append(s) } }

        let variants: [(String, (DockConfig) -> DockConfig)] = [
            ("default", { $0 }),
            ("small icons", { var d = $0; d.iconSize = 32; d.magnifiedSize = 48; d.spacing = 4; return d }),
            ("huge icons", { var d = $0; d.iconSize = 96; d.magnifiedSize = 160; d.spacing = 12; return d }),
            ("zoom", { var d = $0; d.hoverEffect = .zoom; return d }),
            ("wave ×6", { var d = $0; d.waveWidth = 6; d.magnifiedSize = 130; return d }),
            ("lift, no labels", { var d = $0; d.hoverEffect = .lift; d.showLabels = false; return d }),
            ("no magnification", { var d = $0; d.magnification = false; return d }),
        ]
        let counts = [0, 1, 2, 7, 25, 60, 100, 220]
        let edges: [DockEdge] = [.bottom, .top, .left, .right, .floating]
        let aligns: [DockAlign] = [.leading, .center, .trailing]

        for (si, scr) in screens.enumerated() {
            for edge in edges {
                for align in aligns where !(edge == .floating && align != .center) {
                    for (ci, n) in counts.enumerated() {
                        // Every variant for the middling counts, one rotating variant for the rest.
                        let rotating = (si + ci + (aligns.firstIndex(of: align) ?? 0)) % variants.count
                        let chosen = n == 7 ? Array(variants.indices) : (n == 100 ? [0, 2, 4, rotating] : [rotating])
                        for vi in chosen {
                            let d = variants[vi].1(dock(edge: edge, align: align))
                            let tag = "\(scr.name), \(edge.rawValue)/\(align.rawValue), \(n) items, \(variants[vi].0)"
                            let prof = profile(n, trash: n % 2 == 0 && n > 0)
                            let pos = FloatPos(x: [0.0, 0.5, 1.0, 0.05, 0.97][(si + ci) % 5], y: [0.0, 0.12, 1.0, 0.5][(si + ci) % 4])
                            let p = DockLayout.plan(dock: d, profile: prof, running: [], profileCount: 3,
                                                    frame: scr.frame, visible: scr.visible, floatPos: pos)
                            plans += 1
                            let g = p.geo, f = p.frame
                            let vertical = edge.isVertical
                            let room = vertical ? scr.visible.height : scr.frame.width
                            let avail = room - DockLayout.edgeMargin
                            let fitsAtMin = g.size > DockLayout.minIcon + 0.5 || (g.baseLength + g.maxGrowth <= avail + 0.5)

                            // The panel stays on the display (and below the menu bar for top and side docks).
                            if !scr.frame.insetBy(dx: -1.01, dy: -1.01).contains(f) && edge != .floating { fail("panel off the display: \(tag) \(f)") }
                            if edge == .floating && (f.minX < scr.frame.minX - 1 || f.maxX > scr.frame.maxX + 1) { fail("floating panel off the display sideways: \(tag) \(f)") }
                            if (edge == .top || vertical) && f.maxY > scr.visible.maxY + 1 { fail("panel reaches into the menu bar: \(tag) \(f)") }
                            if vertical && f.minY < scr.visible.minY - 1 { fail("side panel below the visible area: \(tag) \(f)") }
                            switch edge {
                            case .bottom: if abs(f.minY - scr.frame.minY) > 1 { fail("bottom panel not on the bottom edge: \(tag)") }
                            case .top: if abs(f.maxY - scr.visible.maxY) > 1 { fail("top panel not under the menu bar: \(tag)") }
                            case .left: if abs(f.minX - scr.frame.minX) > 1 { fail("left panel not on the left edge: \(tag)") }
                            case .right: if abs(f.maxX - scr.frame.maxX) > 1 { fail("right panel not on the right edge: \(tag)") }
                            case .floating: break
                            }
                            // Sizes: never above the setting, never below the floor, shrunk only when needed.
                            if g.size > CGFloat(d.iconSize) + 0.01 || g.size < min(DockLayout.minIcon, CGFloat(d.iconSize)) - 0.01 { fail("icon size out of range: \(tag) \(g.size)") }
                            if !fitsAtMin && n < 60 { fail("too long even at the smallest size with only \(n) items: \(tag)") }
                            if g.size < CGFloat(d.iconSize) - 0.01 {
                                let share = g.size / CGFloat(d.iconSize)
                                if share < worstShrink.1 { worstShrink = (tag, share) }
                            }
                            // Everything the bar can become while hovering lies inside the panel (unless it was cut off).
                            if fitsAtMin && !p.entries.isEmpty {
                                let panelLen = g.panelLength
                                if g.baseStart < -0.01 || g.baseStart + g.baseLength > panelLen + 0.51 { fail("resting bar outside its panel: \(tag) start \(g.baseStart) len \(g.baseLength) panel \(panelLen)") }
                                var x = g.baseStart - g.size
                                var bad: String?
                                while x <= g.baseStart + g.baseLength + g.size && bad == nil {
                                    let lay = computeLayout(entries: p.entries, g: g, mag: MagState(x: x, amount: 1, inBand: true))
                                    let w = zip(p.entries, lay.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 } + g.spacing * CGFloat(max(0, p.entries.count - 1)) + g.pad * 2
                                    if lay.left < -0.01 || lay.left + w > panelLen + 0.51 { bad = "x=\(x): left \(lay.left) width \(w) panel \(panelLen)" }
                                    x += max(3, g.size / 3)
                                }
                                if let bad { fail("magnified bar outside its panel: \(tag) \(bad)") }
                            }
                            // Floating bars sit fully on the display's visible area.
                            if edge == .floating {
                                let left = f.minX + g.baseStart
                                if g.baseLength <= scr.visible.width - 8 && (left < scr.visible.minX + 3.5 || left + g.baseLength > scr.visible.maxX - 3.5) {
                                    fail("floating bar off the visible area: \(tag) left \(left)")
                                }
                                if f.minY + g.distance < scr.visible.minY + 3.5 { fail("floating bar below the visible area: \(tag)") }
                            }
                            // Alignment.
                            if fitsAtMin && n > 0 && !p.entries.isEmpty {
                                let lo = vertical ? scr.visible.minY : scr.frame.minX, hi = vertical ? scr.visible.maxY : scr.frame.maxX
                                let start = vertical ? f.maxY - g.baseStart : f.minX + g.baseStart   // bar's first end on screen
                                let end = vertical ? f.maxY - g.baseStart - g.baseLength : f.minX + g.baseStart + g.baseLength
                                switch (edge, align) {
                                case (.floating, _): break
                                case (_, .center):
                                    let mid = (start + end) / 2
                                    if abs(mid - (lo + hi) / 2) > 1.5 { fail("centred bar is off centre: \(tag) by \(mid - (lo + hi) / 2)") }
                                case (_, .leading):
                                    // Left end of a horizontal dock, top end of a vertical one.
                                    if vertical ? abs(start - (hi - 8)) > 1.5 : abs(start - (lo + 8)) > 1.5 { fail("leading bar not 8 pt from its end: \(tag)") }
                                case (_, .trailing):
                                    if vertical ? abs(end - (lo + 8)) > 1.5 : abs(end - (hi - 8)) > 1.5 { fail("trailing bar not 8 pt from its end: \(tag)") }
                                }
                            }
                        }
                    }
                }
            }
        }
        check(failures.isEmpty, "geometry: panel, bar and magnified bar stay on the display for every edge, alignment, effect and item count "
              + "(\(plans) layouts on \(screens.count) displays, \(String(format: "%.1f", Date().timeIntervalSince(started))) s)")
        for f in failures { print("      \(f)") }
        print("      smallest shrink: \(worstShrink.0) → \(Int(worstShrink.1 * 100)) % of the icon size")

        // A bar that fits is left alone; a crowded one shrinks and still fits, spacing included.
        let d = dock(edge: .bottom, align: .center)
        let few = DockLayout.plan(dock: d, profile: profile(7), running: [], profileCount: 1,
                                  frame: screens[0].frame, visible: screens[0].visible, floatPos: .standard)
        check(few.geo.size == 50 && few.geo.spacing == 6, "geometry: a bar that fits keeps the dock's icon size and spacing")
        let many = DockLayout.plan(dock: d, profile: profile(100), running: [], profileCount: 1,
                                   frame: screens[0].frame, visible: screens[0].visible, floatPos: .standard)
        check(many.geo.size < 25 && many.geo.size >= DockLayout.minIcon && many.geo.spacing < 6
              && many.geo.baseLength + many.geo.maxGrowth <= 1440 - DockLayout.edgeMargin + 0.5,
              "geometry: 100 items on a 1440 pt display shrink to \(Int(many.geo.size)) pt icons and fit (spacing \(String(format: "%.1f", many.geo.spacing)))")
        let tooMany = DockLayout.plan(dock: d, profile: profile(900), running: [], profileCount: 1,
                                      frame: screens[0].frame, visible: screens[0].visible, floatPos: .standard)
        check(tooMany.geo.size == DockLayout.minIcon && tooMany.geo.baseStart >= 0 && tooMany.frame.minX >= 0 && tooMany.frame.maxX <= 1440 + 1,
              "geometry: more items than fit even at the smallest size start at the dock's end and are cut off there, not at both ends")
        // Wide widgets in a side dock: icons shrink along the screen's height, the bar stays at most twice as thick.
        var wide = DockConfig()
        wide.edge = .right; wide.showRunning = false
        let widgets = Profile(name: "w", items: (0..<14).map { _ in DockItem.widget(.nowPlaying) })
        let side = DockLayout.plan(dock: wide, profile: widgets, running: [], profileCount: 8,
                                   frame: screens[0].frame, visible: screens[0].visible, floatPos: .standard)
        check(side.geo.crossSize <= side.geo.size * 2 + 0.5 && side.frame.height <= 876 + 1 && side.frame.maxX <= 1440 + 1
              && side.geo.baseLength + side.geo.maxGrowth <= 876 - DockLayout.edgeMargin + 0.5,
              "geometry: 14 wide widgets on a right dock fit the screen's height (icons \(Int(side.geo.size)) pt, bar \(Int(side.geo.crossSize)) pt thick)")
        // The profile strip with 8 profiles stays inside the right dock's panel.
        check(side.geo.stripHeight <= side.geo.panelLength - 12 + 0.01 && (side.geo.stripMaxWidth ?? 0) <= side.geo.panelSize.width,
              "geometry: the profile strip of a right dock with 8 profiles stays inside the panel")
    }

    // MARK: Pointer at the edge, notch

    private static func edgeAndNotch(_ check: (Bool, String) -> Void) {
        // A notch's safe area still cuts into the screen when the menu bar hides itself (the visible frame is then the whole display).
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        check(Displays.usable(frame: frame, visible: frame, safeTop: 32) == CGRect(x: 0, y: 0, width: 1728, height: 1085)
              && Displays.usable(frame: frame, visible: CGRect(x: 0, y: 0, width: 1728, height: 1085), safeTop: 32).maxY == 1085
              && Displays.usable(frame: frame, visible: CGRect(x: 0, y: 0, width: 1728, height: 1093), safeTop: 0).maxY == 1093,
              "notch: docks use the area below the menu bar or the notch's safe area, whichever is lower")
        // On a 1× display magnified sizes snap to whole points, on a Retina one to half points.
        let d = dock(edge: .bottom, align: .center)
        for scale in [1.0, 2.0] as [CGFloat] {
            let p = DockLayout.plan(dock: d, profile: profile(9), running: [], profileCount: 1, frame: screens[0].frame,
                                    visible: screens[0].visible, floatPos: .standard, scale: scale)
            var snapped = true
            for x in stride(from: p.geo.baseStart, through: p.geo.baseStart + p.geo.baseLength, by: 5) {
                let lay = computeLayout(entries: p.entries, g: p.geo, mag: MagState(x: x, amount: 1, inBand: true))
                for (e, sc) in zip(p.entries, lay.scales) where abs(e.baseWidth * sc * scale - (e.baseWidth * sc * scale).rounded()) > 0.001 { snapped = false }
            }
            check(snapped, "pixels: magnified icons land on whole pixels of a \(Int(scale))× display")
        }
        // The pointer pushed against the screen edge is still on the dock (live dock, geometry only).
        if let c = AppDelegate.shared?.orderedControllers.first, let screen = Displays.screen(for: c.dock), c.dock.edge == .bottom {
            let bar = c.barRect(), hit = c.hitRect()
            check(hit.minY <= screen.frame.minY + 0.5 && abs(hit.maxY - bar.maxY) < 0.5 && hit.minX == bar.minX && hit.maxX == bar.maxX
                  && hit.contains(NSPoint(x: bar.midX, y: screen.frame.minY)) && !bar.contains(NSPoint(x: bar.midX, y: screen.frame.minY)),
                  "edge: the pointer pressed against the bottom screen edge counts as on the dock, not only on the bar 6 pt above it")
        }
    }

    // MARK: Profile strip on side docks

    private static func profileStrip(_ check: (Bool, String) -> Void) {
        let names = ["Main", "Focus", "Presentation", "Evening", "Meetings", "Development", "Weekend", "A profile with a very long name indeed"]
        var failures: [String] = []
        var beside = 0, plans = 0
        for scr in screens {
            for edge in [DockEdge.left, .right] {
                for align in [DockAlign.leading, .center, .trailing] {
                    for n in [0, 3, 14, 60] {
                        for labels in [true, false] {
                            let d = dock(edge: edge, align: align, labels: labels)
                            let p = DockLayout.plan(dock: d, profile: profile(n), running: [], profileCount: names.count,
                                                    frame: scr.frame, visible: scr.visible, floatPos: .standard)
                            let g = p.geo
                            plans += 1
                            let h = g.stripHeight
                            let w = ProfileStrip.pillWidth(names: names, maxWidth: g.stripMaxWidth) + 6
                            let spot = g.verticalStripSpot(height: h)
                            let tag = "\(scr.name), \(edge.rawValue)/\(align.rawValue), \(n) items, labels \(labels)"
                            // Inside the panel, along the bar and across it.
                            if spot.y < -0.01 || spot.y + h > g.panelSize.height + 0.01 { failures.append("strip outside the panel along the bar: \(tag) y \(spot.y) h \(h)") }
                            if spot.away < 0 || spot.away + w > g.panelSize.width + 0.01 { failures.append("strip outside the panel across the bar: \(tag) away \(spot.away) w \(w) panel \(g.panelSize.width)") }
                            // Not over the icons: past the bar along the edge, or past its thickness and its growth across it.
                            let growth = g.align == .center ? g.maxGrowth / 2 : g.maxGrowth
                            let alongClear = spot.y + h <= g.baseStart - growth + 0.01 || spot.y >= g.baseStart + g.baseLength + growth - 0.01
                            let acrossClear = spot.away >= g.distance + g.barThickness + (g.magSize - g.size) - 0.01
                            if spot.away > g.distance + 0.01 { beside += 1 }
                            if !p.entries.isEmpty && !alongClear && !acrossClear { failures.append("strip over the icons: \(tag) y \(spot.y) away \(spot.away)") }
                        }
                    }
                }
            }
        }
        check(failures.isEmpty, "profile strip: with 8 profiles on left and right docks it stays inside the panel and off the icons (\(plans) layouts, \(beside) beside the bar)")
        for f in failures.prefix(8) { print("      \(f)") }
    }

    // MARK: Hover labels

    private static func labels(_ check: (Bool, String) -> Void) {
        var ok = true
        for length in [300.0, 600, 1440] as [CGFloat] {
            for extent in [40.0, 120, 240] as [CGFloat] {
                for center in stride(from: CGFloat(0), through: length, by: 7) {
                    let s = LabelFit.shift(center: center, extent: extent, length: length)
                    let lo = center + s - extent / 2, hi = center + s + extent / 2
                    if lo < LabelFit.margin - 0.01 || hi > length - LabelFit.margin + 0.01 { ok = false }
                    // Labels that fit where they are don't move.
                    if center - extent / 2 >= LabelFit.margin && center + extent / 2 <= length - LabelFit.margin && s != 0 { ok = false }
                }
            }
        }
        check(ok, "labels: a hover label is slid back inside the panel at both ends, and left alone elsewhere")
        check(LabelFit.shift(center: 20, extent: 100, length: 100) == 50 - 20, "labels: a label wider than the panel is centred in it")
        check(LabelFit.pillWidth(String(repeating: "W", count: 80)) == LabelFit.maxWidth && LabelFit.pillWidth("Mail") < 100,
              "labels: long names are capped at \(Int(LabelFit.maxWidth)) pt, short ones keep their size")
    }

    // MARK: Entries

    private static func entries(_ check: (Bool, String) -> Void) {
        func kinds(_ es: [DockEntry]) -> [String] {
            es.map { e in
                switch e.kind {
                case .pinned(let i): return i.kind == .widget ? "w" : (i.kind == .separator ? "|" : "p")
                case .running: return "r"
                case .divider: return "/"
                case .addButton: return "+"
                case .grip: return "g"
                }
            }
        }
        var d = DockConfig()
        d.showRunning = true; d.showAddButton = false
        let me = NSRunningApplication.current
        let trash = DockItem.widget(.trash)
        func build(_ items: [DockItem], dock: DockConfig = d) -> [String] {
            kinds(buildEntries(dock: dock, profile: Profile(name: "t", items: items), running: [me], size: 50))
        }
        // Not pinned, so it is the one running app in the section.
        let app = DockItem.app("/System/Applications/Calendar.app")
        check(build([app]) == ["p", "/", "r"], "entries: running apps follow the pinned ones behind a divider")
        check(build([app, trash]) == ["p", "/", "r", "/", "w"], "entries: running apps sit before the Trash, between two dividers")
        check(build([trash]) == ["r", "/", "w"], "entries: a dock with only the Trash has no divider in front of the running apps")
        check(build([app, .separator]) == ["p", "|", "r"], "entries: no automatic divider after the user's own separator")
        check(build([]) == ["r"], "entries: a dock with nothing pinned shows the running apps without a divider")
        var empty = d
        empty.showRunning = false
        check(kinds(buildEntries(dock: empty, profile: Profile(name: "t", items: []), running: [me], size: 50)) == ["+"],
              "entries: an empty dock keeps a + button to point at and drop onto")
        var floating = empty
        floating.edge = .floating
        check(kinds(buildEntries(dock: floating, profile: Profile(name: "t", items: []), running: [], size: 50)) == ["g", "+"],
              "entries: an empty floating dock keeps its grip and the + button")
        let plan = DockLayout.plan(dock: empty, profile: Profile(name: "t", items: []), running: [], profileCount: 1,
                                   frame: screens[0].frame, visible: screens[0].visible, floatPos: .standard)
        check(plan.geo.baseLength > 40 && plan.frame.width > plan.geo.baseLength && screens[0].frame.contains(plan.frame),
              "entries: an empty dock lays out with a bar to hit (\(Int(plan.geo.baseLength)) pt)")
    }

    // MARK: Displays

    private static func fallback(_ check: (Bool, String) -> Void) {
        let main = DisplayInfo(uuid: "MAIN", builtin: true), ext = DisplayInfo(uuid: "EXT", builtin: false)
        func dock(_ mode: ScreenMode, _ id: String? = nil, on: Bool = true) -> DockConfig {
            var d = DockConfig(); d.screenMode = mode; d.screenID = id; d.enabled = on; return d
        }
        let onExt = dock(.specific, "EXT"), onMain = dock(.main)
        func idx(_ d: DockConfig, _ all: [DockConfig], _ displays: [DisplayInfo], pointer: Int? = nil) -> Int? {
            Displays.effectiveIndex(for: d, docks: all, in: displays, pointer: pointer)
        }
        check(idx(onExt, [onExt], [main, ext]) == 1 && idx(onMain, [onExt, onMain], [main, ext]) == 0, "displays: a dock lives on the display it chose")
        check(idx(onExt, [onExt], [main]) == 0, "displays: the only dock, on a display that is gone, falls back to the main display")
        check(idx(onExt, [onExt, onMain], [main]) == nil && idx(onMain, [onExt, onMain], [main]) == 0,
              "displays: with another dock on a connected display, the orphan waits for its display")
        let offB = dock(.specific, "OTHER")
        check(idx(onExt, [onExt, offB], [main]) == 0 && idx(offB, [onExt, offB], [main]) == nil,
              "displays: of several orphans only the first falls back, so docks don't pile up")
        check(idx(onExt, [onExt], [main, ext]) == 1, "displays: the dock goes home when its display returns")
        check(idx(onExt, [dock(.main, on: false), onExt], [main]) == 0, "displays: turned-off docks don't count as being on a display")
        check(idx(dock(.builtin), [dock(.builtin)], [ext, main]) == 1 && idx(dock(.builtin), [dock(.builtin)], [ext]) == 0,
              "displays: the built-in display dock uses the main one when the built-in screen is closed")
        check(idx(dock(.pointer), [dock(.pointer)], [main, ext], pointer: 1) == 1 && idx(dock(.pointer), [dock(.pointer)], [main, ext]) == 0,
              "displays: a pointer-following dock goes where the pointer is, else to the main display")
        check(idx(onMain, [onMain], []) == nil, "displays: no displays at all leaves nothing to draw on")
    }

    // MARK: Running apps

    private static func runningOrder(_ check: (Bool, String) -> Void) {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let a = RunningApps.ordered(apps), b = RunningApps.ordered(apps.shuffled()), c = RunningApps.ordered(apps.reversed())
        check(a.map(\.processIdentifier) == b.map(\.processIdentifier) && a.map(\.processIdentifier) == c.map(\.processIdentifier),
              "running apps: the order doesn't depend on the order the system lists them in (\(apps.count) apps)")
        var sorted = true
        for (x, y) in zip(a, a.dropFirst()) {
            if let lx = x.launchDate, let ly = y.launchDate, lx > ly { sorted = false }
            if x.launchDate == nil && y.launchDate != nil { sorted = false }
        }
        check(sorted, "running apps: oldest launch first, so a newly opened app lands at the end")
    }

    // MARK: Accessibility settings

    private static func motion(_ check: (Bool, String) -> Void) {
        check(ShowAnimation.allCases.allSatisfy { DockMotion.showAnimation($0, reduceMotion: true) == .fade }
              && ShowAnimation.allCases.allSatisfy { DockMotion.showAnimation($0, reduceMotion: false) == $0 },
              "accessibility: Reduce Motion turns slide and scale into a plain fade")
    }
}
