import AppKit

/// `DOCKDOCK_SUPPORT_DIR=/tmp/x DockDock --selftest` runs the multi-dock operations (add, duplicate, disable,
/// delete, move items between docks, per-dock profiles) against a throwaway config and exits 0/1.
/// It never touches the macOS Dock and refuses to run on the real config folder.
enum SelfTest {
    static var isRequested: Bool { CommandLine.arguments.contains("--selftest") }

    static func run(_ app: AppDelegate) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = [env["DOCKDOCK_SUPPORT_DIR"], env["HAVN_SUPPORT_DIR"]].compactMap({ $0 }).first(where: { !$0.isEmpty }) else {
            print("selftest: set DOCKDOCK_SUPPORT_DIR to a throwaway folder")
            exit(2)
        }
        let store = Store.shared
        var failures = 0
        func check(_ ok: Bool, _ msg: String) {
            print(ok ? "ok    \(msg)" : "FAIL  \(msg)")
            fflush(stdout)   // piped output is block-buffered; a crash must not lose the lines before it
            if !ok { failures += 1 }
        }
        /// A locked screen stops the docks' frame loop, so checks about what a dock shows can't pass. They're
        /// reported as skipped instead of failed: run the self-test again with the screen unlocked.
        let screenLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
            || SelfTestPerf.isCI
        if SelfTestPerf.isCI {
            print("note  CI: skipped on purpose (they need a real display and a quiet machine, and run on developer Macs):")
            print("note    - idle-budget checks (SelfTestPerf: frames, CPU and wakeups of idle docks)")
            print("note    - gallery idle check (SelfTestGallery.idle)")
            print("note    - checks that need the docks to draw (checkLive): reported as skip if they fail")
        } else if screenLocked { print("note  screen is locked: checks that need the docks to draw are skipped") }
        func checkLive(_ ok: Bool, _ msg: String) {
            if screenLocked && !ok { print("skip  \(msg) (screen locked)") } else { check(ok, msg) }
        }
        func enabledIDs() -> Set<UUID> { Set(store.config.docks.filter(\.enabled).map(\.id)) }
        /// Sweeps the pointer 1 pt at a time along the whole bar (main axis) and measures how the bar moves.
        /// worst = largest step of the bar's start between neighbouring pointer positions; offCentre = how far the
        /// bar's middle strays from its resting middle; startMoves = how far its start strays from rest.
        func sweep(_ c: DockController) -> (worst: CGFloat, offCentre: CGFloat, startMoves: CGFloat, endMoves: CGFloat,
                                             grow: (min: CGFloat, max: CGFloat)) {
            let g = c.state.geo, entries = c.state.entries
            let mid = g.baseStart + g.baseLength / 2
            var worst: CGFloat = 0, offCentre: CGFloat = 0, startMoves: CGFloat = 0, endMoves: CGFloat = 0
            var grow: (min: CGFloat, max: CGFloat) = (.infinity, 0)
            var prev: CGFloat?
            for x in stride(from: g.baseStart, through: g.baseStart + g.baseLength, by: 1) {
                let lay = computeLayout(entries: entries, g: g, mag: MagState(x: x, amount: 1, inBand: true))
                let w = zip(entries, lay.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 }
                    + g.spacing * CGFloat(max(0, entries.count - 1)) + g.pad * 2
                if let p = prev { worst = max(worst, abs(lay.left - p)) }
                prev = lay.left
                offCentre = max(offCentre, abs(lay.left + w / 2 - mid))
                startMoves = max(startMoves, abs(lay.left - g.baseStart))
                endMoves = max(endMoves, abs(lay.left + w - (g.baseStart + g.baseLength)))
                grow = (min(grow.min, w - g.baseLength), max(grow.max, w - g.baseLength))
            }
            return (worst, offCentre, startMoves, endMoves, grow)
        }
        // Layout rounds to device pixels: on a 1× display (a CI runner's virtual screen) that is a whole point, so
        // the half-pixel rounding steps these checks allow on a Retina screen are twice as large.
        func slack(_ c: DockController) -> CGFloat { max(1, 2 / max(1, c.state.geo.backingScale)) }
        func controllersMatch() -> Bool { Set(app.controllers.keys) == enabledIDs() }
        var steps: [() -> Void] = []
        func next() {
            guard !steps.isEmpty else {
                store.save()
                let data = (try? Data(contentsOf: Store.configURL)) ?? Data()
                let reread = try? JSONDecoder().decode(Config.self, from: data)
                check(reread?.docks == store.config.docks, "config round-trips through config.json")
                print(failures == 0 ? "selftest: PASS" : "selftest: \(failures) failure(s)")
                exit(failures == 0 ? 0 : 1)
            }
            let s = steps.removeFirst()
            s()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: next)
        }

        let first = store.config.docks[0].id
        let firstProfile = store.profile(forDock: first).id
        let startCount = store.config.docks.count
        var added = UUID(), dup = UUID()
        weak var dupController: DockController?

        // The timing group (see SelfTestPerf.Group): only the idle-budget checks, on a fresh config.
        if SelfTestPerf.group == .timing {
            steps.append { SelfTestPerf.run(check); SelfTestGallery.runIdle(check) }
            DispatchQueue.main.async(execute: next)
            return
        }
        steps.append {
            check(controllersMatch(), "one controller per enabled dock at launch (\(app.controllers.count))")
        }
        steps.append {
            added = store.addDock()
        }
        steps.append {
            let d = store.dock(added)
            check(store.config.docks.count == startCount + 1, "addDock adds a dock")
            check(controllersMatch(), "new dock gets its own panel")
            check(app.controllers[added]?.panel.isVisible == true || app.controllers[added]?.offScreen == true, "new dock panel is on screen")
            check(store.profile(forDock: added).id != firstProfile || store.config.profiles.count >= 9, "new dock shows its own profile")
            print("      new dock: \(d.name), \(d.placementSummary)")
            dup = store.duplicateDock(added)
        }
        steps.append {
            check(store.dock(dup).edge != store.dock(added).edge, "duplicate lands on the opposite edge")
            check(store.dock(dup).profileID == store.dock(added).profileID, "duplicate shares the profile")
            check(controllersMatch(), "duplicate gets a panel")
            dupController = app.controllers[dup]
            // Each dock keeps its own profile selection.
            store.setProfile(firstProfile, forDock: dup)
            check(store.profile(forDock: dup).id == firstProfile && store.profile(forDock: added).id != firstProfile,
                  "profile choice is per dock")
            // Move an item from one dock's profile to another's.
            if let item = store.profile(forDock: added).items.first {
                store.moveItem(item.id, toDock: first, before: nil)
                check(store.profile(forDock: first).items.contains { $0.id == item.id }
                      && !store.profile(forDock: added).items.contains { $0.id == item.id }, "moveItem moves between docks")
                store.moveItem(item.id, toDock: added, before: store.profile(forDock: added).items.first?.id)
                check(store.profile(forDock: added).items.first?.id == item.id, "moveItem moves it back to the front")
            }
            store.updateDock(added) { $0.enabled = false }
        }
        steps.append {
            check(app.controllers[added] == nil && controllersMatch(), "turning a dock off removes its panel")
            store.updateDock(added) { $0.enabled = true }
        }
        steps.append {
            check(app.controllers[added] != nil && controllersMatch(), "turning it back on restores the panel")
            store.deleteDock(dup)
        }
        steps.append {
            check(store.dockConfig(dup) == nil && controllersMatch(), "deleteDock removes the dock and its panel")
            check(dupController == nil, "deleted dock's controller is released (no retain cycle)")
            let before = store.profile(forDock: first).id
            store.switchProfile(dock: added, offset: 1)
            check(store.profile(forDock: first).id == before, "switching profile in one dock leaves the others alone")
            let overrides = app.orderedControllers.map(\.hotkeyOverride)
            app.toggleAllDocks()
            check(zip(overrides, app.orderedControllers.map(\.hotkeyOverride)).allSatisfy { $0 != $1 }, "⌃⌥⌘D toggles every dock")
            app.toggleAllDocks()
            store.deleteDock(added)
        }
        // Floating docks.
        let original = store.dock(first)
        steps.append {
            store.updateDock(first) { $0.edge = .floating; $0.visibility = .autoHide; $0.floatPositions = [:] }
        }
        steps.append {
            guard let c = app.controllers[first], let screen = Displays.screen(for: store.dock(first)) else {
                check(false, "floating dock has a controller"); return
            }
            let vf = screen.visibleFrame
            check(c.state.entries.first.map { if case .grip = $0.kind { return true } else { return false } } ?? false,
                  "floating dock shows a move grip first")
            checkLive(store.dock(first).effectiveVisibility == .always && c.state.visible, "floating + auto-hide behaves as always visible")
            let key = Displays.uuid(screen) ?? "default"
            store.updateDock(first) { $0.floatPositions[key] = FloatPos(x: 0.3, y: 0.5) }
            DispatchQueue.main.async {
                let bar = c.expandedRect()
                let cx = c.panel.frame.minX + c.state.geo.baseStart + c.state.geo.baseLength / 2
                check(abs(cx - (vf.minX + 0.3 * vf.width)) < 2 || c.state.geo.baseLength > vf.width * 0.6,
                      "floating bar centre follows the saved x fraction")
                check(abs(c.panel.frame.minY + c.state.geo.distance - (vf.minY + 0.5 * vf.height)) < 2,
                      "floating bar bottom follows the saved y fraction")
                check(vf.insetBy(dx: -1, dy: -1).contains(NSPoint(x: bar.midX, y: bar.minY)), "floating bar is on screen")
                store.updateDock(first) { $0.floatPositions[key] = FloatPos(x: 7, y: -3) }
            }
        }
        steps.append {
            guard let c = app.controllers[first], let screen = Displays.screen(for: store.dock(first)) else { return }
            let vf = screen.visibleFrame
            let left = c.panel.frame.minX + c.state.geo.baseStart
            check(left >= vf.minX && left + c.state.geo.baseLength <= vf.maxX + 1 && c.panel.frame.minY + c.state.geo.distance >= vf.minY,
                  "off-screen positions are clamped onto the display")
            store.updateDock(first) { $0.floatPositions = [:] }
            check(store.dock(first).floatPositions.isEmpty, "Reset Position clears saved positions")
        }
        steps.append {
            // Hovering: moving the cursor 1 pt must never drag the whole bar along with it.
            guard let c = app.controllers[first] else { return }
            let r = sweep(c)
            // Steps of up to 1 pt are half-pixel rounding of the magnified icons, not sliding. The bar
            // grows on both sides around a fixed centre; how much depends on what is under the cursor.
            check(r.worst <= 1.01 * slack(c), "no jumps while hovering (largest step per pt: \(r.worst))")
            check(r.offCentre <= 1, "bar stays centred while hovering (max off-centre \(r.offCentre) pt; "
                  + "grows \(Int(r.grow.min))–\(Int(r.grow.max)) pt)")
            store.updateDock(first) { $0 = original }
        }
        steps.append {
            check(store.dock(first) == original && controllersMatch(), "dock restored after floating test")
            check(WidgetKind.nowPlaying.category == "Mac" && WidgetKind.allCases.contains(.nowPlaying),
                  "Now Playing is in the widget gallery")
            // Vertical docks get a wide widget too, to exercise a bar thicker than the icons.
            store.add(.widget(.nowPlaying), toDock: first)
            store.updateDock(first) { $0.edge = .left; $0.align = .center; $0.visibility = .always }
        }
        // Vertical docks: same invariants as the horizontal bar, along the screen's height.
        for edge in [DockEdge.left, .right] {
            if edge == .right {
                steps.append { store.updateDock(first) { $0.edge = .right; $0.align = .center } }
            }
            steps.append {
                guard let c = app.controllers[first], let screen = Displays.screen(for: store.dock(first)) else {
                    check(false, "\(edge.title) dock has a controller"); return
                }
                let g = c.state.geo, sf = screen.frame, vf = screen.visibleFrame, f = c.panel.frame, bar = c.barRect()
                let name = edge.title.lowercased()
                checkLive(g.vertical && c.state.visible, "\(name) dock lays its items out vertically and is showing")
                check(sf.insetBy(dx: -1, dy: -1).contains(f) && f.minY >= vf.minY - 1 && f.maxY <= vf.maxY + 1,
                      "\(name) dock panel is within the screen, below the menu bar (\(Int(f.width))×\(Int(f.height)))")
                let atEdge = edge == .left ? abs(bar.minX - (sf.minX + g.distance)) : abs(bar.maxX - (sf.maxX - g.distance))
                check(atEdge <= 1, "\(name) dock bar sits \(Int(g.distance)) pt from the \(name) screen edge")
                check(abs(bar.midY - vf.midY) <= 1.5 || bar.height > vf.height - 30,
                      "\(name) dock bar is centred on the screen's height (off by \(abs(bar.midY - vf.midY)) pt)")
                let wide = c.state.entries.filter { $0.pinnedItem?.widget == .nowPlaying }
                check(!wide.isEmpty && wide.allSatisfy { $0.cross <= g.size * 2 + 0.5 } && g.crossSize > g.size && g.crossSize <= g.size * 2 + 0.5,
                      "\(name) dock: bar is as thick as the widest item, widgets capped at 2× icon size (across \(Int(g.crossSize)) pt, icons \(Int(g.size)) pt)")
                check(f.insetBy(dx: -1, dy: -1).contains(c.expandedRect()), "\(name) dock hover area stays inside its panel")
                let r = sweep(c)
                check(r.worst <= 1.01 * slack(c), "\(name) dock: no jumps while hovering (largest step per pt: \(r.worst))")
                check(r.offCentre <= 1, "\(name) dock: bar stays centred while hovering (max off-centre \(r.offCentre) pt; "
                      + "grows \(Int(r.grow.min))–\(Int(r.grow.max)) pt)")
                store.updateDock(first) { $0.align = .leading }
            }
            steps.append {
                guard let c = app.controllers[first], let screen = Displays.screen(for: store.dock(first)) else { return }
                let vf = screen.visibleFrame, bar = c.barRect(), r = sweep(c)
                let name = edge.title.lowercased()
                check(abs(bar.maxY - (vf.maxY - 8)) <= 1, "\(name) dock aligned Top hangs 8 pt below the menu bar")
                check(r.startMoves <= 0.5, "\(name) dock aligned Top: its top end never moves while hovering (\(r.startMoves) pt)")
                store.updateDock(first) { $0.align = .trailing }
            }
            steps.append {
                guard let c = app.controllers[first], let screen = Displays.screen(for: store.dock(first)) else { return }
                let vf = screen.visibleFrame, bar = c.barRect(), r = sweep(c)
                let name = edge.title.lowercased()
                check(abs(bar.minY - (vf.minY + 8)) <= 1, "\(name) dock aligned Bottom sits 8 pt above the screen bottom")
                check(r.endMoves <= 1, "\(name) dock aligned Bottom: its bottom end never moves while hovering (\(r.endMoves) pt)")
                // Anchored at its bottom end, the whole growth shows at the top end: near the bar's ends the wave
                // enters or leaves the bar, so the length changes up to ~1 pt per pt, plus half-pixel rounding.
                check(r.worst <= 1.51 * slack(c), "\(name) dock aligned Bottom: no jumps while hovering (\(r.worst))")
            }
        }
        // Hover effects on a bottom dock.
        steps.append {
            if let w = store.profile(forDock: first).items.last(where: { $0.widget == .nowPlaying }) { store.remove(w.id) }
            store.updateDock(first) { $0 = original; $0.visibility = .always; $0.hoverEffect = .zoom }
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            let g = c.state.geo, entries = c.state.entries, r = sweep(c)
            check(r.worst <= 1.01 * slack(c) && r.offCentre <= 1, "Zoom: no jumps and stays centred (step \(r.worst), off-centre \(r.offCentre))")
            // Pointer on the middle of an app icon: only that icon is bigger.
            var x = g.baseStart + g.pad, probe: (Int, CGFloat)?
            for (i, e) in entries.enumerated() {
                if probe == nil, i > 0, e.magnifies, e.baseWidth == g.size { probe = (i, x + e.baseWidth / 2) }
                x += e.baseWidth + g.spacing
            }
            if let (i, px) = probe {
                let lay = computeLayout(entries: entries, g: g, mag: MagState(x: px, amount: 1, inBand: true))
                let grown = lay.scales.indices.filter { lay.scales[$0] > 1.001 }
                check(grown == [i] && abs(lay.scales[i] - g.magSize / g.size) < 0.02, "Zoom: only the icon under the pointer grows")
            }
            store.updateDock(first) { $0.hoverEffect = .lift }
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            let g = c.state.geo, entries = c.state.entries
            var flat = true, highest: CGFloat = 0
            for x in stride(from: g.baseStart, through: g.baseStart + g.baseLength, by: 1) {
                let lay = computeLayout(entries: entries, g: g, mag: MagState(x: x, amount: 1, inBand: true))
                flat = flat && lay.left == g.baseStart && lay.scales.allSatisfy { $0 == 1 }
                highest = max(highest, lay.lifts.max() ?? 0)
            }
            check(flat, "Lift: icons never grow and the bar never moves")
            check(abs(highest - (g.magSize - g.size)) <= 1, "Lift: the icon under the pointer rises \(Int(highest)) pt (magnified size − icon size)")
            store.updateDock(first) { $0.hoverEffect = .wave; $0.waveWidth = 4.5 }
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            let r = sweep(c)
            check(r.worst <= 1.01 * slack(c) && r.offCentre <= 1, "Wide wave (4.5×): no jumps and stays centred (step \(r.worst), off-centre \(r.offCentre))")
            store.updateDock(first) { $0.hoverEffect = .none }
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            let g = c.state.geo
            let lay = computeLayout(entries: c.state.entries, g: g, mag: MagState(x: g.baseStart + g.baseLength / 2, amount: 1, inBand: true))
            check(lay.scales.allSatisfy { $0 == 1 } && lay.lifts.isEmpty && lay.hoveredIndex != nil,
                  "None: nothing grows, but the hovered item is still found (for its label)")
            store.updateDock(first) { $0 = original }
        }
        steps.append {
            check(store.dock(first) == original && controllersMatch(), "dock restored after vertical and hover-effect tests")
            // Older configs without the new keys keep today's look and behaviour.
            let empty = "{}".data(using: .utf8)!
            let dock = try? JSONDecoder().decode(DockConfig.self, from: empty)
            check(dock.map { $0.hoverEffect == .wave && $0.waveWidth == 2.7 && $0.hoverSpeed == 1 && $0.indicatorStyle == .dot
                && $0.bounceOnLaunch && $0.showAnimation == .slide && $0.showAnimationSpeed == 1 && $0.edge == .bottom } ?? false,
                  "old dock configs decode with today's hover, indicator and animation defaults")
            let theme = try? JSONDecoder().decode(Theme.self, from: empty)
            check(theme.map { $0.showBorder && $0.iconSaturation == 1 && $0.iconBrightness == 0 } ?? false,
                  "old themes decode with border on and unchanged icon colours")
            let settings = try? JSONDecoder().decode(DockSettings.self, from: empty)
            check(settings.map { $0.windowPreviews && $0.windowPreviewDelay == 1.0 } ?? false, "window previews default to on after 1.0 s")
            check(settings.map { !$0.showProfileSwitcher && $0.uiRevision == 0 } ?? false && !DockSettings().showProfileSwitcher
                  && DockSettings.currentRevision >= 3 && Store.shared.settings.uiRevision == DockSettings.currentRevision,
                  "profile buttons above the Dock are off by default, and older configs are moved to revision 3 (buttons off)")
            // Keep windows clear of an always-visible dock (pure geometry; the live service never runs in tests).
            let scr = CGRect(x: 0, y: 0, width: 1728, height: 1117), vis = CGRect(x: 0, y: 0, width: 1728, height: 1084)
            let bottomZ = ClearanceZone(screen: scr, visible: vis, edge: .bottom, boundary: 87)
            let leftZ = ClearanceZone(screen: scr, visible: vis, edge: .left, boundary: 80)
            let rightZ = ClearanceZone(screen: scr, visible: vis, edge: .right, boundary: 1648)
            let topZ = ClearanceZone(screen: scr, visible: vis, edge: .top, boundary: 1000)
            func adj(_ r: CGRect, _ z: [ClearanceZone]) -> CGRect? { WindowClearanceMath.adjusted(r, zones: z) }
            check(adj(CGRect(x: 0, y: 0, width: 864, height: 542), [bottomZ]) == CGRect(x: 0, y: 87, width: 864, height: 455)
                  && adj(vis, [bottomZ]) == CGRect(x: 0, y: 87, width: 1728, height: 997),
                  "snapped and maximised windows end just above an always-visible bottom Dock")
            // Windows that float over the Dock (placed, dragged or restored there) are slid out of it, keeping their size.
            check(adj(CGRect(x: 100, y: 40, width: 800, height: 600), [bottomZ]) == CGRect(x: 100, y: 87, width: 800, height: 600)
                  && adj(CGRect(x: 100, y: -50, width: 800, height: 600), [bottomZ]) == CGRect(x: 100, y: 87, width: 800, height: 600)
                  && adj(CGRect(x: 0, y: 0, width: 800, height: 200), [bottomZ]) == CGRect(x: 0, y: 87, width: 800, height: 200)
                  && adj(CGRect(x: 0, y: 87, width: 864, height: 997), [bottomZ]) == nil,
                  "windows behind or partly past an always-visible Dock are moved above it, and ones already clear are left alone")
            check(adj(CGRect(x: 1728, y: 0, width: 960, height: 1080), [bottomZ]) == nil
                  && adj(CGRect(x: 0, y: 100, width: 864, height: 984),
                         [ClearanceZone(screen: scr, visible: CGRect(x: 0, y: 100, width: 1728, height: 984), edge: .bottom, boundary: 87)]) == nil,
                  "windows on another display, or above a visible macOS Dock, are left alone")
            check(adj(scr, [bottomZ]) == nil && adj(scr, [bottomZ, leftZ]) == nil && adj(scr, [topZ]) == nil,
                  "a window over the whole display (a borderless full-screen game) is never trimmed")
            check(adj(vis, [leftZ]) == CGRect(x: 80, y: 0, width: 1648, height: 1084)
                  && adj(CGRect(x: 864, y: 0, width: 864, height: 1084), [rightZ]) == CGRect(x: 864, y: 0, width: 784, height: 1084)
                  && adj(CGRect(x: 0, y: 542, width: 864, height: 542), [topZ]) == CGRect(x: 0, y: 542, width: 864, height: 458)
                  && adj(vis, [bottomZ, leftZ]) == CGRect(x: 80, y: 87, width: 1648, height: 997),
                  "left, right and top Docks trim their own edge, and two Docks both apply")
            let axRect = WindowClearanceMath.appKitFrame(axPosition: CGPoint(x: 10, y: 33), size: CGSize(width: 800, height: 600), primaryTop: 1117)
            check(axRect == CGRect(x: 10, y: 484, width: 800, height: 600)
                  && WindowClearanceMath.axPosition(of: axRect, primaryTop: 1117) == CGPoint(x: 10, y: 33)
                  && (try? JSONDecoder().decode(DockConfig.self, from: empty))?.keepWindowsClear == true,
                  "Accessibility frames convert both ways, and docks keep windows clear by default")
            // Full screen (pure geometry; the live watch never runs in tests). Window-list coordinates: top-left origin.
            let notchScreen = FullScreenWatch.Screen(id: 1, bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117), top: 32)
            let flatScreen = FullScreenWatch.Screen(id: 2, bounds: CGRect(x: 1728, y: 0, width: 1920, height: 1080), top: 0)
            check(FullScreenWatch.match(CGRect(x: 0, y: 0, width: 1728, height: 1117), notchScreen) == .covers
                  && FullScreenWatch.match(CGRect(x: 1728, y: 0, width: 1920, height: 1080), flatScreen) == .covers
                  && FullScreenWatch.match(CGRect(x: 0, y: 32, width: 1728, height: 1085), notchScreen) == .belowTop
                  && FullScreenWatch.match(CGRect(x: 1728, y: 25, width: 1920, height: 1055), flatScreen) == .none
                  && FullScreenWatch.match(CGRect(x: 0, y: 33, width: 1694, height: 1084), notchScreen) == .none
                  && FullScreenWatch.match(CGRect(x: 0, y: 0, width: 1728, height: 1117), flatScreen) == .none
                  && !FullScreenWatch.shared.covers(NSScreen.main)
                  && FullScreenWatch.match(CGRect(x: 1728, y: 30, width: 1920, height: 1050),
                                           FullScreenWatch.Screen(id: 3, bounds: CGRect(x: 1728, y: 0, width: 1920, height: 1080), top: 30)) == .belowTop,
                  "full screen: whole-display windows count, windows below the notch or a visible menu bar are asked about, others are ignored")
            typealias FW = FullScreenWatch.Window
            let fsDesktop = FW(pid: 10, owner: "Finder", layer: FullScreenWatch.desktopIconLayer, frame: notchScreen.bounds)
            let fsBackdrop = FW(pid: 30, owner: "WindowManager", layer: FullScreenWatch.backdropLayer, frame: notchScreen.bounds)
            let fsBig = FW(pid: 20, owner: "Google Chrome", layer: 0, frame: CGRect(x: 0, y: 33, width: 1728, height: 1084))
            func fsDecide(_ ws: [FW], _ seen: inout Set<CGDirectDisplayID>, ax: Bool = false) -> Set<CGDirectDisplayID> {
                FullScreenWatch.decide(ws, [notchScreen], desktopSeen: &seen) { _ in ax }
            }
            var fsSeen = Set<CGDirectDisplayID>(), fsNever = Set<CGDirectDisplayID>(), fsNever2 = Set<CGDirectDisplayID>()
            check(fsDecide([fsBig, fsDesktop], &fsSeen).isEmpty && fsDecide([fsBig], &fsSeen) == [1]
                  && fsDecide([fsDesktop], &fsSeen).isEmpty
                  && fsDecide([fsBackdrop, fsBig], &fsNever) == [1] && fsDecide([fsBig], &fsNever).isEmpty
                  && fsDecide([fsBig], &fsNever2, ax: true) == [1],
                  "full screen below the notch: a gone desktop or a full-screen backdrop counts without Accessibility, a maximized window doesn't")
            // Right-click menus open beside the item, away from the screen edge, centred on it and kept on screen.
            let icon = NSRect(x: 500, y: 0, width: 60, height: 80), menuSize = NSSize(width: 200, height: 120)
            let screenB = NSRect(x: 0, y: 0, width: 1728, height: 1085)
            let gap = DockMenuPlacement.gap
            let mBottom = DockMenuPlacement.origin(anchor: icon, size: menuSize, edge: .bottom, bounds: screenB)
            let mLeft = DockMenuPlacement.origin(anchor: NSRect(x: 0, y: 400, width: 70, height: 60), size: menuSize, edge: .left, bounds: screenB)
            let mRight = DockMenuPlacement.origin(anchor: NSRect(x: 1658, y: 400, width: 70, height: 60), size: menuSize, edge: .right, bounds: screenB)
            let mTop = DockMenuPlacement.origin(anchor: NSRect(x: 500, y: 1005, width: 60, height: 80), size: menuSize, edge: .top, bounds: screenB)
            let mCorner = DockMenuPlacement.origin(anchor: NSRect(x: 0, y: 0, width: 40, height: 80), size: menuSize, edge: .bottom, bounds: screenB)
            check(mBottom == NSPoint(x: 430, y: 80 + gap + 120) && mLeft == NSPoint(x: 70 + gap, y: 490)
                  && mRight == NSPoint(x: 1658 - gap - 200, y: 490) && mTop == NSPoint(x: 430, y: 1005 - gap)
                  && mCorner.x == 4,
                  "right-click menus open beside the item, away from the screen edge, and stay on screen")
            let altMenu = NSMenu()
            altMenu.addItem(withTitle: "Quit", action: nil, keyEquivalent: "")
            let alt = NSMenuItem(title: "Force Quit with a much longer title", action: nil, keyEquivalent: "")
            alt.isAlternate = true
            alt.keyEquivalentModifierMask = .option
            altMenu.addItem(alt)
            let withAlt = altMenu.size, visible = DockMenuPlacement.visibleSize(altMenu)
            check(visible.height < withAlt.height && altMenu.items.count == 2 && altMenu.items[1] === alt
                  && DockMenuWindows.title(String(repeating: "x", count: 80), minimized: true).count == 2 + 58,
                  "menu placement measures without ⌥ alternates and puts them back; long window titles are shortened")
            // Feature checks live in their own files (SelfTestStacks.swift and so on).
            SelfTestStacks.run(check)
            SelfTestKeyboard.run(check)
            SelfTestPreviews.run(check)
            SelfTestThemes.run(check)
            SelfTestIntellihide.run(check)
            SelfTestClearance.run(check)
            SelfTestWMCompat.run(check)
            SelfTestPopupClearance.run(check)
            SelfTestReview.run(check)
            SelfTestPerf.run(check)
            SelfTestOnboarding.run(check)
            SelfTestWidgets.run(check)
            SelfTestMotion.run(check)
            SelfTestAppWidgets.run(check)
            SelfTestProfileStrip.run(check)
            SelfTestRecents.run(check)
            SelfTestMenuPlacement.run(check)
            SelfTestSystemDock.run(check)
            SelfTestRobustness.run(check)
            SelfTestGallery.run(check)
            SelfTestSettings.run(check)
            SelfTestFullScreen.run(check)
            SelfTestNative.run(check)
            SelfTestTransient.run(app, check)
            SelfTestGeometry.run(check)
            SelfTestWidgetSpacing.run(check)
            // Updates: version order, and only the release's own zip on github.com is accepted.
            check(Updater.isNewer("2.10", than: "2.9") && Updater.isNewer("2.1.1", than: "2.1") && !Updater.isNewer("2.1", than: "2.1.0")
                  && !Updater.isNewer("2.0", than: "2.1") && Updater.isNewer("3", than: "2.99"),
                  "update versions compare by number (2.10 is newer than 2.9)")
            func releaseJSON(_ host: String, _ name: String) -> Data {
                let asset: [String: Any] = ["name": name, "browser_download_url": "https://\(host)/a/DockDock-2.2.zip",
                                            "digest": "sha256:ABCDEF"]
                let release: [String: Any] = ["tag_name": "v2.2", "html_url": "https://github.com/x/y/releases/tag/v2.2",
                                              "body": "## New\n- **Menus** above icons", "assets": [asset]]
                return (try? JSONSerialization.data(withJSONObject: release)) ?? Data()
            }
            let rel = Updater.parseRelease(releaseJSON("github.com", "DockDock-2.2.zip"))
            check(rel?.version == "2.2" && rel?.sha256 == "abcdef" && rel?.zip.host == "github.com"
                  && Updater.parseRelease(releaseJSON("evil.example", "DockDock-2.2.zip")) == nil
                  && Updater.parseRelease(releaseJSON("github.com", "Other-2.2.zip")) == nil
                  && Updater.plainNotes(rel?.notes ?? "") == "New\n• Menus above icons"
                  && Updater.plainNotes("- one\n\n## Install\n1. Download it") == "• one",
                  "update release: the DockDock zip on github.com with its digest; other hosts and files are refused")
            let left = try? JSONDecoder().decode(DockConfig.self, from: #"{"edge":"left","hoverEffect":"lift"}"#.data(using: .utf8)!)
            check(left?.edge == .left && left?.hoverEffect == .lift && DockEdge(rawValue: "right") == .right,
                  "edges decode from \"left\" / \"right\"")
            var item = DockItem.app("/System/Library/CoreServices/Finder.app")
            item.config = ["tint": "#FF8000", "label": "  My Finder "]
            check(item.tint.map { abs($0.r - 1) < 0.001 && abs($0.g - 128.0 / 255) < 0.001 && $0.b == 0 } ?? false
                  && item.customLabel == "My Finder" && item.tint?.hexString == "#FF8000",
                  "item tint (#RRGGBB) and custom label are read from the item config")
            var preset = DockConfig()
            preset.apply(.large)
            check(DockSizePreset.matching(preset) == .large && DockSizePreset.matching(DockConfig()) == .medium,
                  "size presets set and recognise icon size, magnified size and spacing")
            preset.spacing += 1
            check(DockSizePreset.matching(preset) == .custom, "edited sizes show as Custom")
        }
        // Jiggle mode (edit on screen).
        steps.append {
            let j = JiggleMode.shared
            j.begin()
            check(j.active && j.hasMonitors, "Edit on Screen starts with its Esc / click-elsewhere monitors")
            j.end()
            check(!j.active && !j.hasMonitors && j.editing == nil, "Done ends it and removes the monitors")
            store.updateDock(first) { $0.visibility = .manual; $0.showDelay = 0; $0.hideDelay = 0 }
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            checkLive(!c.state.visible, "a manual dock is hidden before editing")
            JiggleMode.shared.beginWithoutMonitors()
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            checkLive(c.state.visible && c.state.mag.amount == 0 && !c.state.mag.inBand,
                  "editing on screen brings out a hidden dock, with magnification paused")
            let before = store.profile(forDock: first).items.count
            let calc = "/System/Applications/Calculator.app"
            JiggleMode.shared.keep(path: calc, inDock: first)
            let items = store.profile(forDock: first).items
            let added = items.first { $0.path == calc }
            JiggleMode.shared.keep(path: calc, inDock: first)
            check(items.count == before + 1 && added != nil && store.profile(forDock: first).items.count == before + 1,
                  "+ keeps a running app in this dock (once)")
            if let added {
                JiggleMode.shared.editing = added.id
                JiggleMode.shared.remove(added.id)
            }
            check(store.profile(forDock: first).items.count == before && JiggleMode.shared.editing == nil,
                  "× removes the item and closes its editor")
            check(jiggleItemName(.app(calc)) == "Calculator" && jiggleItemName(DockItem(kind: .separator)) == "Separator",
                  "the quick editor names apps without .app")
            JiggleMode.shared.end()
        }
        steps.append {
            guard let c = app.controllers[first] else { return }
            checkLive(!JiggleMode.shared.active && !c.state.visible, "after editing, a manual dock hides again")
            store.updateDock(first) { $0 = original }
        }
        // Icon styling: shape, shadow style, reflection, and per-icon saturation / brightness.
        steps.append {
            let old = try? JSONDecoder().decode(Theme.self, from: #"{"iconShadow":true}"#.data(using: .utf8)!)
            let plain = try? JSONDecoder().decode(Theme.self, from: "{}".data(using: .utf8)!)
            check(old?.iconShadowStyle == .soft && plain?.iconShadowStyle == IconShadowStyle.none
                  && plain?.iconShape == .original && plain?.iconReflection == false,
                  "old themes keep their icon shadow (as Soft); new icon options start off")
            var t = Theme()
            t.iconShadowStyle = .glow
            let on = t.iconShadow
            t.iconShadowStyle = .none
            check(on && !t.iconShadow, "the shadow style keeps the old on/off flag in step")
            t.iconShape = .circle; t.iconReflection = true; t.iconShadowStyle = .strong
            let back = (try? JSONEncoder().encode(t)).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) }
            check(back?.iconShape == .circle && back?.iconReflection == true && back?.iconShadowStyle == .strong && back?.iconShadow == true,
                  "icon shape, reflection and shadow style round-trip")
            var it = DockItem.app("/System/Applications/Calculator.app")
            it.config = ["saturation": "1.50", "brightness": "-0.3"]
            var wild = it
            wild.config = ["saturation": "9", "brightness": "x"]
            check(it.iconStyle == IconStyle(tint: nil, saturation: 1.5, brightness: -0.3)
                  && wild.iconSaturation == 2 && wild.iconBrightness == 0 && DockItem.separator.iconStyle == IconStyle(),
                  "per-icon saturation and brightness are read (and clamped) from the item config")
            store.add(it, toDock: first)
            let sat = itemColorBinding(it.id, "saturation", neutral: 1, range: 0...2)
            sat.wrappedValue = 0.4
            let stored = store.profile(forDock: first).items.first { $0.id == it.id }?.config?["saturation"]
            sat.wrappedValue = 1
            itemColorBinding(it.id, "brightness", neutral: 0, range: -0.5...0.5).wrappedValue = 0
            let cleared = store.profile(forDock: first).items.first { $0.id == it.id }?.config
            check(stored == "0.40" && cleared == nil, "the sliders write the item config and remove keys set back to neutral")
            store.remove(it.id)
        }
        // New widgets. Read-only on this Mac: nothing here mutes the mic, hides apps, ejects disks or runs a speed test.
        steps.append {
            let new: [WidgetKind] = [.micMute, .soundDevices, .showDesktop, .eject, .inputSource, .calculator, .snippets, .qrCode, .speedTest]
            check(new.allSatisfy { $0.spec != nil && $0.title != $0.rawValue } && WidgetKind.categories.contains("Controls")
                  && [WidgetKind.volume, .darkMode, .keepAwake, .quickActions, .micMute, .eject].allSatisfy { $0.category == "Controls" }
                  && WidgetKind.allCases.allSatisfy { WidgetKind.categories.contains($0.category) },
                  "the new widgets are registered, and the toggles sit in the new Controls category")
            let calc: [(String, Double?)] = [("2+3*4", 14), ("(2+3)×4", 20), ("2^3^2", 512), ("-2^2", -4), ("10/4", 2.5), ("10:4", 2.5),
                                             ("1,5*2", 3), ("1.000.000/1000", 1000), ("1,234.5+0.5", 1235), ("200+15%", 230), ("200-10%", 180),
                                             ("50*10%", 5), ("sqrt(16)+√9", 7), ("2*π/π", 2), ("=7−2", 5), ("1/0", nil), ("2+", nil), ("abc", nil), ("", nil)]
            let wrong = calc.filter { e, want in
                let got = EWCalc.evaluate(e)
                let right = want.map { w in got.map { abs($0 - w) < 1e-9 } ?? false } ?? (got == nil)
                return !right
            }
            check(wrong.isEmpty, "the calculator handles precedence, powers, percent, decimal commas and bad input \(wrong.map(\.0))")
            check(EWCalc.format(1234.5) == "1,234.5" && EWCalc.format(1234.5, grouped: false) == "1234.5" && EWCalc.format(0.1 + 0.2) == "0.3",
                  "calculator results are formatted (and rounded) for display and for copying")
            let day = Date(timeIntervalSince1970: 1_780_000_000)
            let snips = [EWSnippet(title: "Sign-off", text: "Kind regards"), EWSnippet(title: "Day", text: "Today is {date}")]
            check(EWSnippetsModel.decode(EWSnippetsModel.encode(snips)) == snips
                  && EWSnippetsModel.expand("Today is {date}", now: day) == "Today is 28 May 2026" && EWSnippetsModel.expand("plain", now: day) == "plain",
                  "snippets round-trip and fill in {date}")
            check(EWQR.image("https://example.com") != nil && EWQR.image("") == nil
                  && EWQR.image(String(repeating: "x", count: EWQR.maxBytes + 1)) == nil,
                  "QR codes are made for links and refused when empty or too long")
            let speed = EWSpeedModel.parse(#"{"dl_throughput": 312500000, "ul_throughput": 48250000, "base_rtt": 18.4, "responsiveness": 1400}"#.data(using: .utf8)!)
            check(speed.map { abs($0.down - 312.5) < 0.01 && abs($0.up - 48.25) < 0.01 && $0.latency == 18.4 } == true
                  && EWSpeedModel.parse("{}".data(using: .utf8)!) == nil && EWSpeedModel.mbps(312.5) == "313" && EWSpeedModel.mbps(4.25) == "4.2",
                  "speed-test results are read from networkQuality's JSON")
            let teams = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%7d"
            let safe = "https://eur01.safelinks.protection.outlook.com/?url=" + (teams.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") + "&data=x"
            let notes = "Join on your computer\nhttps://aka.ms/JoinTeamsMeeting\n" + teams + "\nMeeting options: https://teams.microsoft.com/meetingOptions/?x=1"
            check(MeetingLink.find(in: [notes]).map { MeetingLink.service($0) == "Teams" && $0.path.contains("meetup-join") } == true
                  && MeetingLink.find(in: [safe]).map { $0.host == "teams.microsoft.com" } == true
                  && MeetingLink.find(in: ["Room 4", "https://us02web.zoom.us/j/123?pwd=x"]).map { MeetingLink.service($0) == "Zoom" } == true
                  && MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]) != nil
                  && MeetingLink.find(in: ["Lunch at https://example.com/menu", "https://aka.ms/JoinTeamsMeeting"]) == nil,
                  "Next Meeting finds Teams (also behind Outlook Safe Links), Zoom and Meet links, and skips other links")
            let apps = [CWShowDesktopModel.AppInfo(pid: 10, regular: true, isHidden: false), CWShowDesktopModel.AppInfo(pid: 11, regular: true, isHidden: true),
                        CWShowDesktopModel.AppInfo(pid: 12, regular: false, isHidden: false), CWShowDesktopModel.AppInfo(pid: 99, regular: true, isHidden: false)]
            check(CWShowDesktopModel.toHide(apps, selfPID: 99) == [10], "Show Desktop hides only visible Dock apps, never DockDock itself")
            check(CWAudio.shortName("MacBook Pro-høyttalere") == "Høyttalere" && CWAudio.shortName("Kari’s AirPods Pro") == "AirPods Pro"
                  && CWAudio.shortName("External Headphones") == "External Headphones",
                  "sound device names are shortened for the tile")
            check(CWInputSource.code(id: "com.apple.keylayout.Norwegian", name: "Norwegian", languages: ["nb"]) == "NO"
                  && CWInputSource.code(id: "com.apple.keylayout.ABC", name: "ABC", languages: ["en"]) == "ABC"
                  && CWInputSource.code(id: "com.apple.inputmethod.Kotoeri.Japanese", name: "Hiragana", languages: ["ja"]) == "JA",
                  "keyboard layouts get short badges")
            // Read-only looks at this Mac.
            let devices = CWAudio.devices()
            let out = CWAudio.defaultDevice(input: false)
            check(devices.isEmpty || out == 0 || devices.contains { $0.id == out && $0.outputs > 0 },
                  "the default sound output is among the listed devices (\(devices.count) found)")
            check(!CWEjectModel.ejectable().contains { $0.url.path == "/" }, "the startup disk is never offered for ejecting")
            let sources = CWInputSourceModel.enabledSources()
            check(!sources.isEmpty && sources.contains { $0.info.id == CWInputSourceModel.currentID() },
                  "the current keyboard layout is among the listed ones (\(sources.map(\.info.name)))")
        }
        steps.append {
            // Apps grouped in an AI Agents widget count as kept in the Dock: not repeated among running apps.
            var dock = store.dock(first)
            dock.showRunning = true
            let me = NSRunningApplication.current
            var group = DockItem.widget(.aiAgents)
            group.config = ["apps": "[\"\(Bundle.main.bundlePath)\"]"]
            func runningCount(_ items: [DockItem]) -> Int {
                buildEntries(dock: dock, profile: Profile(name: "t", items: items), running: [me], size: 48)
                    .filter { if case .running = $0.kind { return true } else { return false } }.count
            }
            check(runningCount([.app("/System/Applications/Calendar.app")]) == 1, "a running app that isn't kept shows among running apps")
            check(runningCount([group]) == 0, "a running app inside AI Agents is not shown again among running apps")
            check(runningCount([.widget(.aiAgents)]) == 1 || AIAgentsWidgetModel.defaults().contains(Bundle.main.bundlePath),
                  "AI Agents with its default apps doesn't hide other running apps")
        }
        steps.append {
            check(store.config.docks.count == startCount && controllersMatch(), "back to the starting docks")
            if store.config.docks.count == 1 {
                store.deleteDock(first)
                check(store.config.docks.count == 1, "the last dock can't be deleted")
            }
        }
        print("selftest: config in \(dir)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next)
    }
}
