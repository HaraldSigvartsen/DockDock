import AppKit

/// Self-test checks for keeping windows clear of an always-visible dock (WindowClearance.swift). Called from
/// `SelfTest.run`; add checks here, not in SelfTest.swift. `check(ok, message)` prints ok/FAIL like every other check.
///
/// The rect math is pure and checked exhaustively: every edge on four differently arranged displays (notch,
/// a second display with the macOS Dock on it, a display above, a display at negative coordinates), three dock
/// thicknesses, and a grid of windows (floating, snapped, taller than the screen, hanging off the edge), with and
/// without the ability to resize. The reserved strip is also read from the real dock controllers for every
/// alignment, edge, hover effect and icon size. The live Accessibility service never runs here: it would move
/// the user's real windows.
enum SelfTestClearance {
    private struct Display { var name: String; var screen: CGRect; var visible: CGRect }

    private static let displays: [Display] = [
        Display(name: "notch", screen: CGRect(x: 0, y: 0, width: 1728, height: 1117), visible: CGRect(x: 0, y: 0, width: 1728, height: 1084)),
        Display(name: "second with macOS Dock", screen: CGRect(x: 1728, y: -200, width: 2560, height: 1440),
                visible: CGRect(x: 1728, y: -130, width: 2560, height: 1370)),
        Display(name: "above", screen: CGRect(x: 0, y: 1117, width: 1920, height: 1080), visible: CGRect(x: 0, y: 1117, width: 1920, height: 1055)),
        Display(name: "negative x", screen: CGRect(x: -1920, y: 0, width: 1920, height: 1080), visible: CGRect(x: -1920, y: 0, width: 1920, height: 1055)),
    ]

    // MARK: Geometry written out per edge (independent of the implementation's depth arithmetic)

    private static func zone(_ d: Display, _ edge: DockEdge, thickness t: CGFloat) -> ClearanceZone {
        let s = d.screen, v = d.visible
        let bar: CGRect
        switch edge {
        case .bottom, .floating: bar = CGRect(x: s.minX + 100, y: s.minY + 6, width: 600, height: t)
        case .top: bar = CGRect(x: s.minX + 100, y: v.maxY - 6 - t, width: 600, height: t)
        case .left: bar = CGRect(x: s.minX + 6, y: s.minY + 100, width: t, height: 600)
        case .right: bar = CGRect(x: s.maxX - 6 - t, y: s.minY + 100, width: t, height: 600)
        }
        return ClearanceZone.reserving(bar: bar, edge: edge, screen: s, visible: v)!
    }

    /// How far the window reaches into the strip between the dock's screen edge and the boundary (0 = clear).
    private static func overlap(_ r: CGRect, _ z: ClearanceZone) -> CGFloat {
        switch z.edge {
        case .bottom: return max(0, z.boundary - r.minY)
        case .top: return max(0, r.maxY - z.boundary)
        case .left: return max(0, z.boundary - r.minX)
        case .right: return max(0, r.maxX - z.boundary)
        case .floating: return 0
        }
    }

    /// Depth (from the dock's screen edge) of the far side of the usable area.
    private static func limitDepth(_ z: ClearanceZone) -> CGFloat {
        switch z.edge {
        case .bottom: return z.visible.maxY - z.screen.minY
        case .top: return z.screen.maxY - z.visible.minY
        case .left: return z.visible.maxX - z.screen.minX
        case .right: return z.screen.maxX - z.visible.minX
        case .floating: return 0
        }
    }

    /// Windows to try: position across the dock's edge, length across it, position and length along it.
    private static func windows(_ z: ClearanceZone) -> [CGRect] {
        let s = z.screen
        var out: [CGRect] = []
        let vertical = z.edge == .left || z.edge == .right
        let along: CGFloat = vertical ? s.height : s.width
        let lengths: [CGFloat] = [40, 150, 420, 800, 1200, 2000]
        let alongs: [(CGFloat, CGFloat)] = [(0.1, 0.3), (0.25, 0.5), (0, 1)]
        let nears: [CGFloat] = Array(stride(from: -130, through: 520, by: 23)) + [0, 6, 7, 70, 71, 87, 93]
        for n in nears {
            for len in lengths {
                for (a0, aLen) in alongs {
                    // `n` is the distance of the window's near edge from the dock's screen edge; snapped windows are
                    // also tried at the visible frame's edge (a macOS Dock may already take some of the screen).
                    for rest in [CGFloat(0), restDepth(z)] {
                        let nn = n + rest
                        let start = (vertical ? s.minY : s.minX) + a0 * along, length = aLen * along
                        switch z.edge {
                        case .bottom: out.append(CGRect(x: start, y: s.minY + nn, width: length, height: len))
                        case .top: out.append(CGRect(x: start, y: s.maxY - nn - len, width: length, height: len))
                        case .left: out.append(CGRect(x: s.minX + nn, y: start, width: len, height: length))
                        case .right: out.append(CGRect(x: s.maxX - nn - len, y: start, width: len, height: length))
                        case .floating: break
                        }
                    }
                }
            }
        }
        return out
    }

    private static func restDepth(_ z: ClearanceZone) -> CGFloat {
        switch z.edge {
        case .bottom: return z.visible.minY - z.screen.minY
        case .top: return z.screen.maxY - z.visible.maxY
        case .left: return z.visible.minX - z.screen.minX
        case .right: return z.screen.maxX - z.visible.maxX
        case .floating: return 0
        }
    }

    private static func alongRange(_ r: CGRect, _ z: ClearanceZone) -> [CGFloat] {
        z.edge == .left || z.edge == .right ? [r.minY, r.height] : [r.minX, r.width]
    }

    private static func size(across r: CGRect, _ z: ClearanceZone) -> CGFloat {
        z.edge == .left || z.edge == .right ? r.width : r.height
    }

    private static func farEnd(_ r: CGRect, _ z: ClearanceZone) -> CGFloat {
        // Depth of the window's far edge from the dock's screen edge.
        switch z.edge {
        case .bottom: return r.maxY - z.screen.minY
        case .top: return z.screen.maxY - r.minY
        case .left: return r.maxX - z.screen.minX
        case .right: return z.screen.maxX - r.minX
        case .floating: return 0
        }
    }

    // MARK: Checks

    static func run(_ check: (Bool, String) -> Void) {
        var failures: [String] = []
        var cases = 0
        func expect(_ ok: Bool, _ what: @autoclosure () -> String) {
            cases += 1
            if !ok && failures.count < 8 { failures.append(what()) }
        }
        let eps: CGFloat = 0.51

        for d in displays {
            for edge in [DockEdge.bottom, .top, .left, .right] {
                for t in [CGFloat(60), 87, 130] {
                    let z = zone(d, edge, thickness: t)
                    for w in windows(z) {
                        for canResize in [true, false] {
                            let tag = "\(d.name) \(edge.rawValue) t\(Int(t)) \(NSStringFromRect(w)) resize=\(canResize)"
                            let onScreen = z.screen.contains(CGPoint(x: w.midX, y: w.midY))
                            let dec = WindowClearanceMath.decide(w, zones: [z], canResize: canResize)
                            let wasOver = overlap(w, z) > eps
                            let full = w.minX <= z.screen.minX + 1 && w.maxX >= z.screen.maxX - 1 && w.minY <= z.screen.minY + 1 && w.maxY >= z.screen.maxY - 1
                            // Clear windows, and windows on other displays, never change.
                            if !onScreen || !wasOver || full {
                                expect(dec.frame == nil, "should stay: \(tag) -> \(String(describing: dec.frame))")
                                continue
                            }
                            guard let r = dec.frame else {
                                // Only a window that can't be resized and can't move any further may stay in the way.
                                expect(!canResize && dec.action.contains("no room"), "stayed though it can be fixed: \(tag) (\(dec.action))")
                                continue
                            }
                            // The other axis (along the dock) is never touched.
                            expect(alongRange(r, z) == alongRange(w, z), "moved along the dock: \(tag)")
                            // Never bigger than before, never more than 0.5 pt into the strip unless it can't be helped.
                            expect(size(across: r, z) <= size(across: w, z) + eps, "grew: \(tag)")
                            if dec.action.contains("partly") {
                                expect(!canResize && overlap(r, z) < overlap(w, z) - eps + 0.01, "partial move didn't help: \(tag)")
                            } else {
                                expect(overlap(r, z) <= eps, "still under the dock: \(tag) -> \(NSStringFromRect(r))")
                            }
                            // Resizable windows always end clear; windows that fit are moved, not shrunk.
                            if canResize { expect(overlap(r, z) <= eps, "resizable window still in the way: \(tag)") }
                            if dec.action == "moved" { expect(size(across: r, z) == size(across: w, z), "a move changed the size: \(tag)") }
                            // Doesn't end past the far side of the usable area unless it was already there.
                            expect(farEnd(r, z) <= max(farEnd(w, z), limitDepth(z)) + eps, "ends past the usable area: \(tag) -> \(NSStringFromRect(r))")
                            // Doing it again changes nothing.
                            expect(WindowClearanceMath.decide(r, zones: [z], canResize: canResize).frame == nil, "not idempotent: \(tag) -> \(NSStringFromRect(r))")
                        }
                    }
                }
            }
        }
        check(failures.isEmpty, "clearance: \(cases) window cases over 4 displays × 4 edges × 3 dock sizes hold (nothing left under the dock, size and along-axis kept, idempotent)"
              + (failures.isEmpty ? "" : " — first failures: " + failures.joined(separator: " | ")))

        // The documented behaviours, on the notch display.
        let a = displays[0]
        let bottom = zone(a, .bottom, thickness: 75)   // boundary 87
        func one(_ r: CGRect, _ zs: [ClearanceZone] = [bottom], resize: Bool = true) -> ClearanceDecision {
            WindowClearanceMath.decide(r, zones: zs, canResize: resize)
        }
        check(bottom.boundary == 87
              && one(CGRect(x: 0, y: 0, width: 864, height: 542)).action == "trimmed"
              && one(CGRect(x: 0, y: 0, width: 864, height: 542)).frame == CGRect(x: 0, y: 87, width: 864, height: 455)
              && one(CGRect(x: 100, y: 30, width: 800, height: 500)).action == "moved"
              && one(CGRect(x: 100, y: 30, width: 800, height: 500)).frame == CGRect(x: 100, y: 87, width: 800, height: 500),
              "clearance: a snapped window is trimmed (tiles keep fitting), a floating one is moved with its size kept")
        let tall = one(CGRect(x: 100, y: 20, width: 800, height: 1070)).frame
        check(tall == CGRect(x: 100, y: 87, width: 800, height: 997),
              "clearance: a floating window taller than the room above the Dock fills that room")
        let fixedFull = one(CGRect(x: 0, y: 0, width: 1728, height: 1084), resize: false)
        check(one(CGRect(x: 100, y: 30, width: 800, height: 500), resize: false).frame == CGRect(x: 100, y: 87, width: 800, height: 500)
              && fixedFull.frame == nil && fixedFull.action.contains("no room"),
              "clearance: a window that can't be resized is only moved, and a full-height one that can't fit stays")
        let bigNoResize = one(CGRect(x: 0, y: -40, width: 900, height: 1050), resize: false).frame
        check(bigNoResize.map { $0.maxY == 1084 && $0.height == 1050 } ?? false,
              "clearance: a fixed-size window too tall to clear is lifted as far as the menu bar allows")
        // Stale display data: a visible frame that has lost its room never turns a window into a sliver.
        let cramped = ClearanceZone(screen: a.screen, visible: CGRect(x: 0, y: 0, width: 1728, height: 200), edge: .bottom, boundary: 87)
        check(WindowClearanceMath.decide(CGRect(x: 0, y: 0, width: 800, height: 150), zones: [cramped]).frame == nil,
              "clearance: with less than \(Int(WindowClearanceMath.minLength)) pt above the Dock windows stay as they are")
        // Two docks (bottom and left) both apply, in either order.
        let left = zone(a, .left, thickness: 75)
        let both = WindowClearanceMath.decide(a.visible, zones: [bottom, left]).frame
        let rev = WindowClearanceMath.decide(a.visible, zones: [left, bottom]).frame
        check(both == CGRect(x: 87, y: 87, width: 1641, height: 997) && rev == both,
              "clearance: a bottom and a left Dock both keep a maximised window clear, in either order")
        // Dialogs and popups are moved but never resized; sheets and drawers are left alone (popups: SelfTestPopupClearance).
        check(WindowClearanceMath.kind(subrole: "AXStandardWindow") == .standard && WindowClearanceMath.kind(subrole: nil) == .standard
              && WindowClearanceMath.kind(subrole: "AXUnknown") == .standard && WindowClearanceMath.kind(subrole: "AXDialog") == .dialog
              && WindowClearanceMath.kind(subrole: "AXFloatingWindow") == .auxiliary && WindowClearanceMath.kind(subrole: "AXSystemDialog") == .auxiliary
              && WindowClearanceMath.kind(subrole: "AXSheet") == .skip,
              "clearance: ordinary windows and windows with no subrole are corrected, dialogs, palettes and popups only moved, sheets ignored")

        // Coordinates: a throwaway window of our own, on every connected display, is read back from the window list
        // (top-left origin, the same system Accessibility uses) and converted; it has to match its AppKit frame.
        var convProblems: [String] = []
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        for (i, screen) in NSScreen.screens.enumerated() {
            let probe = NSWindow(contentRect: NSRect(x: screen.visibleFrame.minX + 321, y: screen.visibleFrame.minY + 137, width: 240, height: 120),
                                 styleMask: .borderless, backing: .buffered, defer: false)
            probe.isReleasedWhenClosed = false
            probe.alphaValue = 0.01
            probe.ignoresMouseEvents = true
            probe.orderFrontRegardless()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(probe.windowNumber)) as? [[String: Any]]
            if let b = info?.first?[kCGWindowBounds as String] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: b) {
                let converted = WindowClearanceMath.appKitFrame(axPosition: bounds.origin, size: bounds.size, primaryTop: primaryTop)
                if abs(converted.minX - probe.frame.minX) > 1 || abs(converted.minY - probe.frame.minY) > 1
                    || abs(converted.width - probe.frame.width) > 1 || abs(converted.height - probe.frame.height) > 1 {
                    convProblems.append("display \(i): window list \(bounds) -> \(converted), AppKit \(probe.frame)")
                }
                // And it is found on the right display with the same midpoint test the service uses.
                if !screen.frame.contains(CGPoint(x: converted.midX, y: converted.midY)) { convProblems.append("display \(i): not on its display") }
            } else {
                convProblems.append("display \(i): window not in the window list")
            }
            probe.close()
        }
        check(convProblems.isEmpty, "clearance: Accessibility-style (top-left) frames convert to AppKit frames on all \(NSScreen.screens.count) connected display(s)"
              + (convProblems.isEmpty ? "" : " — " + convProblems.joined(separator: " | ")))

        // The strip the real docks reserve: every edge, alignment, hover effect and icon size.
        guard let c = AppDelegate.shared?.orderedControllers.first, !NSScreen.screens.isEmpty else { return }
        let store = Store.shared, original = store.dock(c.dockID)
        var problems: [String] = []
        var combos = 0
        var thickness: [String: CGFloat] = [:]
        for edge in [DockEdge.bottom, .top, .left, .right] {
            for align in DockAlign.allCases {
                for effect in HoverEffect.allCases {
                    for icon in [32.0, 50.0, 96.0] {
                        store.updateDock(c.dockID) {
                            $0.edge = edge; $0.align = align; $0.hoverEffect = effect; $0.iconSize = icon
                            $0.magnifiedSize = icon * 1.6; $0.keepWindowsClear = true; $0.visibility = .always
                        }
                        c.relayout()
                        combos += 1
                        guard let z = c.clearanceZone else { problems.append("no zone \(edge) \(align) \(effect) \(icon)"); continue }
                        let bar = c.barRect()
                        if z.bar != bar { problems.append("zone bar rect differs from the dock's bar \(edge) \(align) \(effect) \(icon)") }
                        let reach: CGFloat
                        switch edge {
                        case .bottom: reach = z.boundary - z.screen.minY
                        case .top: reach = z.screen.maxY - z.boundary
                        case .left: reach = z.boundary - z.screen.minX
                        default: reach = z.screen.maxX - z.boundary
                        }
                        let barDepth = (edge == .bottom || edge == .top ? bar.height : bar.width)
                        // The strip reaches past the bar's own edge by the gap, whatever the alignment or hover effect.
                        let barFar: CGFloat
                        switch edge {
                        case .bottom: barFar = bar.maxY - z.screen.minY
                        case .top: barFar = z.screen.maxY - bar.minY
                        case .left: barFar = bar.maxX - z.screen.minX
                        default: barFar = z.screen.maxX - bar.minX
                        }
                        if abs(reach - (barFar + WindowClearanceMath.gap)) > 0.01 { problems.append("strip \(reach) != bar edge \(barFar) + gap: \(edge) \(align) \(effect) \(icon)") }
                        if barDepth < 20 { problems.append("bar too thin \(barDepth): \(edge) \(align) \(effect) \(icon)") }
                        if !z.screen.insetBy(dx: -1, dy: -1).contains(bar) { problems.append("bar off the display: \(edge) \(align) \(effect) \(icon)") }
                        // A window spread over the whole edge ends clear of the bar.
                        let w: CGRect
                        switch edge {
                        case .bottom: w = CGRect(x: z.visible.minX, y: z.screen.minY, width: z.visible.width, height: 600)
                        case .top: w = CGRect(x: z.visible.minX, y: z.visible.maxY - 600, width: z.visible.width, height: 600)
                        case .left: w = CGRect(x: z.screen.minX, y: z.visible.minY, width: 600, height: z.visible.height)
                        default: w = CGRect(x: z.screen.maxX - 600, y: z.visible.minY, width: 600, height: z.visible.height)
                        }
                        if let r = WindowClearanceMath.adjusted(w, zones: [z]) {
                            if r.intersects(bar) { problems.append("window still over the bar: \(edge) \(align) \(effect) \(icon)") }
                        } else {
                            problems.append("window over the bar was left: \(edge) \(align) \(effect) \(icon)")
                        }
                        // Alignment doesn't change how much room the dock takes.
                        let key = "\(edge) \(effect) \(icon)"
                        if let seen = thickness[key], abs(seen - reach) > 0.01 { problems.append("alignment changed the strip: \(key) \(seen) vs \(reach)") }
                        thickness[key] = reach
                    }
                }
            }
        }
        store.updateDock(c.dockID) { $0 = original }
        c.relayout()
        check(problems.isEmpty, "clearance: the reserved strip follows the real bar for \(combos) edge, alignment, hover effect and icon size combinations"
              + (problems.isEmpty ? "" : " — " + problems.prefix(6).joined(separator: " | ")))
    }
}
