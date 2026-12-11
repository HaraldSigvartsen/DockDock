import AppKit

// Self-test checks for performance budget ("idle stays idle", docs/VISION.md §6). Called from `SelfTest.run`; add
// checks here, not in SelfTest.swift, so that features built side by side don't collide there.
//
// Every repeating source in the app, and what keeps it quiet while nothing moves (re-check this table when adding one):
//
//   source                                   interval        runs when
//   ---------------------------------------  --------------  ------------------------------------------------------
//   DockController frame loop (CADisplayLink) display rate    pointer or state moving; sleeps after 0.3 s still,
//                                                             wakes on pointer events/state changes. Intellihide
//                                                             docks drop to 4 Hz instead (they watch other windows).
//   VisibleTimeline (clock, date, calendar…) 1 s … 10 min    only while its dock is showing; hidden docks draw once
//   SystemMonitor (CPU/RAM/battery/trash)    2 s             only while a dock is showing (PresenceTimer)
//   VolumeModel (AppleScript)                2 s             only while a dock is showing
//   CWAudioModel mic mute                    2 s             only while a dock is showing
//   NowPlayingModel (AppleScript)            1.5 s           only while a dock is showing, and a Now Playing widget exists
//   MacToolsSampler / NWSampler              2 s … 60 s      only while an interactive widget is on screen and a dock is showing
//   BadgeMonitor (Accessibility)             1.5 s           always: peek-on-badge needs it while docks are hidden
//   ClipboardModel                           0.8 s           always once a Clipboard widget exists: history must not miss copies
//   CalendarModel / Reminders                60 s            once a Calendar widget exists (EventKit also pushes changes)
//   Bluetooth 300 s, Crypto 120 s            300/120 s       only while a widget watches
//   FullScreenWatch (window list, off-thread) 1 s            once a dock asks; wakes docks only when the answer changes
//   IntellihideWatch (window list)           0.25 s          only while an Intellihide dock asks
//   WindowClearance                          events, 10 s    Accessibility observers on every app, a mouse-up monitor; a 10 s trust poll only while Accessibility is off
//   Updater                                  1 h             always (one network check a day at most)
//   Timer / Pomodoro / Stopwatch tickers     0.25 – 0.5 s    only while a timer is running
//   WindowPreview poll / DockEditor drag     1/30 s, 0.1 s   only while a preview is open / an item is being dragged
//   FWFolderWatcher                          events (5 s)    file events; polls only if the folder can't be watched
//   Wobble (edit mode), Settings preview     40 / 30 fps     only while editing / while Settings shows a hover effect
//
// `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestPerf {
    /// Frames the docks' frame loops have run (bumped by `DockController.step`; read only here).
    static var frameTicks = 0

    /// `--selftest-group=logic|timing`: Tools/selftest.sh runs the timing checks (this file and the gallery's idle check)
    /// on their own, under the machine-wide lock, and everything else outside it. Without the flag everything runs.
    enum Group { case all, logic, timing }
    /// CI (`CI=true`, as on GitHub Actions, or `--selftest-ci`): a runner has no real display, GPU or quiet CPU, so the
    /// timing group is skipped (not deleted: it runs on every developer Mac), and checks that need the docks to draw
    /// are reported as `skip` instead of `FAIL`, exactly as when the screen is locked. The log lists what is skipped.
    static let isCI: Bool = ProcessInfo.processInfo.environment["CI"] == "true" || CommandLine.arguments.contains("--selftest-ci")

    static let group: Group = {
        if isCI { return .logic }
        if CommandLine.arguments.contains("--selftest-group=logic") { return .logic }
        if CommandLine.arguments.contains("--selftest-group=timing") { return .timing }
        return .all
    }()

    static func run(_ check: (Bool, String) -> Void) {
        guard group != .logic else { print("skip  idle budget (timing group: runs in its own pass)"); return }
        guard let app = AppDelegate.shared else { return }
        let store = Store.shared
        // A locked screen or a sleeping display stops the frame loop, so there is nothing meaningful to measure.
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        if locked || CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            print("skip  idle budget (screen locked or display asleep)")
            return
        }
        // Two docks, as in the success measure. Add one if the earlier checks left fewer; removed again below.
        let saved = store.config
        defer { store.config = saved; app.syncDocks() }
        if store.enabledDockCount < 2 { _ = store.addDock() }
        app.syncDocks()   // the run loop below can't drain the main queue the config sink uses
        spin(0.6)
        let controllers = app.orderedControllers
        // The pointer is the user's own and can't be moved (the self-test never fakes input): when it is on a dock,
        // that dock is rightly awake, so the idle measurement is skipped instead of failed.
        let mouse = NSEvent.mouseLocation
        if controllers.contains(where: { $0.panel.frame.insetBy(dx: -20, dy: -20).contains(mouse) }) {
            print("skip  idle budget (pointer is on a dock; move it away and run again)")
            return
        }
        check(controllers.count >= 2, "idle measurement runs with two docks")
        measure("hidden (auto-hide)", controllers, check)
        // A sleeping frame loop must still wake for what moves a dock: here the hotkey, out and back in.
        if let c = controllers.first, !c.state.visible, c.dock.effectiveVisibility == .autoHide {
            c.toggleVisibility()
            let came = spin(until: { c.state.visible }, timeout: 4)
            c.toggleVisibility()
            let went = spin(until: { !c.state.visible }, timeout: 4)
            check(came && went, "a dock whose frame loop sleeps still wakes for the hotkey and hides again")
        }
        // The same with both docks showing: the frame loop still has to sleep.
        for c in store.config.docks where c.enabled { store.updateDock(c.id) { $0.visibility = .always } }
        controllers.forEach { $0.relayout() }   // (the config sink that does this waits on the main queue)
        spin(0.5)
        check(controllers.allSatisfy { $0.state.visible }, "both docks come out when set to always visible")
        // Live widgets (clock, CPU bars …) are content that moves by design, so their cost is only reported; the
        // budget applies to the docks themselves, which is what "idle" means.
        measure("showing, with the default widgets", controllers, check, enforce: false)
        var bare = store.config
        for i in bare.profiles.indices { bare.profiles[i].items.removeAll { $0.kind == .widget } }
        store.config = bare
        controllers.forEach { $0.relayout() }
        spin(0.5)
        measure("showing, apps only", controllers, check)
    }

    /// One idle measurement of the docks: a warm-up, then the median of several short windows (see `read`).
    private static func measure(_ what: String, _ controllers: [DockController], _ check: (Bool, String) -> Void,
                                enforce: Bool = true) {
        spin(1.5)   // let the frame loops settle
        guard let r = read() else {
            print("skip  idle docks (\(what)): the pointer kept moving during every window; leave it alone and run again")
            return
        }
        print(String(format: "      idle, %d docks %@, median of %d x %.1fs windows (%d discarded): %.1f frames/s, %.1f main-thread wakeups/s, %.2f%% of one core",
                     controllers.count, what, r.windows.count, windowSeconds, r.discarded, r.fps, r.wakeups, r.cpuPct))
        guard enforce else { return }
        // On a failure, say what woke the frame loop (the same counters `--idle-report` prints).
        let why = r.causes.isEmpty ? "" : "; frame loop woken by " + r.causes.prefix(3).map { "\($0.value)x \($0.key)" }.joined(separator: ", ")
        check(r.fps <= 2, "idle docks (\(what)) don't run their frame loop (\(Int(r.fps.rounded())) frames/s, budget 2; per window \(r.windows.map { Int($0.fps.rounded()) })\(why))")
        check(r.cpuPct <= 2, "idle docks (\(what)) stay under 2% of one core (\(String(format: "%.2f", r.cpuPct))%; per window \(r.windows.map { String(format: "%.2f", $0.cpuPct) }))")
    }

    // MARK: Measuring

    /// Length of one measurement window, in seconds.
    static let windowSeconds = 0.6

    /// What the app did over several idle windows. Everything is the app's own work (its frame counter, its CPU time from
    /// `getrusage`, its run-loop wakeups), never machine load, and each number is the MEDIAN of the windows, so one
    /// stray event (another app launching, a notification) can't fail a check, while a source that really keeps
    /// the app busy shows in every window and does.
    struct IdleReading {
        var windows: [IdleReport.Window]
        var discarded: Int
        var causes: [(key: String, value: Int)]
        var fps: Double { median(windows.map(\.fps)) }
        var cpuPct: Double { median(windows.map(\.cpuPct)) }
        var wakeups: Double { median(windows.map(\.mainWps)) }
    }

    static func median(_ v: [Double]) -> Double {
        let s = v.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }

    /// Reads `count` windows without the user's pointer moving (a moving pointer rightly wakes a dock, and the
    /// self-test can't and mustn't fake input, so windows in which it moved are thrown away and measured again).
    /// Nil when too few quiet windows could be had.
    static func read(count: Int = 5, seconds: TimeInterval = windowSeconds) -> IdleReading? {
        IdleStats.enabled = true
        defer { IdleStats.enabled = false }
        _ = IdleStats.take()
        var windows: [IdleReport.Window] = [], discarded = 0, causes: [String: Int] = [:]
        // Any pointer event (from anywhere on screen) during a window throws the window away. A global monitor only
        // wakes the run loop when there is an event, so it doesn't add the wakeups being counted.
        var moved = false
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                                                    .otherMouseDragged, .leftMouseDown, .rightMouseDown,
                                                                    .otherMouseDown, .scrollWheel]) { _ in moved = true }
        defer { if let m = monitor { NSEvent.removeMonitor(m) } }
        while windows.count < count && discarded < count * 2 {
            moved = false
            let start = NSEvent.mouseLocation
            let counter = IdleReport.MainLoopWakeups()
            let f0 = frameTicks, c0 = IdleReport.cpuSeconds(), t0 = CACurrentMediaTime()
            spin(seconds)
            let secs = CACurrentMediaTime() - t0
            let w = IdleReport.Window(secs: secs, frames: frameTicks - f0, mainWakeups: counter.stop(), processWakeups: 0,
                                      cpu: IdleReport.cpuSeconds() - c0)
            let hits = IdleStats.take()
            if moved || NSEvent.mouseLocation != start { discarded += 1; continue }
            windows.append(w)
            for (k, v) in hits where k.hasPrefix("dock frame loop") { causes[k, default: 0] += v }
        }
        guard windows.count >= 3 else { return nil }
        return IdleReading(windows: windows, discarded: discarded, causes: causes.sorted { $0.value > $1.value }.map { ($0.key, $0.value) })
    }

    /// Runs the main run loop for `seconds`, so timers and display links fire as in the live app. (Called from a block
    /// on the main queue, so blocks dispatched to it wait; those are one-shots, the repeating sources are run-loop ones.)
    static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }

    /// Runs the main run loop until `condition` holds or `timeout` passes (a wake-up that is slow under load still
    /// counts; one that never comes doesn't). True if it held.
    static func spin(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        return condition()
    }
}
