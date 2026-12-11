import AppKit
import CoreGraphics

/// `DockDock --menu-probe <out-dir> [--edge bottom|top|left|right|floating] [--item N] [--option]`
///
/// Opens the real right-click menu of a real dock panel (through `DockController.showContextMenu`, the code a click
/// runs) on this Mac's main screen, measures where the menu's windows really are (window frames, content frames,
/// CGWindowList) and takes a `screencapture` of the strip around the dock, then closes the menu. A tool run: no
/// WindowClearance, nothing is saved, no input events are posted (the click is an `NSEvent` object handed straight
/// to the controller). Prints one block per edge and writes `<out-dir>/<edge>.png`.
enum MenuProbe {
    static var isRequested: Bool { CommandLine.arguments.contains("--menu-probe") }

    private static var edges: [DockEdge] = []
    private static var outDir = ""
    private static var itemPick: Int?
    private static var holdOption = false
    private static var postViaQueue = false

    static func run(_ app: AppDelegate) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--menu-probe"), i + 1 < args.count else { print("usage: --menu-probe <dir>"); exit(2) }
        setvbuf(stdout, nil, _IOLBF, 0)
        outDir = args[i + 1]
        DispatchQueue.global().asyncAfter(deadline: .now() + 75) { print("probe: watchdog, giving up"); fflush(stdout); exit(3) }
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        if let j = args.firstIndex(of: "--edge"), j + 1 < args.count, let e = DockEdge(rawValue: args[j + 1]) { edges = [e] } else { edges = [.bottom, .top, .left, .right, .floating] }
        if let j = args.firstIndex(of: "--item"), j + 1 < args.count { itemPick = Int(args[j + 1]) }
        holdOption = args.contains("--option")
        postViaQueue = args.contains("--queue")
        if let j = args.firstIndex(of: "--bias"), j + 1 < args.count { DockMenuPlacement.probeBias = CGFloat(Double(args[j + 1]) ?? 0) }
        if args.contains("--allitems") { Store.shared.settings.appMenu = AppMenuItem.allCases }
        DockMenuPlacement.settleEnabled = !args.contains("--no-settle")
        if args.contains("--sweep") {
            for sc in NSScreen.screens { print("screen \(sc.localizedName) frame \(NSStringFromRect(sc.frame)) visible \(NSStringFromRect(sc.visibleFrame)) safeTop \(sc.safeAreaInsets.top)") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { MainActor.assumeIsolated { sweep(app) } }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { next(app) } }
    }

    private static var sweepCases: [(top: CGFloat, kind: String)] = [("plain4"), ("windows"), ("recents"), ("alts"), ("all"), ("tall30"), ("tall60"), ("windows12")].flatMap { k in [(CGFloat(300), k), (CGFloat(1000), k)] }

    private static func sweepMenu(_ kind: String) -> NSMenu {
        let m = NSMenu()
        func add(_ t: String, image: Bool = false, alt: Bool = false, enabled: Bool = true) {
            let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            if image { i.image = NSWorkspace.shared.icon(for: .pdf); i.image?.size = NSSize(width: 16, height: 16) }
            if alt { i.isAlternate = true; i.keyEquivalentModifierMask = .option }
            i.isEnabled = enabled
            m.addItem(i)
        }
        func base(withAlt: Bool) {
            let sub = NSMenuItem(title: "Options", action: nil, keyEquivalent: ""); sub.submenu = NSMenu(); sub.submenu?.addItem(withTitle: "Keep in Dock", action: nil, keyEquivalent: "")
            m.addItem(sub); m.addItem(.separator())
            add("Close All Windows"); add("Hide"); if withAlt { add("Hide Others", alt: true) }; add("Quit"); if withAlt { add("Force Quit", alt: true) }
        }
        switch kind {
        case "plain4": base(withAlt: false)
        case "windows": for i in 0..<3 { add("A window title number \(i)") }; m.addItem(.separator()); base(withAlt: false)
        case "windows12": for i in 0..<12 { add("A window title number \(i)") }; m.addItem(.separator()); base(withAlt: true)
        case "recents": add("Recents", enabled: false); for i in 0..<8 { add("Document \(i).pdf", image: true) }; m.addItem(.separator()); base(withAlt: false)
        case "alts": base(withAlt: true)
        case "all": add("Spotify", enabled: false); m.addItem(.separator()); for i in 0..<3 { add("Window \(i)") }; m.addItem(.separator()); add("Recents", enabled: false); for i in 0..<8 { add("Doc \(i).pdf", image: true) }; m.addItem(.separator()); base(withAlt: true)
        case "tall30": for i in 0..<30 { add("Item \(i)") }
        default: for i in 0..<60 { add("Item \(i)") }
        }
        return m
    }

    /// What does AppKit do with the point given to popUp, for plain menus, whatever the dock does?
    @MainActor private static func sweep(_ app: AppDelegate) {
        guard !sweepCases.isEmpty else { exit(0) }
        let cse = sweepCases.removeFirst()
        let menu = sweepMenu(cse.kind)
        let size = menu.size, vis = DockMenuPlacement.visibleSize(menu)
        let t = Timer(timeInterval: 0.6, repeats: false) { _ in
            let ws = NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("PopupMenuWindow") }
            let gl = NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Glass") }
            print("sweep top \(cse.top) \(cse.kind): size \(size.height) visible \(vis.height) -> popup \(ws.map { NSStringFromRect($0.frame) }) glass-content \(gl.map { NSStringFromRect($0.frame.offsetBy(dx: 0, dy: 0)) })")
            menu.cancelTracking()
        }
        RunLoop.main.add(t, forMode: .common)
        menu.popUp(positioning: nil, at: NSPoint(x: 600, y: cse.top), in: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { sweep(app) } }
    }

    @MainActor private static func next(_ app: AppDelegate) {
        guard !edges.isEmpty else { exit(0) }
        let edge = edges.removeFirst()
        guard let c = app.orderedControllers.first else { print("no dock"); exit(1) }
        Store.shared.updateDock(c.dockID) { $0.edge = edge; $0.visibility = .manual }
        c.hotkeyOverride = true
        c.relayout()
        c.state.visible = true
        spin(0.8)
        measure(c, edge: edge) { next(app) }
    }

    @MainActor private static func measure(_ c: DockController, edge: DockEdge, done: @escaping () -> Void) {
        let st = c.state, g = st.geo
        let rest = computeLayout(entries: st.entries, g: g, mag: MagState())
        // The item: a running app (it has the window/quit items), the middle one unless told otherwise.
        let apps = st.entries.indices.filter { if case .running = st.entries[$0].kind { return true } else { return false } }
        let pinnedApps = st.entries.indices.filter { st.entries[$0].pinnedItem?.kind == .app }
        let index = itemPick ?? apps.first ?? pinnedApps.first ?? 0
        var main = rest.left + g.pad
        for j in 0..<index { main += st.entries[j].baseWidth + g.spacing }
        main += st.entries[index].baseWidth / 2
        print("=== edge \(edge.rawValue): item \(index) of \(st.entries.count) (\(st.entries[index].id)), panel \(NSStringFromRect(c.panel.frame)), bar \(NSStringFromRect(c.barRect()))")
        st.hovering = true
        st.mag = MagState(x: main, amount: 1, inBand: true)
        let p = KeyboardNav.windowPoint(ofItem: index, entries: st.entries, g: g, mag: MagState(), edge: edge)
        guard let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: holdOption ? [.option] : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        var theMenu: NSMenu?
        DockMenuPlacement.probeHook = { menu, origin, anchor in
            theMenu = menu
            let size = menu.size
            print("  anchor \(NSStringFromRect(anchor)) requested top-left \(NSStringFromPoint(origin)) menu.size \(NSStringFromSize(size)) visibleSize \(NSStringFromSize(DockMenuPlacement.visibleSize(menu))) items \(menu.items.map { ($0.isAlternate ? "ALT:" : "") + ($0.isSeparatorItem ? "-" : $0.title) })")
            var last = "", n = 0
            let t0 = Date()
            let sampler = Timer(timeInterval: 0.002, repeats: true) { tm in
                n += 1
                if n > 800 { tm.invalidate(); return }
                let ws = NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }.map { w in "\(String(describing: type(of: w)).prefix(6))\(NSStringFromRect(w.frame)) a\(w.alphaValue)" }.joined(separator: " ")
                if ws != last { last = ws; print("  t+\(Int(Date().timeIntervalSince(t0) * 1000))ms \(ws)") }
            }
            RunLoop.main.add(sampler, forMode: .common)
            let t = Timer(timeInterval: 1.2, repeats: false) { _ in
                MainActor.assumeIsolated {
                    report(c, anchor: anchor, edge: edge, requested: origin)
                    theMenu?.cancelTracking()
                }
            }
            RunLoop.main.add(t, forMode: .common)
        }
        let t0 = Date()
        var shown = true
        if postViaQueue {
            // Through the app's own event queue (nothing reaches the system): NSApp.currentEvent is then the click,
            // as in a real right-click, and DockPanel.sendEvent runs the same path.
            NSApp.postEvent(ev, atStart: true)
            while let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.2), inMode: .default, dequeue: true) {
                if e.type == .rightMouseDown { NSApp.sendEvent(e); break }
            }
        } else {
            shown = c.showContextMenu(ev)
        }
        print("  showContextMenu \(shown), event at \(NSStringFromPoint(p)), returned after \(Date().timeIntervalSince(t0))s")
        DockMenuPlacement.probeHook = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { done() }
    }

    @MainActor private static func report(_ c: DockController, anchor: NSRect, edge: DockEdge, requested: NSPoint) {
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        print("  NSApp.windows:")
        var menuFrames: [NSRect] = [], glassVisible: [NSRect] = []
        for w in NSApp.windows where w.isVisible {
            let n = String(describing: type(of: w))
            let cv = w.contentView
            print("    \(n) #\(w.windowNumber) level \(w.level.rawValue) frame \(NSStringFromRect(w.frame)) content \(cv.map { NSStringFromRect($0.frame) } ?? "-") layoutRect \(NSStringFromRect(w.contentLayoutRect)) shadow \(w.hasShadow)")
            if n.contains("PopupMenuWindow") { menuFrames.append(w.frame) }
            if n.contains("GlassEffectWindow"), let c = cv { glassVisible.append(NSRect(x: w.frame.minX + c.frame.minX, y: w.frame.minY + c.frame.minY, width: c.frame.width, height: c.frame.height)) }
        }
        print("  CGWindowList (ours, converted to bottom-left origin):")
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        for w in list where (w[kCGWindowOwnerPID as String] as? Int) == Int(ProcessInfo.processInfo.processIdentifier) {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = NSRect(x: b["X"] ?? 0, y: primaryH - (b["Y"] ?? 0) - (b["Height"] ?? 0), width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            print("    #\(w[kCGWindowNumber as String] ?? "?") layer \(w[kCGWindowLayer as String] ?? "?") \(NSStringFromRect(r)) alpha \(w[kCGWindowAlpha as String] ?? "?")")
        }
        // Gap between the menu's lowest/highest edge and the anchor, from the window frame.
        print("  visible menu rect (glass content) \(glassVisible.map { NSStringFromRect($0) }), popup frame \(menuFrames.map { NSStringFromRect($0) })")
        if let f = glassVisible.first ?? menuFrames.max(by: { $0.height < $1.height }) {
            let gapMeasured: CGFloat
            switch edge {
            case .bottom, .floating: gapMeasured = f.minY - anchor.maxY
            case .top: gapMeasured = anchor.minY - f.maxY
            case .left: gapMeasured = f.minX - anchor.maxX
            case .right: gapMeasured = anchor.minX - f.maxX
            }
            print("  VISIBLE gap to the item: \(gapMeasured) (wanted \(DockMenuPlacement.gap))")
        }
        // The strip around dock + menu.
        let screen = c.panel.screen ?? NSScreen.main ?? NSScreen.screens[0]
        var region = c.panel.frame
        for f in menuFrames { region = region.union(f) }
        region = region.insetBy(dx: -30, dy: -30).intersection(screen.frame)
        let top = NSScreen.screens.first!.frame.maxY - region.maxY
        let png = "\(outDir)/\(edge.rawValue).png"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-R", "\(Int(region.minX)),\(Int(top)),\(Int(region.width)),\(Int(region.height))", png]
        try? p.run()
        p.waitUntilExit()
        print("  screencapture \(p.terminationStatus == 0 ? "ok" : "FAILED") region \(NSStringFromRect(region)) -> \(png)")
        fflush(stdout)
    }

    private static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }
}
