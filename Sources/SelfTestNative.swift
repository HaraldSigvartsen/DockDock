import AppKit
import ApplicationServices

/// Self-test checks for the features inspired by the native macOS Dock and window manager (window layout actions,
/// the poof, hiding from screen sharing …). Called from `SelfTest.run`.
enum SelfTestNative {
    static func run(_ check: (Bool, String) -> Void) {
        layout(check)
        dockBehaviour(check)
        links(check)
        minimised(check)
    }

    private static func minimised(_ check: (Bool, String) -> Void) {
        func w(_ id: String, _ title: String, _ min: Bool) -> WPWindow {
            WPWindow(id: id, windowID: 0, title: title, minimized: min, frame: .zero, ax: nil)
        }
        let list = MinimisedList.build([
            (pid: 20, name: "Safari", windows: [w("a", "Docs", true), w("b", "Open one", false), w("c", "Mail", true)]),
            (pid: 10, name: "Calculator", windows: [w("d", "Calculator", true)]),
            (pid: 30, name: "TextEdit", windows: [w("e", "Untitled", false)]),
        ])
        check(list.map(\.window.title) == ["Calculator", "Docs", "Mail"] && list.map(\.pid) == [10, 20, 20] && Set(list.map(\.id)).count == 3
              && MinimisedList.build([]).isEmpty,
              "the Minimised widget lists only minimised windows, grouped by app A to Z, with unique ids")
        check(WidgetRegistry.spec("minimised")?.hasPopover == true && WidgetRegistry.has("minimised")
              && WidgetRegistry.hasMenu("minimised"),
              "the Minimised Windows widget is registered with a popover and a menu")
    }

    private static func links(_ check: (Bool, String) -> Void) {
        func p(_ s: String) -> DockURLCommand? { URL(string: s).flatMap(DockURL.parse) }
        check(p("dockdock://profile/Work") == .profile(.name("Work"), dock: nil)
              && p("dockdock://profile/Work%20Evening") == .profile(.name("Work Evening"), dock: nil)
              && p("dockdock://profile/2") == .profile(.number(2), dock: nil)
              && p("dockdock://profile/next?dock=Left") == .profile(.next, dock: "Left")
              && p("DockDock://Profile/Prev") == .profile(.previous, dock: nil)
              && p("dockdock://toggle") == .toggleDocks,
              "dockdock:// links: profile by name, number, next or previous (for one dock or the default), and toggle")
        check(p("dockdock://profile") == nil && p("dockdock://profile/") == nil && p("dockdock://profile/0") != .profile(.number(0), dock: nil)
              && p("dockdock://quit") == nil && p("dockdock://settings") == nil && p("https://example.com/profile/Work") == nil
              && p("dockdock://profile/" + String(repeating: "x", count: 80)) == nil,
              "dockdock:// links reach nothing but profile and toggle: other hosts, other schemes and silly input are ignored")
        let names = ["Work", "Focus", "2024"]
        check(DockURL.profileIndex(.name("focus"), names: names, current: 0) == 1
              && DockURL.profileIndex(.name("2024"), names: names, current: 0) == 2
              && DockURL.profileIndex(.number(3), names: names, current: 0) == 2
              && DockURL.profileIndex(.number(4), names: names, current: 0) == nil
              && DockURL.profileIndex(.next, names: names, current: 2) == 0
              && DockURL.profileIndex(.previous, names: names, current: 0) == 2
              && DockURL.profileIndex(.name("nope"), names: names, current: 0) == nil
              && DockURL.profileIndex(.next, names: [], current: 0) == nil,
              "a link's profile reference resolves by name (any case), 1-based number, and wraps for next and previous")
        check(DockSettings().allowURLCommands && SettingsCatalog.keys[.general]?.contains("allowURLCommands") == true
              && (try? JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)))?.allowURLCommands == true,
              "dockdock:// links are allowed by default, have a Settings home and survive old configs")
        let plist = Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]]
        let schemes = plist?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } ?? []
        check(schemes.contains("dockdock"), "the app registers the dockdock:// scheme in its Info.plist")

        let text = AppDiagnostics.report(includeLog: false)
        check(text.hasPrefix("DockDock diagnostics") && text.contains("Accessibility:") && text.contains("DOCKS (")
              && text.contains("modifierClicks: true") && !text.contains(NSHomeDirectory())
              && AppDiagnostics.redact("/Users/\(NSUserName())/Library/x " + NSHomeDirectory()).contains("~"),
              "the diagnostics report lists versions, permissions, docks and every setting, and never the home folder")
    }

    private static func dockBehaviour(_ check: (Bool, String) -> Void) {
        let cmd = NSEvent.ModifierFlags.command, opt = NSEvent.ModifierFlags.option
        check(DockClick.kind([cmd], enabled: true) == .revealInFinder
              && DockClick.kind([opt], enabled: true) == .hidePrevious
              && DockClick.kind([cmd, opt], enabled: true) == .hideOthers
              && DockClick.kind([], enabled: true) == .normal
              && DockClick.kind([.shift], enabled: true) == .normal
              && DockClick.kind([cmd, .shift], enabled: true) == .normal
              && DockClick.kind([.control], enabled: true) == .normal
              && DockClick.kind([cmd], enabled: false) == .normal && DockClick.kind([cmd, opt], enabled: false) == .normal,
              "modifier clicks: ⌘ shows in Finder, ⌥ hides the previous app, ⌘⌥ hides the others; other keys and the off switch change nothing")
        check(DockClick.previous(frontmost: 10, clicked: 20, me: 1) == 10
              && DockClick.previous(frontmost: 20, clicked: 20, me: 1) == nil
              && DockClick.previous(frontmost: 1, clicked: 20, me: 1) == nil
              && DockClick.previous(frontmost: nil, clicked: 20, me: 1) == nil,
              "⌥-click never hides the clicked app, DockDock itself or nothing")
        check(DockPoof.shouldShow(reduceMotion: false, removed: true) && !DockPoof.shouldShow(reduceMotion: true, removed: true)
              && !DockPoof.shouldShow(reduceMotion: false, removed: false),
              "the poof shows when an item is dragged out, and not with Reduce Motion")
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        ScreenSharingPrivacy.apply(to: w, hidden: true)
        let hidden = w.sharingType
        ScreenSharingPrivacy.apply(to: w, hidden: false)
        check(hidden == .none && w.sharingType == .readOnly && ScreenSharingPrivacy.type(hidden: true) == .none,
              "hiding from screen sharing sets the window's sharing type to none, and back to read-only when off")
        let s = DockSettings()
        let old = try? JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
        check(s.modifierClicks && !s.hideFromScreenSharing && old?.modifierClicks == true && old?.hideFromScreenSharing == false
              && ["modifierClicks", "hideFromScreenSharing"].allSatisfy { SettingsCatalog.keys[.general]?.contains($0) == true },
              "modifier clicks default on, hiding from screen sharing defaults off, both have a Settings home and survive old configs")
    }

    private static func layout(_ check: (Bool, String) -> Void) {
        let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 960)        // menu bar 40 pt
        func zone(_ edge: DockEdge, _ boundary: CGFloat) -> ClearanceZone {
            ClearanceZone(screen: screen, visible: visible, edge: edge, boundary: boundary)
        }
        // The usable area: visibleFrame, minus the strip of each always-visible bar on that display only.
        let bottom = WindowLayoutMath.usableArea(visible: visible, screen: screen, zones: [zone(.bottom, 90)])
        let left = WindowLayoutMath.usableArea(visible: visible, screen: screen, zones: [zone(.left, 80)])
        let both = WindowLayoutMath.usableArea(visible: visible, screen: screen, zones: [zone(.bottom, 90), zone(.right, 1500)])
        let other = ClearanceZone(screen: CGRect(x: 1600, y: 0, width: 800, height: 600), visible: CGRect(x: 1600, y: 0, width: 800, height: 600),
                                  edge: .bottom, boundary: 100)
        check(bottom == CGRect(x: 0, y: 90, width: 1600, height: 870)
              && left == CGRect(x: 80, y: 0, width: 1520, height: 960)
              && both == CGRect(x: 0, y: 90, width: 1500, height: 870)
              && WindowLayoutMath.usableArea(visible: visible, screen: screen, zones: [other]) == visible
              && WindowLayoutMath.usableArea(visible: visible, screen: screen, zones: [zone(.bottom, 0)]) == visible,
              "window layout works in the area the docks leave free: visible frame minus each always-visible bar on that display")

        // Halves and quarters tile the area exactly (no overlap, no gap beyond the margin) with and without margins.
        let area = CGRect(x: 0, y: 90, width: 1600, height: 870)
        let cur = CGRect(x: 300, y: 300, width: 700, height: 500)
        func f(_ a: WindowLayoutAction, _ m: CGFloat = 0) -> CGRect { WindowLayoutMath.frame(a, in: area, current: cur, margin: m)! }
        check(f(.fill) == area
              && f(.left) == CGRect(x: 0, y: 90, width: 800, height: 870)
              && f(.right) == CGRect(x: 800, y: 90, width: 800, height: 870)
              && f(.top) == CGRect(x: 0, y: 525, width: 1600, height: 435)
              && f(.bottom) == CGRect(x: 0, y: 90, width: 1600, height: 435)
              && f(.topLeft) == CGRect(x: 0, y: 525, width: 800, height: 435)
              && f(.bottomRight) == CGRect(x: 800, y: 90, width: 800, height: 435),
              "window layout: halves, quarters and fill tile the free area exactly")
        let m = WindowLayoutMath.tileMargin
        let l8 = f(.left, m), r8 = f(.right, m), fill8 = f(.fill, m)
        check(fill8 == area.insetBy(dx: m, dy: m) && abs((r8.minX - l8.maxX) - m) < 1.01 && l8.minX == m && abs(r8.maxX - (1600 - m)) < 1.01
              && l8.minY == 90 + m && l8.maxY == 960 - m,
              "window layout with tile margins leaves the system's gap around windows and between two tiles")
        let c = f(.center)
        check(c.size == cur.size && abs(c.midX - area.midX) <= 0.5 && abs(c.midY - area.midY) <= 0.5
              && WindowLayoutMath.frame(.center, in: area, current: CGRect(x: 0, y: 0, width: 5000, height: 4000), margin: 0)?.size == area.size
              && WindowLayoutMath.frame(.restore, in: area, current: cur, margin: 0) == nil
              && WindowLayoutMath.frame(.fill, in: CGRect(x: 0, y: 0, width: 10, height: 10), current: cur, margin: 8) == nil,
              "window layout: Center keeps the size (shrunk to fit), Restore needs the remembered frame, a tiny area gives nothing")

        // A window that refuses to get as small as its tile stays on its tile's side and inside the area.
        let tile = f(.right)
        let grown = WindowLayoutMath.settled(target: tile, actual: CGSize(width: 1000, height: 500), in: area)
        let tileTL = f(.topLeft)
        let grownTL = WindowLayoutMath.settled(target: tileTL, actual: CGSize(width: 900, height: 600), in: area)
        check(grown.maxX == tile.maxX && grown.width == 1000 && area.contains(grown),
              "an app that clamps to a minimum width grows a right tile leftwards, not off the screen")
        check(grownTL.minX == tileTL.minX && grownTL.maxY == tileTL.maxY && area.contains(grownTL),
              "a top-left tile that cannot shrink keeps its top-left corner and grows down and right")

        // Which display a window belongs to.
        let a = CGRect(x: 0, y: 0, width: 1600, height: 1000), b = CGRect(x: 1600, y: 0, width: 1200, height: 800)
        check(WindowLayoutMath.screenIndex(for: CGRect(x: 1400, y: 100, width: 600, height: 400), screens: [a, b]) == 1
              && WindowLayoutMath.screenIndex(for: CGRect(x: 100, y: 100, width: 600, height: 400), screens: [a, b]) == 0
              && WindowLayoutMath.screenIndex(for: CGRect(x: 5000, y: 100, width: 600, height: 400), screens: [a, b]) == 1
              && WindowLayoutMath.screenIndex(for: cur, screens: []) == nil,
              "a window is tiled on the display it mostly sits on, or the nearest one")

        // Return to Previous Size: remembered once per window, bounded.
        var h = WindowLayoutHistory()
        h.remember(id: 1, frame: cur); h.remember(id: 2, frame: area); h.remember(id: 1, frame: area)
        let first = h.take(id: 1), again = h.take(id: 1)
        for i in 100..<(100 + WindowLayoutHistory.limit + 10) { h.remember(id: i, frame: cur) }
        check(first == area && again == nil && h.has(id: 2) == false && h.entries.count == WindowLayoutHistory.limit,
              "window layout remembers the size a window had before, once, and keeps at most \(WindowLayoutHistory.limit)")

        // The menu entry goes right after the window list, below the app-name header.
        let menu = NSMenu()
        for t in ["Preview", "-", "Doc 1", "Doc 2", "-", "Options", "-", "Show"] {
            menu.addItem(t == "-" ? .separator() : NSMenuItem(title: t, action: nil, keyEquivalent: ""))
        }
        let bare = NSMenu()
        for t in ["Doc 1", "-", "Quit"] { bare.addItem(t == "-" ? .separator() : NSMenuItem(title: t, action: nil, keyEquivalent: "")) }
        check(WindowLayoutMenu.insertionIndex(in: menu, appName: "Preview") == 5
              && WindowLayoutMenu.insertionIndex(in: bare, appName: "Preview") == 2
              && WindowLayoutAction.menuGroups.flatMap { $0 }.count == WindowLayoutAction.allCases.count
              && Set(WindowLayoutAction.allCases.map(\.symbol)).count == WindowLayoutAction.allCases.count,
              "Move & Resize sits after the app's window list and lists every action once, each with its own symbol")

        let s = DockSettings()
        let missing = try? JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
        check(s.windowLayout && missing?.windowLayout == true && SettingsCatalog.keys[.general]?.contains("windowLayout") == true,
              "window layout is on by default, an older config without the key keeps it on, and it has a Settings home")
    }
}
