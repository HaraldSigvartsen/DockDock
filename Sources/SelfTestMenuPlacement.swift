import AppKit

/// Self-test checks for where a dock's right-click menu opens (`DockMenuPlacement`): the rect maths for every edge,
/// several menu sizes and screens, and the model of what AppKit does with the point handed to `popUp` (its top edge
/// lands `popUpRise` above the point: measured with `DockDock --menu-probe`, see docs/audit/menu-placement.md).
enum SelfTestMenuPlacement {
    static func run(_ check: (Bool, String) -> Void) {
        let gap = DockMenuPlacement.gap, rise = DockMenuPlacement.popUpRise
        // Screens: a plain one, one to the left of the main screen (negative origin), one with a notch/menu bar
        // (the bounds end at the visible frame's top).
        let screens: [NSRect] = [NSRect(x: 0, y: 0, width: 1728, height: 1085), NSRect(x: -1920, y: -200, width: 1920, height: 1080),
                                 NSRect(x: 0, y: 0, width: 1512, height: 950)]
        let sizes: [NSSize] = [NSSize(width: 71, height: 106), NSSize(width: 175, height: 117), NSSize(width: 210, height: 200), NSSize(width: 260, height: 464)]
        var allInside = true, gapsRight = true, centred = true, notOver = true, modelRight = true, askedRight = true
        for b in screens {
            for edge in DockEdge.allCases {
                // Anchors well inside the screen (nothing to clamp) and in each corner (everything clamps).
                let mid = NSPoint(x: b.midX, y: b.midY)
                let anchors: [(NSRect, Bool)] = {
                    switch edge {
                    case .bottom, .floating:
                        return [(NSRect(x: mid.x - 25, y: b.minY + (edge == .floating ? 120 : 0), width: 50, height: 70), true),
                                (NSRect(x: b.minX, y: b.minY, width: 50, height: 70), false), (NSRect(x: b.maxX - 50, y: b.minY, width: 50, height: 70), false)]
                    case .top:
                        return [(NSRect(x: mid.x - 25, y: b.maxY - 70, width: 50, height: 70), true),
                                (NSRect(x: b.minX, y: b.maxY - 70, width: 50, height: 70), false), (NSRect(x: b.maxX - 50, y: b.maxY - 70, width: 50, height: 70), false)]
                    case .left:
                        return [(NSRect(x: b.minX, y: mid.y - 25, width: 70, height: 50), true),
                                (NSRect(x: b.minX, y: b.minY, width: 70, height: 50), false), (NSRect(x: b.minX, y: b.maxY - 50, width: 70, height: 50), false)]
                    case .right:
                        return [(NSRect(x: b.maxX - 70, y: mid.y - 25, width: 70, height: 50), true),
                                (NSRect(x: b.maxX - 70, y: b.minY, width: 70, height: 50), false), (NSRect(x: b.maxX - 70, y: b.maxY - 50, width: 70, height: 50), false)]
                    }
                }()
                for size in sizes {
                    for (anchor, roomy) in anchors {
                        let w = DockMenuPlacement.wantedFrame(anchor: anchor, size: size, edge: edge, bounds: b)
                        if !b.contains(w) { allInside = false }
                        if roomy {
                            let facing: CGFloat
                            switch edge {
                            case .bottom, .floating: facing = w.minY - anchor.maxY
                            case .top: facing = anchor.minY - w.maxY
                            case .left: facing = w.minX - anchor.maxX
                            case .right: facing = anchor.minX - w.maxX
                            }
                            if abs(facing - gap) > 0.5 { gapsRight = false }
                            let along = edge.isVertical ? abs(w.midY - anchor.midY) : abs(w.midX - anchor.midX)
                            if along > 0.5 { centred = false }
                            if w.intersects(anchor) { notOver = false }
                        }
                        // The model of AppKit: handed popUpPoint, the menu's top edge ends up `rise` above it.
                        let origin = DockMenuPlacement.origin(anchor: anchor, size: size, edge: edge, bounds: b)
                        let p = DockMenuPlacement.popUpPoint(forTopLeft: origin)
                        let appeared = NSRect(x: p.x, y: p.y + rise - size.height, width: size.width, height: size.height)
                        if DockMenuPlacement.correction(actual: appeared, wanted: w) != nil { modelRight = false }
                        if p.x != origin.x || p.y != origin.y - rise { askedRight = false }
                    }
                }
            }
        }
        check(allInside, "menu placement: the menu stays inside the screen for every edge, size and corner (also a screen left of the main one)")
        check(gapsRight && centred && notOver, "menu placement: with room, the menu is \(Int(gap)) pt from the item on the side away from the screen edge, centred on it, never over it")
        check(askedRight && modelRight, "menu placement: popUp is handed a point \(Int(rise)) pt under the wanted top edge, so the visible menu lands on the wanted rect")

        // The correction moves a menu that landed elsewhere by exactly the distance, once, and leaves a right one alone.
        let want = NSRect(x: 843, y: 76, width: 175, height: 117)
        let c1 = DockMenuPlacement.correction(actual: want.offsetBy(dx: 0, dy: 40), wanted: want)
        let c2 = DockMenuPlacement.correction(actual: want.offsetBy(dx: 0, dy: -40), wanted: want)
        let c3 = DockMenuPlacement.correction(actual: want.offsetBy(dx: 12, dy: 0), wanted: want)
        check(c1 == NSSize(width: 0, height: -40) && c2 == NSSize(width: 0, height: 40) && c3 == NSSize(width: -12, height: 0)
              && DockMenuPlacement.correction(actual: want.offsetBy(dx: 0.5, dy: 1), wanted: want) == nil
              && DockMenuPlacement.correction(actual: want, wanted: want) == nil
              && DockMenuPlacement.correction(actual: want.offsetBy(dx: 0, dy: 600), wanted: want) == nil,
              "menu placement: a menu that landed elsewhere is moved by exactly the distance; a right one, and one hundreds of points off, are left alone")
        // A menu taller than the screen: no crash, and it still starts at the top of the free area.
        let tall = DockMenuPlacement.wantedFrame(anchor: NSRect(x: 800, y: 0, width: 50, height: 70), size: NSSize(width: 100, height: 3000),
                                                 edge: .bottom, bounds: screens[0])
        check(tall.maxY == screens[0].maxY - 4, "menu placement: a menu taller than the screen starts at the top of the free area")
    }
}
