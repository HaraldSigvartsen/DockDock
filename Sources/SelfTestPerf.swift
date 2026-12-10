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

    static func run(_ check: (Bool, String) -> Void) {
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
            spin(0.8)
            let came = c.state.visible
            c.toggleVisibility()
            spin(0.8)
            check(came && !c.state.visible, "a dock whose frame loop sleeps still wakes for the hotkey and hides again")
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

    private static func measure(_ what: String, _ controllers: [DockController], _ check: (Bool, String) -> Void,
                                enforce: Bool = true) {
        spin(1.5)   // let the frame loops settle
        let wakeups = WakeupCounter()
        let frames0 = frameTicks, cpu0 = cpuSeconds(), t0 = CACurrentMediaTime()
        spin(3)
        let secs = CACurrentMediaTime() - t0
        let frames = frameTicks - frames0, cpu = cpuSeconds() - cpu0, wake = wakeups.stop()
        let fps = Double(frames) / secs, cpuPct = cpu / secs * 100, wps = Double(wake) / secs
        print(String(format: "      idle, %d docks %@, %.1fs: %.1f frames/s, %.1f main-thread wakeups/s, %.2f%% of one core",
                     controllers.count, what, secs, fps, wps, cpuPct))
        guard enforce else { return }
        check(fps <= 2, "idle docks (\(what)) don't run their frame loop (\(Int(fps.rounded())) frames/s, budget 2)")
        check(cpuPct <= 2, "idle docks (\(what)) stay under 2% of one core (\(String(format: "%.2f", cpuPct))%)")
    }

    /// Runs the main run loop for `seconds`, so timers and display links fire as in the live app. (Called from a block
    /// on the main queue, so blocks dispatched to it wait; those are one-shots, the repeating sources are run-loop ones.)
    private static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }

    /// User plus system CPU time of this process, in seconds.
    private static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(u.ru_utime) + s(u.ru_stime)
    }

    /// Counts how often the main run loop wakes up (timers, display links, dispatches, events: any source).
    private final class WakeupCounter {
        private var observer: CFRunLoopObserver?
        fileprivate var count = 0
        init() {
            var ctx = CFRunLoopObserverContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                               retain: nil, release: nil, copyDescription: nil)
            observer = CFRunLoopObserverCreate(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0,
                                               { _, _, info in
                Unmanaged<WakeupCounter>.fromOpaque(info!).takeUnretainedValue().count += 1
            }, &ctx)
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        func stop() -> Int {
            if let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes) }
            observer = nil
            return count
        }
    }
}
