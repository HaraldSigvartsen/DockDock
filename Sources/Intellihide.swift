import AppKit

// MARK: - Hide when a window covers it (Intellihide)
//
// In this visibility mode a dock stays up while nothing is in its way, and slides away like an auto-hidden dock as
// soon as an ordinary window reaches its resting place. Resting at the screen edge still brings it back. Window
// bounds are in the window list without any permission.

/// The decisions, apart from the window list so the self-test can feed made-up windows.
enum IntellihideLogic {
    /// An on-screen window, with its frame already in AppKit screen coordinates (bottom-left origin).
    struct Window: Equatable {
        var pid: pid_t
        var owner: String
        var layer: Int
        var alpha: Double
        var frame: CGRect
    }

    /// Windows smaller than this (either side) don't cover anything worth moving out of the way for.
    static let minSide: CGFloat = 64
    /// How far a window has to reach into the dock's rectangle, so rounding and a touching edge don't count.
    static let overlap: CGFloat = 4
    /// How long a dock stays hidden after the last covering window has gone, so a window dragged across it
    /// doesn't make it flicker.
    static let comeBackDelay: TimeInterval = 0.3
    /// System processes whose layer-0 windows aren't application windows.
    static let ignoredOwners: Set<String> = ["Dock", "Window Server", "WindowManager", "Control Center",
                                             "Notification Center", "SystemUIServer"]

    /// Windows that can cover a dock: normal layer, not ours, visible, not tiny, not part of the system chrome.
    static func candidates(_ windows: [Window], ownPID: pid_t) -> [Window] {
        windows.filter {
            $0.layer == 0 && $0.pid != ownPID && $0.alpha > 0.05 && !ignoredOwners.contains($0.owner)
                && $0.frame.width >= minSide && $0.frame.height >= minSide
        }
    }

    /// Whether any candidate window reaches into `rect` (the dock's resting rectangle).
    static func covers(_ rect: CGRect, by windows: [Window], ownPID: pid_t = getpid()) -> Bool {
        guard rect.width > 0, rect.height > 0 else { return false }
        return candidates(windows, ownPID: ownPID).contains { w in
            let i = w.frame.intersection(rect)
            return !i.isNull && i.width >= min(overlap, rect.width) && i.height >= min(overlap, rect.height)
        }
    }

    /// Reads the entries of `CGWindowListCopyWindowInfo` (global top-left coordinates) into windows in AppKit
    /// coordinates. `primaryTop` is the primary display's height.
    static func windows(from list: [[String: Any]], primaryTop: CGFloat) -> [Window] {
        list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let f = CGRect(dictionaryRepresentation: bd) else { return nil }
            let frame = CGRect(x: f.minX, y: primaryTop - f.maxY, width: f.width, height: f.height)
            return Window(pid: pid, owner: (w[kCGWindowOwnerName as String] as? String) ?? "",
                          layer: (w[kCGWindowLayer as String] as? Int) ?? 0,
                          alpha: (w[kCGWindowAlpha as String] as? Double) ?? 1, frame: frame)
        }
    }

    /// Hides at once when something covers the dock, comes back only after it has been clear for a moment.
    struct Debounce {
        private(set) var covered = false
        private var clearSince: Date?

        mutating func update(raw: Bool, now: Date = Date()) -> Bool {
            if raw {
                covered = true
                clearSince = nil
            } else if covered {
                let since = clearSince ?? now
                clearSince = since
                if now.timeIntervalSince(since) >= IntellihideLogic.comeBackDelay { covered = false; clearSince = nil }
            }
            return covered
        }

        mutating func reset() { covered = false; clearSince = nil }
    }
}

/// Keeps a recent copy of the window list for docks in the Intellihide mode. It scans at 4 Hz, and only while a
/// dock keeps asking: the timer stops itself a tick after the last dock leaves the mode, so other modes pay nothing.
final class IntellihideWatch {
    static let shared = IntellihideWatch()
    static let interval: TimeInterval = 0.25

    private(set) var windows: [IntellihideLogic.Window] = []
    private let queue = DispatchQueue(label: "DockDock.Intellihide", qos: .utility)
    private var timer: Timer?
    private var asked = false
    private var observing = false

    /// Whether a window covers `rect` (AppKit coordinates) as of the last scan. Never in tool runs (self-test,
    /// snapshots), so the windows on the Mac can't change their results.
    func covered(_ rect: CGRect) -> Bool {
        guard !AppDelegate.isToolRun || IdleReport.isRequested else { return false }
        asked = true
        if timer == nil { start() }
        return IntellihideLogic.covers(rect, by: windows)
    }

    private func start() {
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if !observing {
            observing = true
            // A Space or app switch moves windows at once; look right away instead of waiting for the next tick.
            let wnc = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
                wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    if self?.timer != nil { self?.scan() }
                }
            }
        }
        scan()
    }

    private func tick() {
        IdleStats.hit("Intellihide tick")
        guard asked else {
            timer?.invalidate()
            timer = nil
            windows = []
            return
        }
        asked = false
        scan()
    }

    private func scan() {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let me = getpid()
        queue.async { [weak self] in
            guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return }
            let found = IntellihideLogic.candidates(IntellihideLogic.windows(from: list, primaryTop: top), ownPID: me)
            DispatchQueue.main.async { if self?.timer != nil { self?.windows = found } }
        }
    }
}
