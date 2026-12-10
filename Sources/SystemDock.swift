import AppKit

// MARK: - System Dock control
//
// "Replace the macOS Dock" cannot remove the Dock process (Mission Control, Spaces, Cmd-Tab and Launchpad live in
// it), so we make it as invisible as defaults allow:
//   - autohide + a 1000 s delay: hidden on the desktop, never slides up for the mouse
//   - no-bouncing, launchanim off: no icon peeks out of the hidden Dock
//   - tilesize 1, magnification off, no recents, no running dots: Mission Control and App Exposé always show the Dock
//     (autohide is ignored there); at the smallest size it is a ~50 x 8 pt sliver at the bottom edge instead of a full
//     row of icons doubling up with ours. Measured on macOS 27 with Mission Control open, see CHANGELOG.
// The user's pinned apps (persistent-apps) are never touched. All originals are saved first and put back by restore().

/// A value written to com.apple.dock.
enum DockValue: Equatable {
    case bool(Bool)
    case float(Double)

    var text: String {
        switch self {
        case .bool(let b): return b ? "1" : "0"
        case .float(let d): return d == d.rounded() ? String(Int(d)) : String(d)
        }
    }
}

/// How the Dock's preferences are read and written. The real one shells out to `defaults`; the self-test uses a fake.
protocol DockDefaults {
    /// The key's value as `defaults read` prints it, or nil when the key is not set.
    func read(_ key: String) -> String?
    func write(_ key: String, _ value: DockValue)
    func delete(_ key: String)
    func restartDock()
}

struct RealDockDefaults: DockDefaults {
    @discardableResult
    private func run(_ args: [String], tool: String = "/usr/bin/defaults") -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    func read(_ key: String) -> String? {
        let r = run(["read", "com.apple.dock", key])
        return r.status == 0 ? r.out : nil
    }

    func write(_ key: String, _ value: DockValue) {
        switch value {
        case .bool(let b): run(["write", "com.apple.dock", key, "-bool", b ? "true" : "false"])
        case .float(let d): run(["write", "com.apple.dock", key, "-float", String(d)])
        }
    }

    func delete(_ key: String) { run(["delete", "com.apple.dock", key]) }
    func restartDock() { run(["Dock"], tool: "/usr/bin/killall") }
}

enum SystemDock {
    /// What "hidden" means, key by key.
    static let hiddenValues: [(key: String, value: DockValue)] = [
        ("autohide", .bool(true)),
        ("autohide-delay", .float(1000)),
        ("no-bouncing", .bool(true)),
        ("launchanim", .bool(false)),
        ("tilesize", .float(1)),
        ("magnification", .bool(false)),
        ("show-recents", .bool(false)),
        ("show-process-indicators", .bool(false)),
    ]

    private static func number(_ s: String?) -> Double? { s.flatMap { Double($0) } }
    private static func flag(_ s: String?) -> Bool? { s.map { $0 == "1" } }

    /// True when every key already has its hidden value (so hide() has nothing to do).
    static func isHidden(_ d: DockDefaults) -> Bool {
        for (key, want) in hiddenValues {
            guard let got = d.read(key) else { return false }
            switch want {
            case .bool(let b): if (got == "1") != b { return false }
            case .float(let f): if number(got) != f { return false }
            }
        }
        return true
    }

    /// Saves the user's values (once) and writes the hidden ones. Returns true when `saved` changed, so the caller persists it.
    /// Calling it again with the Dock already hidden changes nothing and does not restart the Dock.
    @discardableResult
    static func hide(_ d: DockDefaults, saved: inout SavedSystemDock?) -> Bool {
        var changed = false
        let existing = saved != nil
        if saved == nil {
            let autohide = d.read("autohide") == "1"
            let delay = number(d.read("autohide-delay"))
            // If another tool already hid the Dock, remember sane defaults instead.
            if let delay, delay >= 100 {
                saved = SavedSystemDock(autohide: false, delay: nil)
            } else {
                saved = SavedSystemDock(autohide: autohide, delay: delay)
            }
            changed = true
        }
        if saved?.captured != 2 {
            // First time with this key set. A save from an older version that has no bouncing values was made either
            // before they were tracked or when the keys were unset; if the Dock holds our own values now, they are not
            // the user's, so leave them unset rather than saving our values as the originals.
            let nb = d.read("no-bouncing"), la = d.read("launchanim")
            let looksOurs = existing && saved?.noBouncing == nil && saved?.launchanim == nil && nb == "1" && la == "0"
            if saved?.noBouncing == nil && saved?.launchanim == nil && !looksOurs {
                saved?.noBouncing = flag(nb)
                saved?.launchanim = flag(la)
            }
            // A tile size this small is ours (or another tool's), not a size anyone uses.
            if let t = number(d.read("tilesize")), t > 2 { saved?.tilesize = t } else { saved?.tilesize = nil }
            saved?.magnification = flag(d.read("magnification"))
            saved?.showRecents = flag(d.read("show-recents"))
            saved?.showIndicators = flag(d.read("show-process-indicators"))
            saved?.captured = 2
            changed = true
        }
        guard !isHidden(d) else { return changed }
        for (key, value) in hiddenValues { d.write(key, value) }
        d.restartDock()
        return changed
    }

    /// Puts every saved value back (keys that were not set are deleted) and restarts the Dock.
    static func restore(_ d: DockDefaults, saved: SavedSystemDock?) {
        let s = saved ?? SavedSystemDock(autohide: false, delay: nil)
        func put(_ key: String, _ v: DockValue?) { if let v { d.write(key, v) } else { d.delete(key) } }
        d.write("autohide", .bool(s.autohide))
        put("autohide-delay", s.delay.map { .float($0) })
        put("no-bouncing", s.noBouncing.map { .bool($0) })
        put("launchanim", s.launchanim.map { .bool($0) })
        if s.captured == 2 {
            put("tilesize", s.tilesize.map { .float($0) })
            put("magnification", s.magnification.map { .bool($0) })
            put("show-recents", s.showRecents.map { .bool($0) })
            put("show-process-indicators", s.showIndicators.map { .bool($0) })
        }
        d.restartDock()
    }

    /// The Restore button is live only while DockDock has hidden the macOS Dock (or still holds its saved values).
    static func canRestore(replacing: Bool, saved: SavedSystemDock?) -> Bool { replacing || saved != nil }

    // MARK: App entry points

    static func hide() {
        let store = Store.shared
        var saved = store.config.savedSystemDock
        if hide(RealDockDefaults(), saved: &saved) {
            store.config.savedSystemDock = saved
            store.save()   // now, not after the delay: the originals must be on disk before anything can go wrong
        }
        SystemDockSafety.arm(saved: saved)
        startWatching()
    }

    static func restore() {
        stopWatching()
        let store = Store.shared
        restore(RealDockDefaults(), saved: store.config.savedSystemDock)
        store.config.savedSystemDock = nil
        store.save()
        SystemDockSafety.disarm()
    }

    // MARK: Launch

    /// True when the Dock still looks hidden by us: our autohide delay or our one-point tile size is in place.
    /// (hide() uses the same delay to tell a Dock somebody already hid.)
    static func looksHidden(_ d: DockDefaults) -> Bool {
        if let delay = number(d.read("autohide-delay")), delay >= 100 { return true }
        if let tile = number(d.read("tilesize")), tile <= 2 { return true }
        return false
    }

    /// What to put back when DockDock hid the Dock but its record of the originals is gone (a damaged config): the
    /// keys we write are deleted, so the macOS defaults apply again.
    static let recoveryDefaults = SavedSystemDock(autohide: false, delay: nil, noBouncing: nil, launchanim: nil, captured: 2,
                                                  tilesize: nil, magnification: nil, showRecents: nil, showIndicators: nil)

    /// What launch should do about the macOS Dock when "Replace the macOS Dock" is off. A previous run that was killed,
    /// crashed or lost its settings can have left the Dock hidden, and then there would be no dock at all.
    enum LaunchAction: Equatable {
        case nothing
        /// Our saved record exists but the Dock is no longer hidden: forget the record.
        case forgetRecord
        /// Put the Dock back using the saved originals.
        case restoreSaved
        /// Hidden by us (all our values present) and no record of the originals: use the macOS defaults.
        case restoreDefaults
    }

    static func launchAction(replace: Bool, saved: SavedSystemDock?, _ d: DockDefaults) -> LaunchAction {
        guard !replace else { return .nothing }
        if saved != nil { return looksHidden(d) ? .restoreSaved : .forgetRecord }
        return isHidden(d) ? .restoreDefaults : .nothing
    }

    /// Runs the launch check without blocking the launch (it asks `defaults` a few times) and acts on the main thread.
    static func reconcileAtLaunch() {
        let store = Store.shared
        let replace = store.settings.replaceSystemDock, saved = store.config.savedSystemDock
        DispatchQueue.global(qos: .utility).async {
            let action = launchAction(replace: replace, saved: saved, RealDockDefaults())
            guard action != .nothing else { return }
            DispatchQueue.main.async {
                guard !Store.shared.settings.replaceSystemDock else { return }   // turned on meanwhile
                switch action {
                case .nothing: break
                case .forgetRecord:
                    Store.shared.config.savedSystemDock = nil
                    Store.shared.save()
                case .restoreSaved:
                    restore()
                case .restoreDefaults:
                    restore(RealDockDefaults(), saved: recoveryDefaults)
                }
            }
        }
    }

    // MARK: Staying hidden

    private static var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private static var pending: DispatchWorkItem?

    /// System Settings, a macOS update or another tool can rewrite the Dock's preferences while we run. Check after wake
    /// and display changes (no timer) and put the hidden values back, only when something drifted. A Dock restart on
    /// its own keeps the values, they live in its preferences file.
    private static func startWatching() {
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let check: @Sendable (Notification) -> Void = { _ in scheduleCheck() }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append((ws, ws.addObserver(forName: name, object: nil, queue: .main, using: check)))
        }
        let nc = NotificationCenter.default
        observers.append((nc, nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: check)))
    }

    private static func stopWatching() {
        pending?.cancel()
        pending = nil
        for o in observers { o.center.removeObserver(o.token) }
        observers.removeAll()
    }

    /// Waits a few seconds so the Dock has settled after wake or a display change, and so a burst of events checks once.
    private static func scheduleCheck() {
        pending?.cancel()
        let item = DispatchWorkItem {
            guard Store.shared.settings.replaceSystemDock else { return }
            let d = RealDockDefaults()
            if !isHidden(d) { hide() }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: item)
    }

    static func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        SystemMonitor.shared.update()
    }
}

// MARK: - If DockDock dies while the Dock is hidden

/// With "Replace the macOS Dock" on, the macOS Dock is hidden through its preferences, which outlive us. A crash, a
/// force quit or a kill would leave the Mac with no dock at all, and a normal quit's restore never runs. So while the
/// Dock is hidden a tiny shell process waits on a pipe whose other end only we hold. It does nothing and costs
/// nothing (no timer, no polling) until the pipe closes because we died; then it waits a few seconds and, unless
/// another DockDock has taken over meanwhile (an update relaunch, a login), puts the user's Dock values back and
/// restarts the Dock. A normal restore tells it to stand down first.
enum SystemDockSafety {
    /// Records what restore() would do as shell commands, so the helper does exactly the same thing.
    final class Recorder: DockDefaults {
        var lines: [String] = []
        let defaultsTool: String, killallTool: String
        init(defaultsTool: String, killallTool: String) { self.defaultsTool = defaultsTool; self.killallTool = killallTool }
        func read(_ key: String) -> String? { nil }
        func write(_ key: String, _ value: DockValue) {
            switch value {
            case .bool(let b): lines.append("\(q(defaultsTool)) write com.apple.dock \(key) -bool \(b ? "true" : "false")")
            case .float(let d): lines.append("\(q(defaultsTool)) write com.apple.dock \(key) -float \(d)")
            }
        }
        func delete(_ key: String) { lines.append("\(q(defaultsTool)) delete com.apple.dock \(key)") }
        func restartDock() { lines.append("\(q(killallTool)) Dock") }
    }

    private static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The helper's script. `$1` is the owner file (holds the pid of the DockDock that hid the Dock), `$2` our pid.
    static func script(saved: SavedSystemDock?, grace: Int = 8,
                       defaultsTool: String = "/usr/bin/defaults", killallTool: String = "/usr/bin/killall") -> String {
        let r = Recorder(defaultsTool: defaultsTool, killallTool: killallTool)
        SystemDock.restore(r, saved: saved)
        return """
        trap '' HUP INT
        IFS= read -r line
        [ "$line" = cancel ] && exit 0
        sleep \(max(0, grace))
        if [ -f "$1" ]; then
          p=$(cat "$1" 2>/dev/null)
          if [ -n "$p" ] && [ "$p" != "$2" ] && kill -0 "$p" 2>/dev/null; then exit 0; fi
        fi
        \(r.lines.joined(separator: "\n"))
        rm -f "$1"
        """
    }

    static var ownerFile: URL { Store.supportDir.appendingPathComponent("system-dock-owner.pid") }
    private static var helper: (process: Process, input: FileHandle)?

    /// Starts the helper (once) after the Dock has been hidden. `saved` are the originals it will put back.
    static func arm(saved: SavedSystemDock?, owner: URL = ownerFile) {
        guard helper == nil, !AppDelegate.isToolRun else { return }
        signal(SIGPIPE, SIG_IGN)   // writing "cancel" to a helper that is already gone must not kill us
        try? "\(getpid())".write(to: owner, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script(saved: saved), "dockdock-watchdog", owner.path, String(getpid())]
        let pipe = Pipe()
        p.standardInput = pipe
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        helper = (p, pipe.fileHandleForWriting)
    }

    /// Tells the helper to stand down (the Dock has been put back) and forgets the owner file.
    static func disarm(owner: URL = ownerFile) {
        if let h = helper {
            try? h.input.write(contentsOf: Data("cancel\n".utf8))
            try? h.input.close()
            helper = nil
        }
        try? FileManager.default.removeItem(at: owner)
    }
}
