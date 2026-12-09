import AppKit

/// Self-test checks for hide when covered. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestIntellihide {
    static func run(_ check: (Bool, String) -> Void) {
        typealias W = IntellihideLogic.Window
        let me: pid_t = 100
        func win(_ f: CGRect, pid: pid_t = 200, owner: String = "Safari", layer: Int = 0, alpha: Double = 1) -> W {
            W(pid: pid, owner: owner, layer: layer, alpha: alpha, frame: f)
        }
        // A bottom dock's resting bar, AppKit coordinates (bottom-left origin).
        let bar = CGRect(x: 400, y: 6, width: 900, height: 72)
        func covers(_ w: [W]) -> Bool { IntellihideLogic.covers(bar, by: w, ownPID: me) }

        check(!covers([]) && !covers([win(CGRect(x: 100, y: 200, width: 1200, height: 700))]),
              "intellihide: a window above the dock's resting bar doesn't cover it")
        check(covers([win(CGRect(x: 100, y: 0, width: 1500, height: 900))])
              && covers([win(CGRect(x: 1250, y: 40, width: 400, height: 300))]),
              "intellihide: a window reaching into the bar covers it, also by its corner")
        check(!covers([win(CGRect(x: 100, y: 78, width: 1500, height: 800))])
              && !covers([win(CGRect(x: 100, y: 76, width: 1500, height: 800))])
              && covers([win(CGRect(x: 100, y: 70, width: 1500, height: 800))]),
              "intellihide: a touching edge or a 2 pt overlap is rounding, an 8 pt overlap covers")
        check(!covers([win(CGRect(x: 1400, y: 0, width: 300, height: 900))]),
              "intellihide: a window beside the bar (on the same screen edge) doesn't cover it")

        let big = CGRect(x: 100, y: 0, width: 1500, height: 900)
        check(!covers([win(big, pid: me)]), "intellihide: windows of DockDock itself are skipped")
        check(!covers([win(big, layer: 25), win(big, layer: -2_147_483_623), win(big, layer: 3)]),
              "intellihide: menu bar, desktop and floating layers are skipped")
        check(!covers([win(big, owner: "Dock"), win(big, owner: "Window Server"), win(big, owner: "WindowManager")]),
              "intellihide: Dock and system windows are skipped")
        check(!covers([win(CGRect(x: 500, y: 0, width: 40, height: 40)), win(CGRect(x: 500, y: 0, width: 900, height: 30)),
                       win(big, alpha: 0)]),
              "intellihide: tiny and invisible windows are skipped")

        // The window-list dictionaries become AppKit frames (the window list is top-left, relative to the primary display).
        let entry: [String: Any] = [kCGWindowOwnerPID as String: pid_t(200), kCGWindowOwnerName as String: "Safari",
                                    kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0,
                                    kCGWindowBounds as String: CGRect(x: 10, y: 17, width: 800, height: 600).dictionaryRepresentation]
        check(IntellihideLogic.windows(from: [entry], primaryTop: 1117).first?.frame == CGRect(x: 10, y: 500, width: 800, height: 600),
              "intellihide: window-list bounds convert to AppKit coordinates")

        // Hides at once, comes back after 0.3 s clear, and a window that returns in between keeps it hidden.
        var d = IntellihideLogic.Debounce()
        let t0 = Date()
        let hiddenAtOnce = d.update(raw: true, now: t0)
        let stillHidden = d.update(raw: false, now: t0.addingTimeInterval(0.1))
        let blip = d.update(raw: true, now: t0.addingTimeInterval(0.2))
        let restarted = d.update(raw: false, now: t0.addingTimeInterval(0.3))
        let notYet = d.update(raw: false, now: t0.addingTimeInterval(0.55))
        let back = d.update(raw: false, now: t0.addingTimeInterval(0.65))
        check(hiddenAtOnce && stillHidden && blip && restarted && notYet && !back,
              "intellihide: hides at once, comes back 0.3 s after the last covering window leaves")
        d.reset()
        check(!d.covered && !d.update(raw: false), "intellihide: a reset debounce is clear")

        // Mode, config and the other features.
        let empty = "{}".data(using: .utf8)!
        let old = try? JSONDecoder().decode(DockConfig.self, from: #"{"visibility":"autoHide","edge":"left"}"#.data(using: .utf8)!)
        let mode = try? JSONDecoder().decode(DockConfig.self, from: #"{"visibility":"intellihide","edge":"bottom"}"#.data(using: .utf8)!)
        let unknown = try? JSONDecoder().decode(DockConfig.self, from: #"{"visibility":"somethingNew"}"#.data(using: .utf8)!)
        var cfg = DockConfig()
        cfg.visibility = .intellihide
        let again = (try? JSONEncoder().encode(cfg)).flatMap { try? JSONDecoder().decode(DockConfig.self, from: $0) }
        check(old?.visibility == .autoHide && mode?.visibility == .intellihide && again?.visibility == .intellihide
              && (try? JSONDecoder().decode(DockConfig.self, from: empty))?.visibility == DockConfig().visibility
              && unknown?.visibility == DockConfig().visibility,
              "intellihide: old configs decode as before, the new mode round-trips, an unknown mode falls back to the default")
        var floating = DockConfig()
        floating.edge = .floating
        floating.visibility = .intellihide
        var edge = floating
        edge.edge = .bottom
        check(floating.effectiveVisibility == .always && edge.effectiveVisibility == .intellihide
              && VisibilityMode.intellihide.hidesAtEdge && VisibilityMode.autoHide.hidesAtEdge
              && !VisibilityMode.always.hidesAtEdge && !VisibilityMode.manual.hidesAtEdge
              && VisibilityMode.intellihide.startsVisible && !VisibilityMode.autoHide.startsVisible
              && Set(VisibilityMode.allCases.map(\.title)).count == VisibilityMode.allCases.count,
              "intellihide: floating docks treat it as always visible; titles are distinct")
        // Keeping windows clear of the dock only applies to Always visible: no zone while the mode is on.
        if let c = AppDelegate.shared?.orderedControllers.first {
            let store = Store.shared, original = store.dock(c.dockID)
            store.updateDock(c.dockID) { $0.edge = .bottom; $0.keepWindowsClear = true; $0.visibility = .intellihide }
            let zone = c.clearanceZone
            store.updateDock(c.dockID) { $0.visibility = .autoHide }
            let auto = c.clearanceZone
            store.updateDock(c.dockID) { $0 = original }
            check(zone == nil && auto == nil, "intellihide: windows are only kept clear of an Always visible dock")
        }
        check(IntellihideWatch.interval >= 0.25, "intellihide: the window list is read at most 4 times a second")
    }
}
