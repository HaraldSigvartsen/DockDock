import AppKit

/// Self-test checks for window managers (Loop, Rectangle, macOS tiling) placing windows under an always-visible dock
/// (WindowSettle.swift and the rect rule in WindowClearance.swift). Called from `SelfTest.run`.
///
/// Nothing here touches a real window or Accessibility. A small discrete-event simulator plays the whole decision
/// pipeline of the service against a window manager that writes frames the way Loop does (an eased animation of about
/// 0.3 s, one size write and one position write per step, each its own Accessibility event), against slow apps (Teams in a
/// meeting answers each write late), against apps with a minimum size and against managers that write the final frame
/// again. The simulator uses the service's own pure pieces: the event debounce constant, `ClearancePlan` (settle model,
/// rect rule, tug-of-war guard, no-resize memory) and the same "verify after 0.45 s" follow-up.
enum SelfTestWMCompat {
    // The MacBook of the bug report: 1728 x 1117 points, notch menu bar 33 pt, a dock reserving 91 pt (bar + gap).
    static let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    static let menuBarVisible = CGRect(x: 0, y: 0, width: 1728, height: 1084)
    static let boundary: CGFloat = 91

    static func zone(_ edge: DockEdge = .bottom, visible: CGRect = menuBarVisible) -> ClearanceZone {
        switch edge {
        case .left: return ClearanceZone(screen: screen, visible: visible, edge: .left, boundary: boundary)
        case .right: return ClearanceZone(screen: screen, visible: visible, edge: .right, boundary: screen.maxX - boundary)
        case .top: return ClearanceZone(screen: screen, visible: visible, edge: .top, boundary: visible.maxY - boundary)
        default: return ClearanceZone(screen: screen, visible: visible, edge: .bottom, boundary: boundary)
        }
    }

    /// The app's window. Like Accessibility, a size write keeps the top-left corner; a minimum size is enforced.
    struct FakeWindow {
        var frame: CGRect
        var minSize = CGSize(width: 300, height: 200)
        var resizable = true
        var hasButtons = true

        mutating func setSize(_ s: CGSize) {
            guard resizable else { return }
            let w = max(s.width, minSize.width), h = max(s.height, minSize.height)
            frame = CGRect(x: frame.minX, y: frame.maxY - h, width: w, height: h)
        }
        mutating func setTopLeft(x: CGFloat, top: CGFloat) { frame.origin = CGPoint(x: x, y: top - frame.height) }
    }

    /// How the manager writes: eased steps from the window's frame to `target`, `interval` seconds apart (the app
    /// answers each write late when it is slow), size first or position first, then `again` more writes of the final
    /// frame, `repeatEvery` seconds apart (a manager that checks the result and sets it again).
    struct Manager {
        var target: CGRect
        var duration = 0.3
        var interval = 0.0167
        var sizeFirst = true
        var finalGap = 0.004          // between the size write and the position write of a step
        var again = 0
        var repeatEvery = 0.3
        var keepReapplyingUntil: Double = 0   // re-writes the target after every correction until this time
        /// Loop reads the window back this long after its last write and, when the size isn't the requested one (something
        /// shrank it), puts the smaller window back at the anchor of the requested frame (`WindowEngine.anchoredFrame`:
        /// centred when the target touches both opposite edges). nil: the manager doesn't look.
        var readsBackAfter: Double? = nil
        /// The app posts no Accessibility events at all (some Electron and WebView apps), neither for the manager's writes nor ours.
        var silent = false
    }

    struct Outcome {
        var final: CGRect
        var writes: Int
        var log: [String]
        var backedOff: Bool
        var lastEventTime: Double
    }

    private enum Kind { case managerWrite(isSize: Bool, rect: CGRect), flush(Int), look(Bool), echo, reapply, managerReadBack, scan }
    private struct Item { var t: Double; var seq: Int; var kind: Kind }

    /// Plays the pipeline. `legacy` is DockDock 3.0: every look corrects at once.
    static func play(_ w: FakeWindow, start: CGRect, manager m: Manager, zones: [ClearanceZone], legacy: Bool = false,
                     external: Bool = true, runFor: Double = 12) -> Outcome {
        var win = w
        win.frame = start
        var plan = ClearancePlan()
        plan.settle.actAtOnce = legacy
        var items: [Item] = []
        var seq = 0
        func add(_ t: Double, _ k: Kind) { seq += 1; items.append(Item(t: t, seq: seq, kind: k)) }
        // The manager's animation.
        // Loop's animation lasts 0.3 s whatever the app's speed: a slow app just gets fewer steps, the last one is exact.
        let n = max(1, Int((m.duration / m.interval).rounded(.up)))
        for k in 1...n {
            let p = k == n ? 1 : CGFloat(min(1, Double(k) * m.interval / m.duration))
            let e = 1 - pow(1 - p, 3)
            func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * e).rounded() }
            let r = CGRect(x: lerp(start.minX, m.target.minX), y: lerp(start.minY, m.target.minY),
                           width: lerp(start.width, m.target.width), height: lerp(start.height, m.target.height))
            let t = 0.1 + Double(k) * m.interval
            if m.sizeFirst {
                add(t, .managerWrite(isSize: true, rect: r)); add(t + m.finalGap, .managerWrite(isSize: false, rect: r))
            } else {
                add(t, .managerWrite(isSize: false, rect: r)); add(t + m.finalGap, .managerWrite(isSize: true, rect: r))
            }
        }
        let endT = 0.1 + Double(n) * m.interval
        for j in 1...max(1, m.again) where m.again > 0 {
            let t = endT + Double(j) * m.repeatEvery
            add(t, .managerWrite(isSize: true, rect: m.target)); add(t + m.finalGap, .managerWrite(isSize: false, rect: m.target))
        }
        if let lag = m.readsBackAfter { add(endT + m.finalGap + lag, .managerReadBack) }
        var flushVersion = 0
        var writes = 0, backedOff = false
        var log: [String] = []
        var lastEvent = 0.0
        var recheckDue: Double?
        let wantReapply = m.keepReapplyingUntil

        // The window list is read once a second (FullScreenWatch's scan); the 3.0 behaviour has no such safety net.
        var watch = WindowListWatch()
        if !legacy { var t = 0.37; while t < runFor { add(t, .scan); t += 1.0 } }
        func event(_ t: Double) {   // an Accessibility event: the service debounces for 80 ms
            if m.silent { return }
            lastEvent = t
            flushVersion += 1
            add(t + 0.08, .flush(flushVersion))
        }
        func look(_ t: Double, motion: Bool) {
            let step = plan.look(frame: win.frame, now: t, motion: motion, external: external, zones: zones,
                                 canSize: win.resizable, hasButtons: { win.hasButtons })
            switch step {
            case .wait(let d, _):
                if let due = recheckDue, due > t, due <= t + d + 0.05 { return }
                recheckDue = t + d
                add(t + d, .look(true))
            case .backedOff(let d): add(t + d + 0.05, .look(false))
            case .backOff(let until):
                backedOff = true
                log.append("t=\(String(format: "%.2f", t)) backing off")
                add(until + 0.05, .look(false))
            case .leave, .refused: break
            case .write(let target, let how):
                let old = win.frame
                if abs(target.width - old.width) > 0.5 || abs(target.height - old.height) > 0.5 { win.setSize(target.size) }
                win.setTopLeft(x: target.minX, top: target.maxY)
                writes += 1
                let result = plan.wrote(target: target, from: old, actual: win.frame, now: t)
                log.append("t=\(String(format: "%.2f", t)) \(ClearancePlan.text(old)) -> \(ClearancePlan.text(target)) \(how); \(result)")
                add(t + 0.45, .look(true))        // the service's verify
                add(t + 0.01, .echo)              // our own write makes the app post an event
                if t < wantReapply { add(t + 0.25, .reapply) }
            }
        }
        while let i = items.indices.min(by: { (items[$0].t, items[$0].seq) < (items[$1].t, items[$1].seq) }) {
            let it = items.remove(at: i)
            if it.t > runFor { break }
            switch it.kind {
            case .managerWrite(let isSize, let r):
                if isSize { win.setSize(r.size) } else { win.setTopLeft(x: r.minX, top: r.maxY) }
                event(it.t)
            case .flush(let v): if v == flushVersion { look(it.t, motion: true) }
            case .scan:
                let entry = WindowListWatch.Entry(number: 1, pid: 1, frame: win.frame)
                if !watch.pidsToCheck([entry], zones: zones).isEmpty { add(it.t + 0.05, .look(true)) }
            case .look(let motion): look(it.t, motion: motion)
            case .echo: event(it.t)
            case .managerReadBack:
                let t = m.target, f = win.frame
                if abs(f.width - t.width) > 2 || abs(f.height - t.height) > 2 {
                    let b = zones.first?.visible ?? screen
                    let lead = abs(t.minX - b.minX) <= 2, trail = abs(t.maxX - b.maxX) <= 2
                    let bot = abs(t.minY - b.minY) <= 2, top = abs(t.maxY - b.maxY) <= 2
                    var x = t.midX - f.width / 2, y = t.midY - f.height / 2
                    if lead && !trail { x = t.minX } else if trail && !lead { x = t.maxX - f.width }
                    if bot && !top { y = t.minY } else if top && !bot { y = t.maxY - f.height }
                    x = min(max(x, b.minX), b.maxX - f.width); y = min(max(y, b.minY), b.maxY - f.height)
                    if abs(f.minX - x) > 1 || abs(f.minY - y) > 1 { win.frame.origin = CGPoint(x: x, y: y); event(it.t) }
                }
            case .reapply:
                win.setSize(m.target.size); win.setTopLeft(x: m.target.minX, top: m.target.maxY)
                event(it.t)
            }
        }
        return Outcome(final: win.frame, writes: writes, log: log, backedOff: backedOff, lastEventTime: lastEvent)
    }

    /// How far the window reaches into the dock's strip (0 = clear).
    static func overlap(_ r: CGRect, _ z: ClearanceZone) -> CGFloat {
        switch z.edge {
        case .bottom: return max(0, z.boundary - r.minY)
        case .top: return max(0, r.maxY - z.boundary)
        case .left: return max(0, z.boundary - r.minX)
        default: return max(0, r.maxX - z.boundary)
        }
    }

    static func run(_ check: (Bool, String) -> Void) {
        let origin = CGRect(x: 260, y: 300, width: 900, height: 600)
        var failures: [String] = []
        var scenarios = 0
        func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String) {
            scenarios += 1
            if !ok && failures.count < 8 { failures.append("\(name): \(detail())") }
        }
        let bottom = zone()

        // 1. Loop's Maximize on an app that answers quickly, and on slow ones (Teams in a meeting: each write takes 40-150 ms).
        let maximize = menuBarVisible
        for (label, interval) in [("fast", 0.0167), ("slow 60 ms", 0.06), ("slow 110 ms", 0.11), ("slow 150 ms", 0.15), ("slow 260 ms", 0.26)] {
            for sizeFirst in [true, false] {
                let o = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, interval: interval, sizeFirst: sizeFirst), zones: [bottom])
                let tag = "maximize \(label) sizeFirst=\(sizeFirst)"
                expect(tag, overlap(o.final, bottom) <= 0.5, "ended \(o.final) writes=\(o.writes) \(o.log.joined(separator: " | "))")
                expect(tag + " keeps the top and width", abs(o.final.maxY - maximize.maxY) <= 1 && abs(o.final.width - maximize.width) <= 1, "\(o.final)")
                expect(tag + " is one correction", o.writes == 1, "writes=\(o.writes) \(o.log.joined(separator: " | "))")
                expect(tag + " is not fought over", !o.backedOff, o.log.joined(separator: " | "))
            }
        }

        // 2. Loop also reads the window back after its last write and re-anchors a window that came out smaller than
        // requested (centred for a maximise). New pipeline: every timing ends clear and with one correction.
        for interval in [0.0167, 0.06, 0.11, 0.2] {
            for lag in [0.0, 0.05, 0.12, 0.25, 0.4] {
                let o = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, interval: interval, readsBackAfter: lag), zones: [bottom])
                expect("maximize with read-back \(interval)/\(lag)", overlap(o.final, bottom) <= 0.5 && !o.backedOff && o.writes <= 2,
                       "ended \(o.final) writes=\(o.writes) \(o.log.joined(separator: " | "))")
            }
        }
        // The same timings with DockDock 3.0's behaviour (look at the frame at once): informational, to see which ones it lost.
        var lost: [String] = []
        for interval in [0.0167, 0.04, 0.06, 0.08, 0.11, 0.15, 0.2, 0.3] {
            for lag in [0.0, 0.05, 0.12, 0.25, 0.4] {
                let o = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, interval: interval, readsBackAfter: lag), zones: [bottom], legacy: true)
                if overlap(o.final, bottom) > 0.5 { lost.append("\(Int(interval * 1000))ms/\(Int(lag * 1000))ms") }
            }
        }
        print("note  3.0 behaviour in the simulator, step interval/read-back lag that end under the dock: \(lost.isEmpty ? "none" : lost.joined(separator: " "))")

        // 2b. An app that posts no move events at all (Teams, some Electron apps) and a manager driven from the keyboard:
        // nothing but the window list can notice. The 3.0 behaviour never looks; the safety net finds it within about a second.
        for interval in [0.0167, 0.11] {
            let quiet = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, interval: interval, silent: true), zones: [bottom])
            expect("silent app, maximize \(interval)", overlap(quiet.final, bottom) <= 0.5 && quiet.writes <= 2,
                   "ended \(quiet.final) writes=\(quiet.writes) \(quiet.log.joined(separator: " | "))")
            let old = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, interval: interval, silent: true), zones: [bottom], legacy: true)
            expect("3.0 behaviour never notices a silent app (reproduces the report for such apps)", overlap(old.final, bottom) > 0.5 && old.writes == 0,
                   "ended \(old.final) writes=\(old.writes)")
        }

        // 3. Halves, quarters, thirds, center, a padded maximize, a window wider than the screen.
        let v = menuBarVisible
        let tiles: [(String, CGRect)] = [
            ("left half", CGRect(x: 0, y: 0, width: 864, height: v.height)),
            ("right half", CGRect(x: 864, y: 0, width: 864, height: v.height)),
            ("bottom half", CGRect(x: 0, y: 0, width: v.width, height: 542)),
            ("bottom left quarter", CGRect(x: 0, y: 0, width: 864, height: 542)),
            ("bottom right quarter", CGRect(x: 864, y: 0, width: 864, height: 542)),
            ("left third", CGRect(x: 0, y: 0, width: 576, height: v.height)),
            ("middle third", CGRect(x: 576, y: 0, width: 576, height: v.height)),
            ("maximize with 20 pt padding", CGRect(x: 20, y: 20, width: 1688, height: v.height - 40)),
            ("maximize with 8 pt padding", CGRect(x: 8, y: 8, width: 1712, height: v.height - 16)),
            ("window wider than the screen", CGRect(x: 30, y: 0, width: 1950, height: v.height)),
            ("screenshot window, y 30 down to the bottom", CGRect(x: 30, y: 0, width: 1698, height: 1054)),
        ]
        for (name, t) in tiles {
            for interval in [0.0167, 0.11] {
                let o = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: t, interval: interval), zones: [bottom])
                expect(name, overlap(o.final, bottom) <= 0.5, "ended \(o.final) target \(t) \(o.log.joined(separator: " | "))")
                expect(name + " keeps its other edges", abs(o.final.maxY - t.maxY) <= 1 && abs(o.final.minX - t.minX) <= 1 && abs(o.final.width - t.width) <= 1,
                       "ended \(o.final) target \(t)")
            }
        }
        // Center keeps its size and, when it doesn't reach the dock, stays untouched.
        let centered = CGRect(x: 414, y: 192, width: 900, height: 700)
        let c = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: centered), zones: [bottom])
        expect("center", c.writes == 0 && c.final == centered, "writes=\(c.writes) \(c.final)")
        let low = CGRect(x: 414, y: 20, width: 900, height: 700)
        let cl = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: low), zones: [bottom])
        expect("window placed low is moved, not shrunk", overlap(cl.final, bottom) <= 0.5 && abs(cl.final.height - 700) <= 1, "\(cl.final)")

        // 4. Menu bar hidden: the whole display is usable, a maximised window covers all of it.
        let hidden = zone(visible: screen)
        let full = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: screen), zones: [hidden])
        expect("maximize with the menu bar hidden", overlap(full.final, hidden) <= 0.5 && abs(full.final.maxY - screen.maxY) <= 1, "\(full.final) \(full.log.joined(separator: " | "))")
        var game = FakeWindow(frame: origin); game.hasButtons = false
        let g = play(game, start: origin, manager: Manager(target: screen), zones: [hidden])
        expect("borderless window over the display is left alone", g.writes == 0 && g.final == screen, "\(g.final) writes=\(g.writes)")

        // 5. The app has a minimum size or can't be resized.
        var minH = FakeWindow(frame: origin); minH.minSize = CGSize(width: 400, height: 1040)
        let mh = play(minH, start: origin, manager: Manager(target: maximize), zones: [bottom])
        expect("minimum height taller than the room: bounded work", mh.writes <= ClearancePlan.maxAttempts && !mh.backedOff, "writes=\(mh.writes) \(mh.log.joined(separator: " | "))")
        var minW = FakeWindow(frame: origin); minW.minSize = CGSize(width: 1000, height: 600)
        let mw = play(minW, start: origin, manager: Manager(target: CGRect(x: 0, y: 0, width: 800, height: v.height)), zones: [bottom])
        expect("minimum size larger than the tile still gets off the dock", overlap(mw.final, bottom) <= 0.5, "\(mw.final) \(mw.log.joined(separator: " | "))")
        var fixed = FakeWindow(frame: origin); fixed.resizable = false
        let fx = play(fixed, start: origin, manager: Manager(target: CGRect(x: 100, y: 0, width: 900, height: 600)), zones: [bottom])
        expect("fixed-size window is moved above the dock", overlap(fx.final, bottom) <= 0.5 && fx.final.size == CGSize(width: 900, height: 600), "\(fx.final)")

        // 6. A manager that writes the final frame again after our correction.
        let once = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, again: 1), zones: [bottom])
        expect("manager writes the frame once more", overlap(once.final, bottom) <= 0.5 && !once.backedOff, "\(once.final) \(once.log.joined(separator: " | "))")
        let twice = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, again: 2), zones: [bottom])
        expect("manager writes the frame twice more", overlap(twice.final, bottom) <= 0.5, "\(twice.final) \(twice.log.joined(separator: " | "))")
        // One that never stops: we back off, never write more than a handful of times, and say so.
        let fight = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: maximize, keepReapplyingUntil: 9), zones: [bottom], runFor: 14)
        expect("endless re-applying is backed off from", fight.backedOff && fight.writes <= 8, "writes=\(fight.writes) backedOff=\(fight.backedOff) \(fight.log.joined(separator: " | "))")

        // 7. Other edges, same story.
        for edge in [DockEdge.left, .right, .top] {
            let z = zone(edge)
            let t: CGRect
            switch edge {
            case .left: t = CGRect(x: 0, y: 0, width: 864, height: v.height)
            case .right: t = CGRect(x: 864, y: 0, width: 864, height: v.height)
            default: t = CGRect(x: 0, y: 0, width: v.width, height: v.height)
            }
            for interval in [0.0167, 0.11] {
                let o = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: edge == .left ? CGRect(x: 0, y: 0, width: 864, height: v.height) : t, interval: interval), zones: [z])
                expect("\(edge.rawValue) dock, window tiled to it", overlap(o.final, z) <= 0.5, "\(o.final) \(o.log.joined(separator: " | "))")
            }
            let m = play(FakeWindow(frame: origin), start: origin, manager: Manager(target: v), zones: [z])
            expect("\(edge.rawValue) dock, maximize", overlap(m.final, z) <= 0.5, "\(m.final)")
        }

        // 8. The model itself: a looked-at frame that is still changing waits; our own frame is ignored.
        var s = ClearanceSettle()
        let f1 = CGRect(x: 0, y: 0, width: 100, height: 100), f2 = CGRect(x: 0, y: 0, width: 200, height: 100)
        if case .wait = s.observe(frame: f1, now: 0, motion: true) {} else { expect("settle waits on first sight of a moving window", false, "") }
        if case .wait = s.observe(frame: f2, now: 0.1, motion: true) {} else { expect("settle waits while the frame changes", false, "") }
        if case .act = s.observe(frame: f2, now: 0.35, motion: true) {} else { expect("settle acts once the frame was still", false, "") }
        s.didWrite(target: f1, actual: f1, now: 0.35)
        if case .ignore = s.observe(frame: f1, now: 0.4, motion: true) {} else { expect("settle ignores our own frame", false, "") }
        var s2 = ClearanceSettle()
        var t = 0.0
        var maxed = false
        for k in 0..<40 {   // a window that never stops moving is corrected after maxWait anyway
            t += 0.1
            if case .act = s2.observe(frame: CGRect(x: CGFloat(k), y: 0, width: 100, height: 100), now: t, motion: true) { maxed = true; break }
        }
        expect("settle gives up waiting after maxWait", maxed && t <= ClearanceSettle.maxWait + 0.15, "t=\(t)")

        check(failures.isEmpty, "window managers: \(scenarios) simulated Loop, tiling and re-apply sequences end clear of the dock without a tug of war"
              + (failures.isEmpty ? "" : " — " + failures.joined(separator: " || ")))
    }
}
