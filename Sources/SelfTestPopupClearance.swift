import AppKit

/// Self-test checks for pop-ups and palettes under an always-visible dock (Outlook's reminder window, Teams and Zoom
/// pop-ups; docs/audit/popup-clearance.md). Pure logic: the rect rule (`WindowClearanceMath.decide` with a window kind),
/// the subrole and app scope, the level rule and the window-list watch. Nothing here touches a real window.
/// Geometry of the bug report: a 1728 x 1117 MacBook, a bottom-centre dock reserving about 85 pt (bar 6..79 plus the 6 pt
/// gap) and about 600 pt of width, a 330 x 120 reminder popup at the bottom right.
enum SelfTestPopupClearance {
    static let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    static let visible = CGRect(x: 0, y: 0, width: 1728, height: 1084)
    /// Dock bar 600 wide, centred (x 564...1164), 73 pt thick, 6 pt off the edge: boundary 79 + 6 = 85.
    static let bar = CGRect(x: 564, y: 6, width: 600, height: 73)
    static var zone: ClearanceZone { ClearanceZone.reserving(bar: bar, edge: .bottom, screen: screen, visible: visible)! }

    static func run(_ check: (Bool, String) -> Void) {
        var failures: [String] = []
        func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
            if !ok { failures.append("\(name) \(detail())") }
        }
        let z = zone
        expect("zone boundary", z.boundary == 85 && z.bar == bar, "\(z.boundary)")

        // The screenshot: the popup's lower-left corner is 30 pt inside the dock's right end, bottom edge on the screen bottom.
        let popup = CGRect(x: bar.maxX - 30, y: 0, width: 330, height: 120)
        for kind in [WindowClearanceMath.Kind.auxiliary, .dialog] {
            for canResize in [true, false] {
                for external in [true, false] {
                    let d = WindowClearanceMath.decide(popup, zones: [z], canResize: canResize, external: external, kind: kind)
                    expect("popup \(kind) resize=\(canResize) ext=\(external) is lifted above the dock, size kept",
                           d.frame == CGRect(x: popup.minX, y: 85, width: 330, height: 120), "\(String(describing: d.frame)) \(d.action)")
                }
            }
        }
        // A popup sitting a few points above the screen bottom, still partly behind the dock.
        let high = WindowClearanceMath.decide(CGRect(x: bar.maxX - 30, y: 40, width: 330, height: 120), zones: [z], kind: .auxiliary)
        expect("popup at y=40 is lifted", high.frame?.minY == 85 && high.frame?.height == 120, "\(String(describing: high.frame))")

        // Entirely beside the dock: left alone, with the reason the report shows. 10 pt margin: 11 pt away is beside, 5 pt is not.
        let beside = CGRect(x: bar.maxX + 11, y: 0, width: 330, height: 120)
        let b = WindowClearanceMath.decide(beside, zones: [z], kind: .auxiliary)
        expect("popup beside the dock is left alone", b.frame == nil && b.action == "not overlapping the dock's rect", "\(b)")
        let near = WindowClearanceMath.decide(CGRect(x: bar.maxX + 5, y: 0, width: 330, height: 120), zones: [z], kind: .auxiliary)
        expect("popup within the glass margin is lifted", near.frame?.minY == 85, "\(String(describing: near.frame))")
        let left = WindowClearanceMath.decide(CGRect(x: bar.minX - 330 - 11, y: 0, width: 330, height: 120), zones: [z], kind: .auxiliary)
        expect("popup beside the left end is left alone", left.frame == nil, "\(left)")
        // Fully above the dock, or a popup far away at the top: clear.
        expect("popup above the dock is clear", WindowClearanceMath.decide(CGRect(x: 900, y: 85, width: 330, height: 120), zones: [z], kind: .auxiliary).frame == nil)
        // An ordinary window beside the dock is still lifted (the whole edge stays reserved for those, as documented).
        let std = WindowClearanceMath.decide(beside, zones: [z], kind: .standard)
        expect("ordinary window beside the dock still keeps clear of the whole edge", std.frame?.minY == 85, "\(String(describing: std.frame))")
        // Taller than the room: never resized, lifted as far as possible.
        let tall = WindowClearanceMath.decide(CGRect(x: bar.maxX - 30, y: 0, width: 330, height: 1050), zones: [z], kind: .auxiliary)
        expect("a tall popup is moved partly, size kept", tall.frame?.height == 1050 && tall.frame?.maxY == 1084, "\(String(describing: tall.frame))")
        // Tooltips and drag handles.
        expect("a tooltip-sized frame is skipped", WindowClearanceMath.decide(CGRect(x: 800, y: 0, width: 200, height: 0.5), zones: [z], kind: .auxiliary).frame == nil
              && WindowClearanceMath.decide(CGRect(x: 800, y: 0, width: 30, height: 20), zones: [z], kind: .auxiliary).action.hasPrefix("too small"))
        // A popup that covers a whole display is full screen (a video overlay), left alone.
        expect("a popup over the whole display is left alone", WindowClearanceMath.decide(screen, zones: [z], kind: .auxiliary).frame == nil)
        // No bar known (a zone made without one): the popup falls back to the whole edge.
        let noBar = ClearanceZone(screen: screen, visible: visible, edge: .bottom, boundary: 85)
        expect("a zone without a bar rect falls back to the whole edge", WindowClearanceMath.decide(beside, zones: [noBar], kind: .auxiliary).frame?.minY == 85)

        // Every dock edge: a popup overlapping the bar's end is lifted clear, one beside it is left alone.
        let sc = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let vertical: [(DockEdge, CGRect, CGRect, CGRect)] = [
            (.left, CGRect(x: 6, y: 300, width: 73, height: 500), CGRect(x: 0, y: 800 - 30, width: 330, height: 120), CGRect(x: 0, y: 811 + 0, width: 330, height: 120)),
            (.right, CGRect(x: 1728 - 79, y: 300, width: 73, height: 500), CGRect(x: 1728 - 330, y: 800 - 30, width: 330, height: 120), CGRect(x: 1728 - 330, y: 811, width: 330, height: 120)),
            (.top, CGRect(x: 564, y: 1084 - 6 - 73, width: 600, height: 73), CGRect(x: 1164 - 30, y: 1084 - 120, width: 330, height: 120), CGRect(x: 1164 + 11, y: 1084 - 120, width: 330, height: 120)),
        ]
        for (edge, b, over, aside) in vertical {
            guard let zz = ClearanceZone.reserving(bar: b, edge: edge, screen: sc, visible: edge == .top ? visible : sc) else { continue }
            let hit = WindowClearanceMath.decide(over, zones: [zz], kind: .auxiliary)
            let miss = WindowClearanceMath.decide(aside, zones: [zz], kind: .auxiliary)
            expect("\(edge.rawValue) dock: overlapping popup moves, same size", hit.frame != nil && hit.frame!.size == over.size, "\(String(describing: hit.frame)) \(hit.action)")
            expect("\(edge.rawValue) dock: popup beside the bar stays", miss.frame == nil, "\(miss)")
            if let f = hit.frame {
                let rest = WindowClearanceMath.decide(f, zones: [zz], kind: .auxiliary)
                expect("\(edge.rawValue) dock: the moved popup is clear (idempotent)", rest.frame == nil, "\(rest)")
            }
        }

        // Subroles: nothing but sheets and drawers is skipped.
        for (sub, want) in [(nil, WindowClearanceMath.Kind.standard), ("AXStandardWindow", .standard), ("AXUnknown", .standard), ("", .standard),
                            ("AXDialog", .dialog), ("AXFloatingWindow", .auxiliary), ("AXSystemDialog", .auxiliary),
                            ("AXSystemFloatingWindow", .auxiliary), ("AXSomethingNew", .auxiliary), ("AXSheet", .skip), ("AXDrawer", .skip)] as [(String?, WindowClearanceMath.Kind)] {
            expect("subrole \(sub ?? "none")", WindowClearanceMath.kind(subrole: sub) == want, "\(WindowClearanceMath.kind(subrole: sub))")
        }

        // Which apps are watched: regular and non-Apple accessory apps (a helper agent that shows reminders); not system agents.
        expect("regular apps are watched", ClearanceScope.watchable(policy: .regular, bundleID: "com.microsoft.Outlook") && ClearanceScope.watchable(policy: .regular, bundleID: "com.apple.finder"))
        expect("accessory apps of others are watched", ClearanceScope.watchable(policy: .accessory, bundleID: "com.microsoft.OutlookReminders") && ClearanceScope.watchable(policy: .accessory, bundleID: nil))
        expect("system agents are not", !ClearanceScope.watchable(policy: .accessory, bundleID: "com.apple.dock") && !ClearanceScope.watchable(policy: .accessory, bundleID: "com.apple.notificationcenterui")
              && !ClearanceScope.watchable(policy: .accessory, bundleID: "com.apple.controlcenter") && !ClearanceScope.watchable(policy: .accessory, bundleID: "com.apple.systemuiserver")
              && !ClearanceScope.watchable(policy: .prohibited, bundleID: "com.example.daemon"))
        // Levels: normal 0, floating 3, modal 8 and the dock's own 20 may be moved; menus, status items, banners, the screen saver not.
        expect("levels", [0, 3, 8, 19, 20].allSatisfy { ClearanceScope.levelReason(layer: $0) == nil }
              && [21, 24, 25, 101, 1000].allSatisfy { ClearanceScope.levelReason(layer: $0) != nil } && ClearanceScope.levelReason(layer: -2_147_483_623) != nil,
              "dock level \(ClearanceScope.dockLevel)")
        let listed = [FullScreenWatch.Window(pid: 7, owner: "x", layer: 3, frame: CGRect(x: 1000, y: 800, width: 330, height: 120), number: 5)]
        expect("a window is matched to its level by pid and frame", ClearanceScope.layer(pid: 7, frame: CGRect(x: 1001, y: 800, width: 330, height: 120), in: listed) == 3
              && ClearanceScope.layer(pid: 8, frame: CGRect(x: 1000, y: 800, width: 330, height: 120), in: listed) == nil
              && ClearanceScope.layer(pid: 7, frame: CGRect(x: 1000, y: 700, width: 330, height: 120), in: listed) == nil)

        // The plan end to end: a popup created by a process that isn't frontmost, placed by itself (no mouse), floating subrole,
        // not resizable: the first look after its frame has settled writes the lifted frame, once, and the next look leaves it.
        var plan = ClearancePlan()
        let step = plan.look(frame: popup, now: 10, motion: false, external: true, zones: [z], canSize: false, kind: .auxiliary, hasButtons: { false })
        var wrote: CGRect?
        if case .write(let t, _) = step { wrote = t }
        expect("plan writes the lifted popup frame", wrote == CGRect(x: popup.minX, y: 85, width: 330, height: 120), "\(step)")
        if let w = wrote {
            _ = plan.wrote(target: w, from: popup, actual: w, now: 10.1)
            if case .leave = plan.look(frame: w, now: 10.6, motion: true, external: true, zones: [z], canSize: false, kind: .auxiliary, hasButtons: { false }) {} else { expect("plan leaves the lifted popup", false) }
        }
        var other = ClearancePlan()
        if case .leave(let why) = other.look(frame: beside, now: 1, motion: false, external: true, zones: [z], canSize: false, kind: .auxiliary, hasButtons: { false }) {
            expect("plan leaves a popup beside the dock, with the reason", why == "not overlapping the dock's rect", why)
        } else { expect("plan leaves a popup beside the dock", false) }

        // The window-list safety net: a floating-level popup appears (not created through an event the app posts) and is
        // reported once; one beside the dock and one tooltip-sized never; a changed frame is reported again.
        var watch = WindowListWatch()
        let overPopup = WindowListWatch.Entry(number: 11, pid: 42, frame: popup, layer: 3)
        let besidePopup = WindowListWatch.Entry(number: 12, pid: 43, frame: beside, layer: 3)
        let tip = WindowListWatch.Entry(number: 13, pid: 44, frame: CGRect(x: 800, y: 0, width: 200, height: 4), layer: 3)
        expect("list watch reports the floating popup over the dock, not the others", watch.pidsToCheck([overPopup, besidePopup, tip], zones: [z]) == [42])
        expect("list watch reports it once per frame", watch.pidsToCheck([overPopup], zones: [z]).isEmpty)
        var moved = overPopup; moved.frame.origin.x += 3
        expect("list watch reports a changed frame again", watch.pidsToCheck([moved], zones: [z]) == [42])
        var small = WindowListWatch()
        let smallStd = WindowListWatch.Entry(number: 14, pid: 45, frame: CGRect(x: 600, y: 0, width: 100, height: 70), layer: 0)
        expect("list watch keeps the old size floor for level-0 windows", small.pidsToCheck([smallStd], zones: [z]).isEmpty)

        check(failures.isEmpty, "popup clearance: a floating reminder popup half behind the dock is lifted above it, one beside the dock is left alone, scope rules hold"
              + (failures.isEmpty ? "" : " — " + failures.joined(separator: " || ")))
    }
}
