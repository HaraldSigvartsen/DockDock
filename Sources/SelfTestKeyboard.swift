import AppKit
import Carbon

/// Self-test checks for keyboard access. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestKeyboard {
    static func run(_ check: (Bool, String) -> Void) {
        // Moving the selection wraps at both ends; nothing selected yet starts at the first (→) or last (←) item.
        check(KeyboardNav.move(from: 0, by: 1, count: 3) == 1 && KeyboardNav.move(from: 2, by: 1, count: 3) == 0
              && KeyboardNav.move(from: 0, by: -1, count: 3) == 2 && KeyboardNav.move(from: nil, by: 1, count: 3) == 0
              && KeyboardNav.move(from: nil, by: -1, count: 3) == 2 && KeyboardNav.move(from: 0, by: 1, count: 0) == nil
              && KeyboardNav.move(from: 0, by: -1, count: 1) == 0,
              "keyboard selection moves and wraps")

        // Which key does what, per dock edge.
        func a(_ k: Int, _ e: DockEdge) -> KeyboardNav.Action? { KeyboardNav.action(keyCode: UInt16(k), edge: e) }
        check(a(kVK_LeftArrow, .bottom) == .previous && a(kVK_RightArrow, .bottom) == .next && a(kVK_UpArrow, .bottom) == .menu
              && a(kVK_DownArrow, .bottom) == nil && a(kVK_UpArrow, .floating) == .menu
              && a(kVK_DownArrow, .top) == .menu && a(kVK_UpArrow, .top) == nil && a(kVK_LeftArrow, .top) == .previous,
              "arrow keys move along the dock; the arrow pointing away from the edge opens the menu (↑ bottom, ↓ top)")
        check(a(kVK_UpArrow, .left) == .previous && a(kVK_DownArrow, .left) == .next && a(kVK_RightArrow, .left) == .menu
              && a(kVK_LeftArrow, .left) == nil && a(kVK_LeftArrow, .right) == .menu && a(kVK_RightArrow, .right) == nil,
              "side docks move with ↑/↓ and open the menu with the arrow pointing into the screen")
        check(a(kVK_Return, .bottom) == .activate && a(kVK_Space, .left) == .activate && a(kVK_ANSI_KeypadEnter, .top) == .activate
              && a(kVK_Escape, .bottom) == .leave && a(kVK_ANSI_A, .bottom) == nil,
              "Return, Enter and Space open the item, Esc leaves, letters are left for type-to-select")

        // Type to select.
        let names = ["Safari", "Slack", "Mail", "Messages", "Éclair", "Notes"]
        check(KeyboardNav.match("s", names: names, current: 0) == 1 && KeyboardNav.match("s", names: names, current: 1) == 0
              && KeyboardNav.match("S", names: names, current: nil) == 0 && KeyboardNav.match("m", names: names, current: 0) == 2
              && KeyboardNav.match("m", names: names, current: 2) == 3 && KeyboardNav.match("m", names: names, current: 3) == 2,
              "one letter jumps to the next item starting with it and cycles")
        check(KeyboardNav.match("sl", names: names, current: 0) == 1 && KeyboardNav.match("me", names: names, current: 2) == 3
              && KeyboardNav.match("sa", names: names, current: 1) == 0 && KeyboardNav.match("ma", names: names, current: 2) == 2
              && KeyboardNav.match("zz", names: names, current: 0) == nil && KeyboardNav.match("", names: names, current: 0) == nil
              && KeyboardNav.match("e", names: names, current: 0) == 4 && KeyboardNav.match("ss", names: names, current: 0) == 1
              && KeyboardNav.match("a", names: [], current: nil) == nil,
              "a longer prefix narrows the match, ignores case and accents, and a repeated letter cycles")
        var ahead = KeyboardNav.TypeAhead()
        let t0 = Date()
        let p1 = ahead.add("s", at: t0), p2 = ahead.add("l", at: t0.addingTimeInterval(0.6))
        let p3 = ahead.add("m", at: t0.addingTimeInterval(0.6 + 1.2)), p4 = ahead.add("a", at: t0.addingTimeInterval(0.6 + 1.2 + 1.0))
        check(p1 == "s" && p2 == "sl" && p3 == "m" && p4 == "ma", "typed letters start over after 1 s")

        // Which items can be selected, and where the selection sits.
        func entry(_ id: String, _ kind: EntryKind, w: CGFloat = 50) -> DockEntry { DockEntry(id: id, kind: kind, baseWidth: w, magnifies: true) }
        let app = DockItem.app("/System/Applications/Mail.app")
        let entries = [entry("grip", .grip, w: 12), entry("a", .pinned(app)), entry("sep", .pinned(.separator), w: 9),
                       entry("w", .pinned(.widget(.trash))), entry("div", .divider, w: 9), entry("add", .addButton, w: 31)]
        check(entries.map(KeyboardNav.isSelectable) == [false, true, false, true, false, true],
              "dividers, separators and the grip are skipped; apps, widgets and the add button can be selected")
        var g = DockGeometry()
        g.size = 50; g.pad = 8; g.spacing = 6; g.baseStart = 20
        // grip 12 | gap 6 | app 50 -> app centre at 20+8+12+6+25.
        check(KeyboardNav.restCenter(of: 1, entries: entries, g: g) == 71
              && KeyboardNav.restCenter(of: 0, entries: entries, g: g) == 34,
              "the selected item's resting centre is where the pointer would be")

        // The menu is found through a point inside the item as drawn (at rest here), in the panel's coordinates.
        g.panelSize = CGSize(width: 600, height: 150); g.distance = 6
        let rest = MagState()
        let pBottom = KeyboardNav.windowPoint(ofItem: 1, entries: entries, g: g, mag: rest, edge: .bottom)
        let pTop = KeyboardNav.windowPoint(ofItem: 1, entries: entries, g: g, mag: rest, edge: .top)
        check(pBottom == NSPoint(x: 71, y: 6 + 8 + 25) && pTop == NSPoint(x: 71, y: 150 - 39),
              "the menu point sits inside the selected item on bottom and top docks")
        var gv = g
        gv.vertical = true; gv.panelSize = CGSize(width: 150, height: 600)
        let pLeft = KeyboardNav.windowPoint(ofItem: 1, entries: entries, g: gv, mag: rest, edge: .left)
        let pRight = KeyboardNav.windowPoint(ofItem: 1, entries: entries, g: gv, mag: rest, edge: .right)
        check(pLeft == NSPoint(x: 39, y: 600 - 71) && pRight == NSPoint(x: 150 - 39, y: 600 - 71),
              "the menu point sits inside the selected item on side docks (positions run from the top)")

        // Docks: the one on the pointer's display, else the first on screen.
        let screens = [NSRect(x: 0, y: 0, width: 1000, height: 800), NSRect(x: 1000, y: 0, width: 1000, height: 800)]
        let centres: [NSPoint?] = [NSPoint(x: 500, y: 60), NSPoint(x: 1500, y: 60), nil]
        check(KeyboardNav.pickDock(panelCentres: centres, mouse: NSPoint(x: 1200, y: 300), screens: screens) == 1
              && KeyboardNav.pickDock(panelCentres: centres, mouse: NSPoint(x: 100, y: 300), screens: screens) == 0
              && KeyboardNav.pickDock(panelCentres: centres, mouse: NSPoint(x: 5000, y: 5000), screens: screens) == 0
              && KeyboardNav.pickDock(panelCentres: [nil, NSPoint(x: 500, y: 60)], mouse: NSPoint(x: 1200, y: 300), screens: screens) == 1
              && KeyboardNav.pickDock(panelCentres: [nil], mouse: .zero, screens: screens) == nil,
              "keyboard access picks the dock on the pointer's display, else the first one on screen")

        // The shortcut: default ⌃⌥D, Carbon encoding, labels, validity, and the JSON round trip.
        let d = KeyShortcut.default
        check(d.keyCode == kVK_ANSI_D && d.modifiers == controlKey | optionKey && d.caps == ["⌃", "⌥", "D"] && d.isValid && !d.isReserved,
              "keyboard access defaults to ⌃⌥D")
        let rec = KeyShortcut.from(keyCode: kVK_ANSI_K, flags: [.command, .shift], characters: "k")
        check(rec == KeyShortcut(keyCode: kVK_ANSI_K, modifiers: cmdKey | shiftKey, key: "K") && rec?.caps == ["⇧", "⌘", "K"]
              && KeyShortcut.from(keyCode: kVK_ANSI_K, flags: [.shift], characters: "K") == nil
              && KeyShortcut.from(keyCode: kVK_ANSI_K, flags: [], characters: "k") == nil
              && KeyShortcut.from(keyCode: kVK_Space, flags: [.control], characters: " ")?.caps == ["⌃", "Space"]
              && KeyShortcut.from(keyCode: kVK_F5, flags: [.option], characters: nil)?.key == "F5"
              && KeyShortcut(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey | cmdKey, key: "D").isReserved
              && KeyShortcut(keyCode: kVK_ANSI_3, modifiers: controlKey | optionKey | cmdKey, key: "3").isReserved,
              "a recorded shortcut needs ⌃, ⌥ or ⌘ and may not take DockDock's own ⌃⌥⌘ ones")

        // Config: the new settings round-trip, and a config written before them still loads with the defaults.
        var s = DockSettings()
        s.keyboardAccess = false
        s.keyboardShortcut = KeyShortcut(keyCode: kVK_ANSI_J, modifiers: controlKey | cmdKey, key: "J")
        let back = (try? JSONEncoder().encode(s)).flatMap { try? JSONDecoder().decode(DockSettings.self, from: $0) }
        check(back?.keyboardAccess == false && back?.keyboardShortcut == s.keyboardShortcut, "keyboard access settings round-trip through the config")
        let old = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(DockSettings()))) as? [String: Any] ?? [:]
        var legacy = old
        legacy.removeValue(forKey: "keyboardAccess"); legacy.removeValue(forKey: "keyboardShortcut")
        let loaded = (try? JSONSerialization.data(withJSONObject: legacy)).flatMap { try? JSONDecoder().decode(DockSettings.self, from: $0) }
        check(old["keyboardAccess"] != nil && loaded?.keyboardAccess == true && loaded?.keyboardShortcut == .default
              && (try? JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)))?.keyboardShortcut == .default,
              "a config without the keyboard access fields loads with it on and ⌃⌥D")
        let bad = (try? JSONDecoder().decode(DockSettings.self, from: Data(#"{"keyboardShortcut":{"keyCode":"x"},"hotkeysEnabled":false}"#.utf8)))
        check(bad?.keyboardShortcut == .default && bad?.hotkeysEnabled == false, "a damaged shortcut falls back to the default without wiping other settings")

        // Live: a keyboard-selected item keeps an auto-hidden dock out and magnifies as if hovered. Only the
        // dock's state is set (no key window, no events), and it is put back afterwards.
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        if !locked, let app = AppDelegate.shared, let c = app.orderedControllers.first,
           let i = c.state.entries.firstIndex(where: KeyboardNav.isSelectable), c.dock.edge != .floating {
            let id = c.dock.id, before = c.dock
            Store.shared.updateDock(id) { $0.visibility = .autoHide; $0.hideDelay = 0; $0.showDelay = 0 }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            let hiddenBefore = !c.state.visible
            c.state.keyboardID = c.state.entries[i].id
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            let goal = KeyboardNav.restCenter(of: i, entries: c.state.entries, g: c.state.geo)
            let layout = computeLayout(entries: c.state.entries, g: c.state.geo, mag: c.state.mag)
            check(c.state.visible && c.state.mag.inBand && abs(c.state.mag.x - goal) <= 1 && layout.hoveredIndex == i,
                  "a keyboard-selected item brings out an auto-hidden dock and magnifies as if hovered")
            c.state.keyboardID = nil
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            check((!c.state.mag.inBand && (!hiddenBefore || !c.state.visible)) || c.containsMouse(), "the dock lets go again when keyboard mode ends")
            Store.shared.updateDock(id) { $0 = before }
        }
    }
}
