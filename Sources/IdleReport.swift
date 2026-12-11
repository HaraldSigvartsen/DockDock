import AppKit
import Combine
import SwiftUI

// Tool runs that measure what the app costs while nothing moves, and whether it grows over time. Neither touches the
// macOS Dock, the user's config, or the user's windows (docks only, in a throwaway DOCKDOCK_SUPPORT_DIR), and neither
// synthesises input: they drive the app by calling its own methods.
//
//   DOCKDOCK_SUPPORT_DIR=$(mktemp -d) DockDock --idle-report [seconds per scenario, default 10]
//       Two docks, default widgets: frames, main-thread wakeups, process-wide wakeups (all threads, from the kernel) and
//       CPU for "hidden (auto-hide)", "showing, default widgets" and "showing, apps only", plus which named sources fired
//       (`IdleStats`, see below) and what woke the frame loop.
//   DOCKDOCK_SUPPORT_DIR=$(mktemp -d) DockDock --soak-report [minutes, default 10]
//       Cycles hover, folder popovers, the widget gallery, a Settings window and widget add/remove for the given time and
//       prints the memory footprint (task_vm_info phys_footprint) every 30 s plus a verdict on the growth.

/// Counts what woke the app, by name. Off unless a report asks for it (`IdleStats.enabled`), so normal runs pay one
/// load of a Bool where a source calls `hit`.
enum IdleStats {
    static var enabled = false
    private static var counts: [String: Int] = [:]
    private static let lock = NSLock()

    static func hit(_ name: @autoclosure () -> String) {
        guard enabled else { return }
        let n = name()
        lock.lock(); counts[n, default: 0] += 1; lock.unlock()
    }

    /// The function that called the function that is calling this (for "who woke the frame loop"); only with `enabled`.
    static func caller() -> String {
        guard enabled else { return "" }
        let frames = Thread.callStackSymbols.dropFirst(3).prefix(2).map { line -> String in
            let sym = String(line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).last ?? "?")
            return String(sym.split(separator: "+").first ?? "?").trimmingCharacters(in: .whitespaces)
        }
        return frames.joined(separator: " < ")
    }

    static func take() -> [String: Int] {
        lock.lock(); defer { lock.unlock() }
        let c = counts
        counts = [:]
        return c
    }
}

enum IdleReport {
    static var isRequested: Bool { CommandLine.arguments.contains("--idle-report") || CommandLine.arguments.contains("--soak-report") }

    // MARK: Process numbers

    /// Interrupt wakeups of every thread of this process so far (the number `top`'s IDLEW column and Activity Monitor's
    /// "Idle Wake Ups" show).
    static func processWakeups() -> Int {
        var info = task_power_info()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Int(info.task_interrupt_wakeups) : 0
    }

    /// Memory the system charges this process for (what Activity Monitor calls "Memory"), in bytes.
    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    /// User plus system CPU time of this process, in seconds (the process's own work, not the machine's load).
    static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(u.ru_utime) + s(u.ru_stime)
    }

    static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }

    /// One window of an idle measurement.
    struct Window {
        var secs: Double, frames: Int, mainWakeups: Int, processWakeups: Int, cpu: Double
        var fps: Double { Double(frames) / secs }
        var mainWps: Double { Double(mainWakeups) / secs }
        var procWps: Double { Double(processWakeups) / secs }
        var cpuPct: Double { cpu / secs * 100 }
    }

    /// Runs the main run loop for `seconds` and reports what the app did in that time.
    static func window(_ seconds: TimeInterval) -> Window {
        let counter = MainLoopWakeups()
        let f0 = SelfTestPerf.frameTicks, w0 = processWakeups(), c0 = cpuSeconds(), t0 = CACurrentMediaTime()
        spin(seconds)
        let secs = CACurrentMediaTime() - t0
        return Window(secs: secs, frames: SelfTestPerf.frameTicks - f0, mainWakeups: counter.stop(),
                      processWakeups: processWakeups() - w0, cpu: cpuSeconds() - c0)
    }

    /// Counts how often the main run loop wakes up (timers, display links, dispatches, events: any source).
    final class MainLoopWakeups {
        private var observer: CFRunLoopObserver?
        fileprivate var count = 0
        init() {
            var ctx = CFRunLoopObserverContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                               retain: nil, release: nil, copyDescription: nil)
            observer = CFRunLoopObserverCreate(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0, { _, _, info in
                Unmanaged<MainLoopWakeups>.fromOpaque(info!).takeUnretainedValue().count += 1
            }, &ctx)
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        func stop() -> Int {
            if let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes) }
            observer = nil
            return count
        }
        deinit { if let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes) } }
    }

    // MARK: Run

    static func run(_ app: AppDelegate) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = [env["DOCKDOCK_SUPPORT_DIR"], env["HAVN_SUPPORT_DIR"]].compactMap({ $0 }).first(where: { !$0.isEmpty }),
              Store.supportDir.path.hasPrefix(dir) || dir.hasPrefix(Store.supportDir.path) else {
            print("idle-report: set DOCKDOCK_SUPPORT_DIR to a throwaway folder")
            exit(2)
        }
        let args = CommandLine.arguments
        let store = Store.shared
        if store.enabledDockCount < 2 { _ = store.addDock() }
        app.syncDocks()
        spin(1)
        if let i = args.firstIndex(of: "--soak-report") {
            let minutes = i + 1 < args.count ? Double(args[i + 1]) ?? 10 : 10
            MainActor.assumeIsolated { soak(app, minutes: minutes) }
        } else {
            let i = args.firstIndex(of: "--idle-report") ?? 0
            let secs = i + 1 < args.count ? Double(args[i + 1]) ?? 10 : 10
            idle(app, seconds: secs)
        }
        fflush(stdout)
        exit(0)
    }

    private static func pointerOnADock(_ app: AppDelegate) -> Bool {
        let mouse = NSEvent.mouseLocation
        return app.orderedControllers.contains { $0.panel.frame.insetBy(dx: -20, dy: -20).contains(mouse) }
    }

    private static func idle(_ app: AppDelegate, seconds: TimeInterval) {
        let store = Store.shared
        IdleStats.enabled = true
        print("idle-report: \(app.orderedControllers.count) docks, \(Int(seconds)) s per scenario, low power mode \(ProcessInfo.processInfo.isLowPowerModeEnabled), "
              + "reduce motion \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
        if pointerOnADock(app) { print("note: the pointer is on a dock, so the frame loop is rightly awake") }
        func scenario(_ name: String) {
            spin(2)
            _ = IdleStats.take()
            let w = window(seconds)
            print(String(format: "%-28@ %5.1f frames/s  %5.1f main wakeups/s  %5.1f process wakeups/s  %5.2f%% of one core",
                         name as NSString, w.fps, w.mainWps, w.procWps, w.cpuPct))
            for (k, v) in IdleStats.take().sorted(by: { $0.value > $1.value }) {
                print(String(format: "    %6.2f/s  %@", Double(v) / w.secs, k))
            }
        }
        scenario("hidden (auto-hide)")
        for c in store.config.docks where c.enabled { store.updateDock(c.id) { $0.visibility = .always } }
        app.orderedControllers.forEach { $0.relayout() }
        scenario("showing, default widgets")
        var bare = store.config
        for i in bare.profiles.indices { bare.profiles[i].items.removeAll { $0.kind == .widget } }
        store.config = bare
        app.orderedControllers.forEach { $0.relayout() }
        scenario("showing, apps only")
        // One widget at a time, to see which ones cost something while idle (`--idle-report <s> widgets`).
        guard CommandLine.arguments.contains("widgets") else { return }
        let base = store.config
        for kind in [WidgetKind.clock, .date, .stats, .battery, .trash] {
            var one = base
            for i in one.profiles.indices { one.profiles[i].items = [.app("/System/Library/CoreServices/Finder.app"), .widget(kind)] }
            store.config = one
            app.orderedControllers.forEach { $0.relayout() }
            scenario("widget \(kind.rawValue)")
        }
    }

    // MARK: Soak

    /// Opens and closes everything that allocates (hover waves, folder popovers, the gallery, Settings, widgets) over and
    /// over by calling the methods the clicks would, and watches the footprint.
    @MainActor private static func soak(_ app: AppDelegate, minutes: Double) {
        let store = Store.shared
        // A folder with a few files for the stack popover, inside the throwaway support dir.
        let folder = Store.supportDir.appendingPathComponent("soak-folder")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 0..<30 { FileManager.default.createFile(atPath: folder.appendingPathComponent("file \(n).txt").path, contents: Data("x".utf8)) }
        let folderItem = DockItem.folder(folder.path)
        for c in store.config.docks where c.enabled { store.updateDock(c.id) { $0.visibility = .always } }
        let firstDock = store.config.docks[0].id
        store.add(folderItem, toDock: firstDock)
        app.orderedControllers.forEach { $0.relayout() }
        spin(1)

        let end = Date().addingTimeInterval(minutes * 60)
        var nextReport = Date(), cycle = 0
        var samples: [(t: Double, mb: Double)] = []
        let start = Date()
        var settings: NSWindow?
        while Date() < end {
            cycle += 1
            let c = app.orderedControllers[cycle % app.orderedControllers.count]
            // Hover wave across the bar.
            c.state.hovering = true
            let g = c.state.geo
            for step in 0...20 {
                c.state.mag = MagState(x: g.baseStart + g.baseLength * CGFloat(step) / 20, amount: 1, inBand: true)
                spin(0.02)
            }
            c.state.mag = MagState()
            c.state.hovering = false
            // Folder popover open and shut (set directly: `togglePopover` would activate the app).
            let pid = "folder-" + folderItem.id.uuidString
            if c.dockID == firstDock {
                c.state.folderContents[folder.path] = StackLogic.list(path: folder.path, sort: folderItem.resolvedStackSort)
                c.state.openPopover = pid
                spin(0.4)
                c.state.openPopover = nil
                spin(0.2)
            }
            // Gallery open, browse a few kinds, close.
            WidgetGalleryWindow.shared.show(quietly: true)
            spin(0.4)
            for k in WidgetKind.allCases.prefix(12) { WidgetGalleryModel.shared.selected = k; spin(0.02) }
            WidgetGalleryWindow.shared.window?.close()
            spin(0.2)
            // Settings: a window with the real view, ordered front without activating the app.
            if settings == nil {
                let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 900, height: 640),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentViewController = NSHostingController(rootView: SettingsView().appLocaleEnvironment())
                w.orderFrontRegardless()
                settings = w
                SettingsNav.shared.page = SettingsPage.allCases[cycle % SettingsPage.allCases.count]
                spin(0.4)
            } else {
                settings?.close()
                settings = nil
                spin(0.2)
            }
            // A widget added and removed.
            let extra = DockItem.widget(.clock)
            store.add(extra, toDock: firstDock)
            spin(0.2)
            store.remove(extra.id)
            spin(0.2)
            if Date() >= nextReport {
                let mb = Double(footprint()) / 1_048_576
                let t = Date().timeIntervalSince(start)
                samples.append((t, mb))
                print(String(format: "soak %5.0fs  cycle %4d  footprint %7.1f MB", t, cycle, mb))
                fflush(stdout)
                nextReport = Date().addingTimeInterval(30)
            }
        }
        settings?.close()
        let mb = Double(footprint()) / 1_048_576
        samples.append((Date().timeIntervalSince(start), mb))
        // Growth after a warm-up: slope of the second half of the samples, in MB per minute.
        let half = Array(samples.dropFirst(samples.count / 2))
        var slope = 0.0
        if half.count >= 2, let a = half.first, let b = half.last, b.t > a.t { slope = (b.mb - a.mb) / ((b.t - a.t) / 60) }
        print(String(format: "soak done: %d cycles, footprint %.1f MB -> %.1f MB, second-half growth %.2f MB/min", cycle,
                     samples.first?.mb ?? 0, mb, slope))
    }
}
