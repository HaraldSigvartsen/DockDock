import AppKit
import ApplicationServices
import os

/// Every decision of the window clearance is logged here, so a report of "a window is under the dock" can be
/// diagnosed with:
///   log show --last 10m --info --debug --predicate 'subsystem == "app.dockdock.mac" AND category == "clearance"'
/// Window titles and app names are never logged (an app shows as "pid 123 app#3fa2", see LogRedaction), so Copy
/// Diagnostics stays free of them. The menu bar menu's "Copy Window Clearance Report" (hold ⌥) has the same lines with real
/// app names: it is opt-in and says so in its first line.
private let clearanceLog = Logger(subsystem: "app.dockdock.mac", category: "clearance")

/// Whether a window check may go ahead while a mouse button is held. Waits are bounded so a stuck button state can't
/// loop forever; the mouse-up recheck covers whatever was given up.
enum MouseHoldGate {
    enum Decision: Equatable { case proceed, wait(Double), giveUp }
    static let interval = 0.25
    static let maxWaits = 40
    static func decide(pressed: Int, waited: Int) -> Decision {
        if pressed == 0 { return .proceed }
        return waited >= maxWaits ? .giveUp : .wait(interval)
    }
}

// MARK: - Keep windows clear of always-visible docks
//
// The macOS Dock takes its strip out of `NSScreen.visibleFrame`, so maximised, filled and snapped windows
// (macOS tiling, Rectangle, Vorssaint …) end just above it, and apps place new windows inside it. A third-party
// dock can't change visibleFrame, so DockDock does what taskbar apps do: any ordinary window that reaches into the
// strip under an always-visible dock is pushed out of it.
//   - A window that is snapped or filled to the dock's edge (maximised, a half, a quarter) is trimmed: its edge is
//     pulled back to just before the dock, so tiles keep fitting side by side.
//   - Any other window that overlaps the dock (placed or dragged there, or restored at login) is moved up, or
//     trimmed when it is taller than the room above the dock.
//   - Windows that can't be resized are only moved; sheets, palettes and full-screen windows are left alone.
// Dragging is allowed to wander (nothing is touched while a mouse button is down); the window is put back above
// the dock when the button comes up.
//
// Accessibility has no "window changed" event that every app sends, so the service does not trust one source:
// it watches every running app (not just the frontmost one) for window events, per window as well as per app,
// and also looks again after a mouse button comes up, after an app launches, activates or unhides, after a Space
// or display change and after wake. After it has changed a window it reads the window back to see whether the app
// accepted the new frame. All of it is event driven: nothing polls while Accessibility is on.
// Uses Accessibility (which DockDock already asks for); without it nothing happens.

/// Where windows stop for one always-visible edge dock, in AppKit screen coordinates.
struct ClearanceZone: Equatable {
    /// The display's full frame and its visibleFrame (menu bar and the macOS Dock already left out).
    var screen: CGRect
    var visible: CGRect
    var edge: DockEdge
    /// The line windows end at: a y value for bottom/top docks, an x value for left/right docks.
    var boundary: CGFloat
    /// The dock's resting bar itself (AppKit screen coordinates, widgets and the profile button included). Popups and
    /// palettes are tested against this rect, not against the whole edge; nil falls back to the whole edge.
    var bar: CGRect? = nil

    /// The zone a dock's resting bar (AppKit screen coordinates) reserves on a display.
    /// The whole edge is reserved, not only the stretch the bar covers: like the macOS Dock, a short or
    /// off-centre dock keeps windows out of its entire edge, so the screen stays predictable.
    static func reserving(bar: CGRect, edge: DockEdge, screen: CGRect, visible: CGRect) -> ClearanceZone? {
        let gap = WindowClearanceMath.gap
        let boundary: CGFloat
        switch edge {
        case .bottom: boundary = bar.maxY + gap
        case .top: boundary = bar.minY - gap
        case .left: boundary = bar.maxX + gap
        case .right: boundary = bar.minX - gap
        case .floating: return nil
        }
        return ClearanceZone(screen: screen, visible: visible, edge: edge, boundary: boundary, bar: bar)
    }
}

/// What to do with one window: its new frame, or nil with the reason nothing changes.
struct ClearanceDecision: Equatable {
    var frame: CGRect?
    var action: String
}

enum WindowClearanceMath {
    /// Space between a window and the resting dock bar.
    static let gap: CGFloat = 6
    /// A window edge this close to the usable screen edge counts as filled or snapped to it. A little generous:
    /// with the macOS Dock shrunk to a sliver (SystemDock.swift) the usable edge can sit a few points in while
    /// Mission Control shows it, and apps round their snapped frames.
    static let tolerance: CGFloat = 12
    /// A window another app (Loop, Rectangle, macOS tiling) has just placed, that also reaches the far side of the usable
    /// area (maximised, a full-height half or third), counts as filled even with a gap of this size at the dock's
    /// edge: window managers leave a "padding" there, and the window is still a tile, not a floating window.
    static let externalTolerance: CGFloat = 40
    /// A snapped window isn't trimmed below this length (it is moved instead); and a screen with less room than
    /// this above the dock is left alone.
    static let minLength: CGFloat = 160
    /// How far a popup may come near the dock's resting bar sideways before it counts as overlapping it: the gap plus the
    /// theme's border and glow around the glass.
    static let barMargin: CGFloat = 10
    /// A popup or palette smaller than this on either side is a tooltip or a drag handle, not a window to move.
    static let minAuxiliarySide: CGFloat = 40
    private static let eps: CGFloat = 0.5

    /// Positions measured along the line from the dock's screen edge towards the opposite edge ("depth").
    private struct Depths {
        var near, far: CGFloat      // the window's edge nearest the dock, and its far edge
        var boundary: CGFloat       // where windows have to start
        var limit: CGFloat          // the far end of the usable area (below the menu bar, before another dock)
        var rest: CGFloat           // where a window filled to the usable area starts
    }

    private static func depths(_ r: CGRect, _ z: ClearanceZone) -> Depths? {
        let s = z.screen, v = z.visible
        switch z.edge {
        case .bottom: return Depths(near: r.minY - s.minY, far: r.maxY - s.minY, boundary: z.boundary - s.minY,
                                    limit: v.maxY - s.minY, rest: v.minY - s.minY)
        case .top: return Depths(near: s.maxY - r.maxY, far: s.maxY - r.minY, boundary: s.maxY - z.boundary,
                                 limit: s.maxY - v.minY, rest: s.maxY - v.maxY)
        case .left: return Depths(near: r.minX - s.minX, far: r.maxX - s.minX, boundary: z.boundary - s.minX,
                                  limit: v.maxX - s.minX, rest: v.minX - s.minX)
        case .right: return Depths(near: s.maxX - r.maxX, far: s.maxX - r.minX, boundary: s.maxX - z.boundary,
                                   limit: s.maxX - v.minX, rest: s.maxX - v.maxX)
        case .floating: return nil
        }
    }

    private static func rect(near: CGFloat, far: CGFloat, like r: CGRect, _ z: ClearanceZone) -> CGRect {
        let s = z.screen
        switch z.edge {
        case .bottom: return CGRect(x: r.minX, y: s.minY + near, width: r.width, height: far - near)
        case .top: return CGRect(x: r.minX, y: s.maxY - far, width: r.width, height: far - near)
        case .left: return CGRect(x: s.minX + near, y: r.minY, width: far - near, height: r.height)
        case .right, .floating: return CGRect(x: s.maxX - far, y: r.minY, width: far - near, height: r.height)
        }
    }

    /// Whether `r` reaches over the dock's bar (plus the margin) along the dock's edge. The depth was checked by the caller.
    private static func alongBar(_ r: CGRect, _ bar: CGRect, _ edge: DockEdge) -> Bool {
        switch edge {
        case .bottom, .top: return r.maxX > bar.minX - barMargin && r.minX < bar.maxX + barMargin
        case .left, .right: return r.maxY > bar.minY - barMargin && r.minY < bar.maxY + barMargin
        case .floating: return false
        }
    }

    /// True when the window spans a whole display, menu bar area included.
    static func coversDisplay(_ w: CGRect, _ screen: CGRect) -> Bool {
        w.minX <= screen.minX + 1 && w.maxX >= screen.maxX - 1 && w.minY <= screen.minY + 1 && w.maxY >= screen.maxY - 1
    }

    /// The frame a window should get so it stays out of the docks' strips, or nil with the reason it stays.
    /// `canResize` is false for windows that can't (or won't) change size: those are only moved.
    /// `external` is true when another app placed the window (no mouse button was involved): padded tiles then count as
    /// snapped too. `coverIsFullScreen` is false for a window that has a title bar's buttons: with the menu bar hidden
    /// the usable area is the whole display, so a window a manager maximised covers it all and is not full screen.
    /// `kind` is `.standard` for ordinary windows (the whole edge is reserved) and anything else for popups, palettes and
    /// dialogs (reminder pop-ups, floating panels): those are only moved, and only when they reach the dock's own rect.
    static func decide(_ w: CGRect, zones: [ClearanceZone], canResize: Bool = true, external: Bool = false,
                       coverIsFullScreen: Bool = true, kind: Kind = .standard) -> ClearanceDecision {
        guard w.width > 0, w.height > 0, !w.isInfinite, !w.isNull else { return ClearanceDecision(frame: nil, action: "no usable frame") }
        let popup = kind == .auxiliary || kind == .dialog
        let canResize = canResize && !popup
        if popup, w.width < minAuxiliarySide || w.height < minAuxiliarySide {
            return ClearanceDecision(frame: nil, action: "too small to be a window (tooltip or handle)")
        }
        var r = w
        var actions: [String] = []
        var why = "clear of the dock"
        for z in zones where z.edge != .floating && z.screen.contains(CGPoint(x: w.midX, y: w.midY)) {
            // A window over the whole display, menu bar area included, is full screen (a borderless game or video
            // player that doesn't report AXFullScreen): leave it as it is. macOS keeps ordinary windows below the
            // menu bar.
            if coverIsFullScreen, coversDisplay(w, z.screen) {
                return ClearanceDecision(frame: nil, action: "covers the whole display (full screen)")
            }
            guard let d = depths(r, z), d.near < d.boundary - eps else { continue }
            if popup, let bar = z.bar, !alongBar(r, bar, z.edge) { why = "not overlapping the dock's rect"; continue }
            let room = d.limit - d.boundary
            guard room >= minLength else { why = "less than \(Int(minLength)) pt of room above the dock"; continue }
            let h = d.far - d.near
            let snapped = !popup && (abs(d.near - d.rest) <= tolerance
                || (external && abs(d.near - d.rest) <= externalTolerance && abs(d.limit - d.far) <= externalTolerance))
            let near: CGFloat, far: CGFloat, how: String
            if canResize, snapped, d.far - d.boundary >= minLength {
                // Filled or snapped to the dock's edge: pull that edge back, keep the other one where it is.
                (near, far, how) = (d.boundary, d.far, "trimmed")
            } else if h <= room + eps {
                // Floating over the dock: slide it out, keep its size.
                (near, far, how) = (d.boundary, d.boundary + h, "moved")
            } else if canResize {
                // Taller than the room above the dock: fill that room.
                (near, far, how) = (d.boundary, min(max(d.far, d.boundary + minLength), d.limit), "trimmed")
            } else {
                // Can't be resized and doesn't fit: lift it as far as the top of the usable area allows.
                let shift = min(d.boundary - d.near, d.limit - d.far)
                guard shift > eps else { why = "can't be resized and has no room to move"; continue }
                (near, far, how) = (d.near + shift, d.far + shift, "moved partly")
            }
            r = rect(near: near, far: far, like: r, z)
            actions.append(how)
        }
        guard r != w else { return ClearanceDecision(frame: nil, action: why) }
        return ClearanceDecision(frame: r, action: actions.joined(separator: " + "))
    }

    /// The frame a window should get so it ends at the dock, or nil when it should stay as it is.
    static func adjusted(_ w: CGRect, zones: [ClearanceZone], canResize: Bool = true) -> CGRect? {
        decide(w, zones: zones, canResize: canResize).frame
    }

    /// Accessibility frames are top-left based with y growing down from the top of the main display.
    static func appKitFrame(axPosition p: CGPoint, size s: CGSize, primaryTop: CGFloat) -> CGRect {
        CGRect(x: p.x, y: primaryTop - p.y - s.height, width: s.width, height: s.height)
    }

    static func axPosition(of r: CGRect, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: r.minX, y: primaryTop - r.maxY)
    }

    /// Which windows are corrected: ordinary windows (and ones with no subrole, which some toolkits report) are
    /// moved and trimmed; dialogs and every other kind of free-standing window (floating panels, reminder pop-ups, system
    /// dialogs of an app) are only moved; sheets and drawers belong to a parent window and are left alone.
    enum Kind: Equatable { case standard, dialog, auxiliary, skip }
    static func kind(subrole: String?) -> Kind {
        switch subrole {
        case nil, "AXStandardWindow", "AXUnknown", "": return .standard
        case "AXDialog": return .dialog
        case "AXSheet", "AXDrawer": return .skip
        default: return .auxiliary   // AXFloatingWindow, AXSystemDialog, AXSystemFloatingWindow, anything new
        }
    }
}

/// Which apps and windows the service looks at, besides the subrole. Pure, so the tests can pin the rules.
enum ClearanceScope {
    /// The macOS Dock's window level (20): windows at or below it can end up under a dock of ours, which uses it. Above it
    /// are menus, status items, banners, alerts and the screen saver, which draw over the dock anyway.
    static var dockLevel: Int { Int(CGWindowLevelForKey(.dockWindow)) }

    /// An ordinary or accessory app is watched (reminder pop-ups may come from an agent without a Dock icon); the system's
    /// own agents (Dock, SystemUIServer, Control Center, Notification Center, Spotlight, loginwindow, the screen saver)
    /// are not. Apple's accessory apps all count as system UI; Apple's regular apps (Finder, Safari) are watched.
    static func watchable(policy: NSApplication.ActivationPolicy, bundleID: String?) -> Bool {
        switch policy {
        case .regular: return true
        case .accessory: return !(bundleID ?? "").hasPrefix("com.apple.")
        default: return false
        }
    }

    static func watchable(_ app: NSRunningApplication) -> Bool {
        app.processIdentifier != getpid() && watchable(policy: app.activationPolicy, bundleID: app.bundleIdentifier)
    }

    /// Why a window at this window-list level is left alone, or nil when it may be moved.
    static func levelReason(layer: Int) -> String? {
        if layer < 0 { return "level \(layer) is below the windows (desktop)" }
        if layer > dockLevel { return "level \(layer) is above the dock's (menus, status items, banners)" }
        return nil
    }

    /// The window-list level of the window an Accessibility frame (top-left based, like the list) belongs to.
    static func layer(pid: pid_t, frame f: CGRect, in listed: [FullScreenWatch.Window]) -> Int? {
        listed.first { $0.pid == pid && abs($0.frame.minX - f.minX) <= 2 && abs($0.frame.minY - f.minY) <= 2
            && abs($0.frame.width - f.width) <= 2 && abs($0.frame.height - f.height) <= 2 }?.layer
    }

    /// Every window on screen with its level (no permission needed).
    static func onScreenWindows() -> [FullScreenWatch.Window] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { d in
            guard let pid = d[kCGWindowOwnerPID as String] as? Int, let layer = d[kCGWindowLayer as String] as? Int,
                  let b = d[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return FullScreenWatch.Window(pid: pid_t(pid), owner: d[kCGWindowOwnerName as String] as? String ?? "", layer: layer, frame: r,
                                          number: d[kCGWindowNumber as String] as? Int ?? 0)
        }
    }
}

final class WindowClearance {
    static let shared = WindowClearance()

    /// What a check needs from the main thread, read once per batch.
    private struct Snapshot {
        /// Zones with the display's current visible frame (the macOS Dock may have come or gone since layout),
        /// without the displays that show a full-screen app.
        var zones: [ClearanceZone]
        var primaryTop: CGFloat
        /// Every window on screen with its level (only read when asked: the once-a-second list watch already has one).
        var listed: [FullScreenWatch.Window] = []
    }

    private struct Facts {
        var element: AXUIElement
        var pid: pid_t
        var app: String
        var subrole: String
        var kind: WindowClearanceMath.Kind
        var frame: CGRect
        var axPosition: CGPoint
        var sizeSettable: Bool
    }

    private enum Inspection {
        case skipped(app: String, reason: String)
        case unreadable(app: String)
        case window(Facts)
    }

    /// What the service remembers about one window between looks: its plan (settle model, guards) and whether a look is already booked.
    private struct Track {
        var window: AXUIElement
        var plan = ClearancePlan()
        var recheckDue: TimeInterval?
        var touched: TimeInterval
    }

    /// When a mouse button was last down or came up, from any thread: a window that moves with no button involved was
    /// placed by another app (Loop, Rectangle, macOS tiling), not dragged by the user.
    private final class HeldMemory {
        private let lock = NSLock()
        private var at: TimeInterval = -.infinity
        func mark() { lock.lock(); at = ProcessInfo.processInfo.systemUptime; lock.unlock() }
        var recently: Bool {
            lock.lock(); defer { lock.unlock() }
            return ProcessInfo.processInfo.systemUptime - at < 1.5
        }
    }

    // Main thread.
    private var started = false
    private var zones: [ClearanceZone] = []
    private var pending: [AXUIElement] = []
    private var flushItem: DispatchWorkItem?
    private var sweepItem: DispatchWorkItem?
    private var frontItem: DispatchWorkItem?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var mouseMonitor: Any?
    private var trustTimer: Timer?
    private var wasTrusted = false

    /// Every Accessibility call runs here, so a busy app can't stall the docks.
    private let queue = DispatchQueue(label: "DockDock.WindowClearance", qos: .utility)
    private var observers: [pid_t: AXObserver] = [:]
    private var tracks: [Track] = []
    private let mouseHeld = HeldMemory()

    private let journalLock = NSLock()
    private var journal: [String] = []
    /// Window decisions only (what happened to which window and why), for the report.
    private var decisions: [String] = []

    private init() {}

    // MARK: Start

    /// Starts watching windows. Never called for snapshot or self-test runs, so tests can't move real windows.
    func start() {
        guard !started else { return }
        started = true
        let wnc = NSWorkspace.shared.notificationCenter
        func listen(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: body)))
        }
        func runningApp(_ note: Notification) -> NSRunningApplication? {
            note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }
        listen(wnc, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            guard let app = runningApp(note) else { return }
            self?.appAppeared(app, delays: [0.05, 0.7], why: "app activated")
        }
        listen(wnc, NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            guard let app = runningApp(note) else { return }
            // Windows appear over the first seconds of a launch, and restored ones are placed late.
            self?.appAppeared(app, delays: [0.8, 2.5, 6], why: "app launched")
        }
        listen(wnc, NSWorkspace.didUnhideApplicationNotification) { [weak self] note in
            guard let app = runningApp(note) else { return }
            self?.appAppeared(app, delays: [0.2], why: "app unhidden")
        }
        listen(wnc, NSWorkspace.didTerminateApplicationNotification) { [weak self] note in
            guard let pid = runningApp(note)?.processIdentifier else { return }
            self?.queue.async { self?.dropObserver(pid) }
        }
        // Windows of another Space can't be listed from here: look when it comes to the front.
        listen(wnc, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.scheduleSweep(after: 0.5, why: "Space changed") }
        listen(wnc, NSWorkspace.didWakeNotification) { [weak self] _ in self?.scheduleSweep(after: 2, why: "wake") }
        listen(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in
            self?.scheduleSweep(after: 1, why: "displays changed")
        }
        // Zoom (green button, double-click on the title bar), tiling and dragging all end with a mouse button
        // coming up: look at the frontmost app's windows then, even if the app never announced the change.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.mouseCameUp() }
        // Accessibility can be granted while DockDock runs: start watching as soon as it is. macOS announces changes
        // to the list; while it is still off, a slow poll covers a missed announcement. Once on, nothing polls.
        wasTrusted = AXIsProcessTrusted()
        listen(DistributedNotificationCenter.default(), Notification.Name("com.apple.accessibility.api")) { [weak self] _ in
            // The announcement comes slightly before the permission reads as granted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.checkTrust() }
        }
        armTrustPoll()
        note("started trusted=\(wasTrusted)")
        docksChanged()
        observeAll()
        scheduleSweep(after: 0.6, why: "start")
    }

    private func checkTrust() {
        let trusted = AXIsProcessTrusted()
        if trusted && !wasTrusted {
            note("Accessibility granted")
            observeAll()
            scheduleSweep(after: 0.6, why: "Accessibility granted")
        }
        wasTrusted = trusted
        armTrustPoll()
    }

    /// Polls every 10 s while Accessibility is off, and not at all once it is on.
    private func armTrustPoll() {
        if wasTrusted { trustTimer?.invalidate(); trustTimer = nil; return }
        guard trustTimer == nil else { return }
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.checkTrust() }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        trustTimer = t
    }

    /// Called after a dock lays itself out: recomputes where windows stop and fixes windows already in the way.
    func docksChanged() {
        guard started, let app = AppDelegate.shared else { return }
        let new = app.orderedControllers.compactMap(\.clearanceZone)
        guard new != zones else { return }
        zones = new
        note("zones: " + (new.isEmpty ? "none" : new.map(describe).joined(separator: "; ")))
        if !new.isEmpty { scheduleSweep(after: 0.6, why: "dock changed") }
    }

    // MARK: Events (main thread)

    private func appAppeared(_ app: NSRunningApplication, delays: [Double], why: String) {
        guard ClearanceScope.watchable(app) else { return }
        let pid = app.processIdentifier
        queue.async { [weak self] in self?.observe(pid: pid, attempt: 0) }
        recheck(pid, at: delays, why: why)
    }

    private func mouseCameUp() {
        mouseHeld.mark()
        guard !zones.isEmpty, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() else { return }
        frontItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.recheck(pid, at: [0], why: "mouse up", motion: true) }
        frontItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    func recheck(_ pid: pid_t, at delays: [Double], why: String, motion: Bool = false) {
        for d in delays {
            queue.asyncAfter(deadline: .now() + d) { [weak self] in self?.checkWindows(of: pid, why: why, motion: motion) }
        }
    }

    fileprivate func enqueue(_ element: AXUIElement, _ notification: String) {
        guard !zones.isEmpty else { return }
        clearanceLog.debug("event \(notification, privacy: .public)")
        if !pending.contains(where: { CFEqual($0, element) }) { pending.append(element) }
        if notification == kAXWindowCreatedNotification as String {
            // Apps often place a new window a moment after creating it, and a pop-up may be placed again once its content is laid out.
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success { recheck(pid, at: [0.1, 0.5, 1.5, 4], why: "window created") }
        }
        scheduleFlush(after: 0.08)
    }

    private func scheduleFlush(after delay: Double) {
        flushItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.flush() }
        flushItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func flush() {
        // Still dragging or resizing by hand: wait for the mouse to come up.
        if NSEvent.pressedMouseButtons != 0 { mouseHeld.mark(); scheduleFlush(after: 0.2); return }
        let list = pending
        pending.removeAll()
        guard !list.isEmpty else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let snap = self.snapshot()
            for element in list {
                // Some apps report their application element instead of the window: check its focused window.
                if self.attr(element, kAXRoleAttribute) as? String == kAXWindowRole {
                    var pid: pid_t = 0
                    if AXUIElementGetPid(element, &pid) == .success { self.registerWindow(pid, element) }
                    self.check(element, snap, why: "window event", motion: true)
                } else {
                    // An app-level event (activated, shown, focus changed): look at all of the app's windows, not only the
                    // focused one, because a pop-up (a reminder) usually isn't focused.
                    var pid: pid_t = 0
                    if AXUIElementGetPid(element, &pid) == .success { self.checkWindows(of: pid, why: "app event", motion: true) }
                }
            }
        }
    }

    private func scheduleSweep(after delay: Double, why: String) {
        sweepItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.sweep(why) }
        sweepItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Every visible app's windows: after a dock appears, grows or moves, a Space or display change, or wake.
    private func sweep(_ why: String) {
        guard !zones.isEmpty, AXIsProcessTrusted() else {
            clearanceLog.debug("sweep (\(why, privacy: .public)) skipped: zones=\(self.zones.count, privacy: .public) trusted=\(AXIsProcessTrusted(), privacy: .public)")
            return
        }
        let me = getpid()
        let pids = NSWorkspace.shared.runningApplications
            .filter { ClearanceScope.watchable($0) && !$0.isHidden && $0.processIdentifier != me }
            .map(\.processIdentifier)
        queue.async { [weak self] in
            guard let self else { return }
            self.note("sweep (\(why)) over \(pids.count) apps")
            for pid in pids { self.checkWindows(of: pid, why: "sweep: \(why)") }
        }
    }

    // MARK: Window list safety net (main thread)

    private var listWatch = WindowListWatch()

    /// Called once a second (FullScreenWatch's scan, no extra timer) with every window on screen. An app that never
    /// posts move events (Teams, some Electron apps) is caught here: a window that reaches into a strip with a frame we
    /// haven't seen gets an Accessibility look, which then settles and corrects like any other.
    func windowListSeen(_ windows: [FullScreenWatch.Window]) {
        guard started, !zones.isEmpty, wasTrusted else { return }
        let snap = makeSnapshot(withList: false)
        guard !snap.zones.isEmpty else { listWatch = WindowListWatch(); return }
        let me = getpid()
        // Ordinary windows (level 0) and floating panels, modal panels and pop-ups up to the dock's own level.
        let entries: [WindowListWatch.Entry] = windows.compactMap { w in
            guard ClearanceScope.levelReason(layer: w.layer) == nil, w.number != 0, w.pid != me else { return nil }
            let f = w.frame   // top-left based
            return WindowListWatch.Entry(number: w.number, pid: w.pid,
                                         frame: CGRect(x: f.minX, y: snap.primaryTop - f.maxY, width: f.width, height: f.height),
                                         layer: w.layer)
        }
        for pid in listWatch.pidsToCheck(entries, zones: snap.zones)
        where NSRunningApplication(processIdentifier: pid).map(ClearanceScope.watchable) == true {
            clearanceLog.debug("window list: \(self.logName(pid), privacy: .public) has a window reaching into the dock strip")
            recheck(pid, at: [0.05], why: "window list", motion: true)
        }
    }

    // MARK: Observers (work queue)

    private func observeAll() {
        let me = getpid()
        let pids = NSWorkspace.shared.runningApplications
            .filter { ClearanceScope.watchable($0) && $0.processIdentifier != me }.map(\.processIdentifier)
        queue.async { [weak self] in for pid in pids { self?.observe(pid: pid, attempt: 0) } }
    }

    /// One observer per app. A freshly launched app may refuse at first: ask again a few times.
    private func observe(pid: pid_t, attempt: Int) {
        guard AXIsProcessTrusted(), observers[pid] == nil, pid != getpid() else { return }
        var made: AXObserver?
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        guard AXObserverCreate(pid, clearanceCallback, &made) == .success, let obs = made else {
            retryObserve(pid, attempt, "observer not created")
            return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var created = false
        for n in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
                  kAXApplicationShownNotification, kAXApplicationActivatedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowDeminiaturizedNotification] {
            let err = AXObserverAddNotification(obs, element, n as CFString, refcon)
            if n == kAXWindowCreatedNotification { created = err == .success || err == .notificationAlreadyRegistered }
        }
        guard created else { retryObserve(pid, attempt, "window-created events refused"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        observers[pid] = obs
        clearanceLog.debug("observing \(self.logName(pid), privacy: .public)")
    }

    private func retryObserve(_ pid: pid_t, _ attempt: Int, _ problem: String) {
        let delays: [Double] = [1, 3, 8]
        guard attempt < delays.count else { note("\(appName(pid)): gave up observing (\(problem))"); return }
        queue.asyncAfter(deadline: .now() + delays[attempt]) { [weak self] in self?.observe(pid: pid, attempt: attempt + 1) }
    }

    private func dropObserver(_ pid: pid_t) {
        guard let obs = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
    }

    /// Not every app reports window moves on its application element: ask the window itself too.
    private func registerWindow(_ pid: pid_t, _ win: AXUIElement) {
        guard let obs = observers[pid] else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(obs, win, n as CFString, refcon)
        }
    }

    // MARK: Checking windows (work queue)

    /// Main-thread facts, read once per batch. Safe to call from any thread.
    private func snapshot() -> Snapshot {
        Thread.isMainThread ? makeSnapshot() : DispatchQueue.main.sync { makeSnapshot() }
    }

    private func makeSnapshot(withList: Bool = true) -> Snapshot {
        let screens = NSScreen.screens
        let live: [ClearanceZone] = zones.compactMap { z in
            guard let s = screens.first(where: { $0.frame == z.screen }) else { return nil }
            // Not on a display that shows a full-screen app: the docks there have stepped aside.
            if FullScreenWatch.shared.covers(s) { return nil }
            var z = z
            z.visible = s.visibleFrame
            return z
        }
        return Snapshot(zones: live, primaryTop: screens.first?.frame.maxY ?? 0,
                        listed: withList && !live.isEmpty ? ClearanceScope.onScreenWindows() : [])
    }

    private func checkWindows(of pid: pid_t, why: String, motion: Bool = false) {
        guard pid != getpid(), AXIsProcessTrusted() else { return }
        let snap = snapshot()
        guard !snap.zones.isEmpty else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement] else {
            clearanceLog.debug("\(self.logName(pid), privacy: .public): no window list (\(why, privacy: .public))")
            return
        }
        for w in wins {
            registerWindow(pid, w)
            check(w, snap, why: why, motion: motion)
        }
    }

    private func inspect(_ win: AXUIElement, primaryTop top: CGFloat, listed: [FullScreenWatch.Window]) -> Inspection {
        AXUIElementSetMessagingTimeout(win, 0.3)
        var pid: pid_t = 0
        guard AXUIElementGetPid(win, &pid) == .success else { return .skipped(app: "?", reason: "no process") }
        let app = appName(pid)
        // A busy app (Teams in a meeting, say) answers late: a timed-out read is "try again", not "not a window".
        var roleValue: CFTypeRef?
        let roleError = AXUIElementCopyAttributeValue(win, kAXRoleAttribute as CFString, &roleValue)
        if roleError == .cannotComplete || roleError == .failure { return .unreadable(app: app) }
        guard roleError == .success, roleValue as? String == kAXWindowRole else { return .skipped(app: app, reason: "not a window") }
        let subrole = attr(win, kAXSubroleAttribute) as? String
        let kind = WindowClearanceMath.kind(subrole: subrole)
        guard kind != .skip else { return .skipped(app: app, reason: "subrole \(subrole ?? "-")") }
        if (attr(win, "AXFullScreen") as? Bool) == true { return .skipped(app: app, reason: "full screen") }
        if (attr(win, kAXMinimizedAttribute) as? Bool) == true { return .skipped(app: app, reason: "minimised") }
        guard let pos = point(win), let size = size(win) else { return .unreadable(app: app) }
        // Popups, palettes and dialogs: only the ones that are on screen at a level a dock can hide (the window list says;
        // its frames are top-left based like Accessibility's). Menus, status item windows and banners sit above the dock.
        if kind != .standard {
            let layer = ClearanceScope.layer(pid: pid, frame: CGRect(origin: pos, size: size), in: listed)
            if let layer, let why = ClearanceScope.levelReason(layer: layer) { return .skipped(app: app, reason: why) }
            if layer == nil, kind == .auxiliary { return .skipped(app: app, reason: "not on screen (hidden, another Space or not yet shown)") }
        }
        var settable: DarwinBoolean = false
        let canSize = AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &settable) == .success && settable.boolValue
        return .window(Facts(element: win, pid: pid, app: app, subrole: subrole ?? "-", kind: kind,
                             frame: WindowClearanceMath.appKitFrame(axPosition: pos, size: size, primaryTop: top),
                             axPosition: pos, sizeSettable: canSize))
    }

    /// Waits before looking again at a window the app didn't answer for (it is busy): three more tries.
    private static let unreadableRetries: [Double] = [1.2, 3, 7]

    private func check(_ win: AXUIElement, _ snap: Snapshot, why: String, retry tries: Int = 0, held: Int = 0, motion: Bool = false) {
        guard !snap.zones.isEmpty, AXIsProcessTrusted() else { return }
        // A mouse button is down (a drag or a resize by hand): don't touch any window until it comes up.
        switch MouseHoldGate.decide(pressed: NSEvent.pressedMouseButtons, waited: held) {
        case .proceed: break
        case .wait(let delay):
            mouseHeld.mark()
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.check(win, self.snapshot(), why: why, retry: tries, held: held + 1, motion: motion)
            }
            return
        case .giveUp:
            clearanceLog.debug("mouse held for \(MouseHoldGate.maxWaits, privacy: .public) checks in a row: giving up on this window (the mouse-up check will look again)")
            return
        }
        var winPID: pid_t = 0
        AXUIElementGetPid(win, &winPID)
        switch inspect(win, primaryTop: snap.primaryTop, listed: snap.listed) {
        case .skipped(let app, let reason):
            clearanceLog.debug("\(LogRedaction.token(app, pid: winPID), privacy: .public) window skipped: \(reason, privacy: .public)")
        case .unreadable(let app):
            let more = tries < Self.unreadableRetries.count
            note(app: app, pid: winPID, level: .info) { "\($0) window \(self.tag(win)): frame unreadable, the app did not answer (\(why))" + (more ? ", trying again" : ", giving up until the next event") }
            if more {
                queue.asyncAfter(deadline: .now() + Self.unreadableRetries[tries]) { [weak self] in
                    guard let self else { return }
                    self.check(win, self.snapshot(), why: why, retry: tries + 1, motion: motion)
                }
            }
        case .window(let f):
            let now = ProcessInfo.processInfo.systemUptime
            let external = !mouseHeld.recently
            let i = trackIndex(win, now: now)
            let tokenName = LogRedaction.token(f.app, pid: f.pid)
            let step = tracks[i].plan.look(frame: f.frame, now: now, motion: motion, external: external, zones: snap.zones,
                                           canSize: f.kind == .standard && f.sizeSettable, kind: f.kind, hasButtons: { self.hasWindowButtons(win) })
            switch step {
            case .leave(let reason):
                clearanceLog.debug("\(tokenName, privacy: .public) \(self.tag(win), privacy: .public) \(NSStringFromRect(f.frame), privacy: .public): \(reason, privacy: .public)")
                if reason != "clear of the dock", reason != "not overlapping the dock's rect", reason != "covers the whole display (full screen)", reason != "this is the frame we set" {
                    note(app: f.app, pid: f.pid) { "\($0) window \(self.tag(win)) \(self.fmt(f.frame)) overlaps the dock but is left alone: \(reason)" }
                }
            case .wait(let delay, let reason):
                clearanceLog.debug("\(tokenName, privacy: .public) \(self.tag(win), privacy: .public) \(NSStringFromRect(f.frame), privacy: .public): \(reason, privacy: .public), waiting \(Int(delay * 1000), privacy: .public) ms")
                bookRecheck(win, in: delay, why: why, motion: motion)
            case .backedOff(let remaining):
                clearanceLog.debug("\(tokenName, privacy: .public) \(self.tag(win), privacy: .public): backing off for \(Int(remaining * 1000), privacy: .public) ms more")
                bookRecheck(win, in: remaining + 0.05, why: why, motion: false)
            case .backOff(let until):
                note(app: f.app, pid: f.pid) { "\($0) window \(self.tag(win)) \(self.fmt(f.frame)): the app put the window back \(ClearanceSettle.maxReapplies + 1) times within \(Int(ClearanceSettle.reapplyWindow)) s of our change; backing off for \(Int(ClearanceSettle.backoff)) s instead of fighting it" }
                bookRecheck(win, in: until - now + 0.05, why: why, motion: false)
            case .refused(let reason):
                note(app: f.app, pid: f.pid) { "\($0) window \(self.tag(win)) \(self.fmt(f.frame)) is under the dock but was not changed: \(reason) (the app resizes it itself)" }
            case .write(let target, let how):
                apply(f, target: target, action: how, snap: snap, why: why)
            }
        }
    }

    private func apply(_ f: Facts, target: CGRect, action: String, snap: Snapshot, why: String) {
        let win = f.element
        let sizeChanges = abs(target.width - f.frame.width) > 0.5 || abs(target.height - f.frame.height) > 0.5
        // Shrink first, then move: the window never grows past the screen on the way.
        if sizeChanges { setSize(win, target.size) }
        // An app may move the window while resizing it: read the position again before placing it.
        let pos = sizeChanges ? (point(win) ?? f.axPosition) : f.axPosition
        let want = WindowClearanceMath.axPosition(of: target, primaryTop: snap.primaryTop)
        if abs(want.x - pos.x) > 0.5 || abs(want.y - pos.y) > 0.5 { setPosition(win, want) }
        // Did the app take it? (Minimum sizes, character grids and apps that lay out again can say no.)
        var got: CGRect?
        if let p = point(win), let s = size(win) { got = WindowClearanceMath.appKitFrame(axPosition: p, size: s, primaryTop: snap.primaryTop) }
        let now = ProcessInfo.processInfo.systemUptime
        let result = tracks[trackIndex(win, now: now)].plan.wrote(target: target, from: f.frame, actual: got, now: now)
        note(app: f.app, pid: f.pid) { "\($0) window \(self.tag(win)) [\(f.subrole)] \(self.fmt(f.frame)) -> \(self.fmt(target)): \(action) (\(why)); \(result)" }
        // Look again once the app has settled: it may animate, or lay the window out again.
        queue.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self else { return }
            self.check(win, self.snapshot(), why: "verify", motion: true)
        }
    }

    // MARK: Settle tracking (work queue)

    private func trackIndex(_ win: AXUIElement, now: TimeInterval) -> Int {
        tracks.removeAll { now - $0.touched > 120 }
        if let i = tracks.firstIndex(where: { CFEqual($0.window, win) }) { tracks[i].touched = now; return i }
        if tracks.count >= 64 { tracks.removeFirst() }
        tracks.append(Track(window: win, touched: now))
        return tracks.count - 1
    }

    /// Looks at the window again in `delay` seconds, unless a look is already booked for around then.
    private func bookRecheck(_ win: AXUIElement, in delay: TimeInterval, why: String, motion: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let i = trackIndex(win, now: now)
        if let due = tracks[i].recheckDue, due > now, due <= now + delay + 0.05 { return }
        tracks[i].recheckDue = now + delay
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.check(win, self.snapshot(), why: why, motion: motion)
        }
    }

    /// Ordinary windows have a close, minimise or zoom button; a borderless game or video window doesn't.
    private func hasWindowButtons(_ win: AXUIElement) -> Bool {
        [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute].contains { attr(win, $0) != nil }
    }

    // MARK: Report

    /// Puts a plain-text report on the clipboard: displays, zones, every window with what would happen to it,
    /// and the last decisions. Reads windows, never moves them.
    func copyReport() {
        queue.async { [weak self] in
            guard let self else { return }
            let text = self.buildReport()
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                NSSound(named: "Pop")?.play()
            }
        }
    }

    private func buildReport() -> String {
        let info = DispatchQueue.main.sync { () -> (String, Snapshot) in
            var lines: [String] = []
            let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            lines.append("DockDock \(v) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
            lines.append("This report names the apps whose windows it looked at (no window titles); check it before you share it.")
            lines.append("service running: \(started), Accessibility granted: \(AXIsProcessTrusted() ? "YES" : "NO (nothing can be corrected)")")
            lines.append("Replace the macOS Dock: \(Store.shared.settings.replaceSystemDock ? "on" : "off")")
            for (i, s) in NSScreen.screens.enumerated() {
                let f = s.frame, vis = s.visibleFrame
                lines.append("display \(i)\(i == 0 ? " (primary)" : ""): frame \(fmt(f)) visibleFrame \(fmt(vis)) scale \(s.backingScaleFactor)"
                             + " (what window managers use: room taken at bottom \(Int(vis.minY - f.minY)), left \(Int(vis.minX - f.minX)), right \(Int(f.maxX - vis.maxX)), top \(Int(f.maxY - vis.maxY)))"
                             + (FullScreenWatch.shared.covers(s) ? " FULL SCREEN" : ""))
            }
            for c in AppDelegate.shared?.orderedControllers ?? [] { lines.append(c.clearanceStatus) }
            lines.append("configured zones: " + (zones.isEmpty ? "none (no always-visible dock keeps windows clear)" : zones.map(describe).joined(separator: "; ")))
            return (lines.joined(separator: "\n"), makeSnapshot())
        }
        var out = [info.0, "live zones: " + (info.1.zones.isEmpty ? "none" : info.1.zones.map(describe).joined(separator: "; ")),
                   "observed apps: \(observers.count)", "", "Windows now (nothing is moved by this report):"]
        let me = getpid()
        var listed = 0, underDock = 0, noList = 0
        for app in NSWorkspace.shared.runningApplications where ClearanceScope.watchable(app) && !app.isHidden && app.processIdentifier != me {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.3)
            guard let wins = attr(el, kAXWindowsAttribute) as? [AXUIElement] else {
                out.append("  \(app.localizedName ?? "?"): no window list over Accessibility")
                noList += 1
                continue
            }
            for w in wins {
                switch inspect(w, primaryTop: info.1.primaryTop, listed: info.1.listed) {
                case .skipped(let a, let reason): out.append("  \(a): skipped: \(reason)")
                case .unreadable(let a): out.append("  \(a): frame unreadable (the app did not answer)")
                case .window(let f):
                    listed += 1
                    // As the service would see it: a window without a title bar's buttons that covers the display is full screen.
                    let covers = info.1.zones.contains { WindowClearanceMath.coversDisplay(f.frame, $0.screen) }
                    let d = WindowClearanceMath.decide(f.frame, zones: info.1.zones, canResize: f.kind == .standard && f.sizeSettable,
                                                       external: true, coverIsFullScreen: !(covers && hasWindowButtons(w)), kind: f.kind)
                    if d.frame != nil { underDock += 1 }
                    let role = f.kind == .standard ? "" : (f.kind == .dialog ? ", dialog: moved only" : ", popup/palette: moved only, tested against the dock's own rect")
                    out.append("  \(f.app) [\(f.subrole)\(f.sizeSettable ? "" : ", fixed size")\(role)] \(fmt(f.frame)): "
                               + (d.frame.map { "would become \(fmt($0)) (\(d.action))" }
                                  ?? (d.action == "clear of the dock" ? d.action : "skipped: " + d.action)))
                }
            }
        }
        out.insert("windows listed: \(listed), under the dock: \(underDock), apps without a window list: \(noList)", at: 4)
        journalLock.lock()
        out.append(contentsOf: ["", "Last 20 window decisions:"] + decisions.suffix(20).map { "  " + $0 })
        out.append(contentsOf: ["", "Last 20 service lines (zones, sweeps, observers):"] + journal.suffix(20).map { "  " + $0 })
        journalLock.unlock()
        return out.joined(separator: "\n")
    }

    // MARK: Log

    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// Logs a decision and keeps it for the report. The system log gets the app as pid + a short hash (LogRedaction), never
    /// its name: Copy Diagnostics promises no app names. The journal, which only the opt-in Window Clearance Report
    /// prints, keeps the real name.
    private func note(app: String, pid: pid_t, level: OSLogType = .default, _ build: (String) -> String) {
        let logText = build(LogRedaction.token(app, pid: pid))
        clearanceLog.log(level: level, "\(logText, privacy: .public)")
        let line = build(app)
        keep(line)
        journalLock.lock()
        decisions.append("\(stamp.string(from: Date())) \(line)")
        if decisions.count > 100 { decisions.removeFirst(decisions.count - 100) }
        journalLock.unlock()
    }

    private func note(_ text: String, _ level: OSLogType = .default) {
        clearanceLog.log(level: level, "\(text, privacy: .public)")
        keep(text)
    }

    private func keep(_ text: String) {
        journalLock.lock()
        journal.append("\(stamp.string(from: Date())) \(text)")
        if journal.count > 200 { journal.removeFirst(journal.count - 200) }
        journalLock.unlock()
    }

    private func describe(_ z: ClearanceZone) -> String {
        "\(z.edge.rawValue) edge of \(fmt(z.screen)) reserves up to \(Int(z.boundary))"
    }

    private func fmt(_ r: CGRect) -> String {
        "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))"
    }

    private func tag(_ win: AXUIElement) -> String { "#" + String(CFHash(win) & 0xfff, radix: 16) }

    private func logName(_ pid: pid_t) -> String { LogRedaction.token(appName(pid), pid: pid) }

    private func appName(_ pid: pid_t) -> String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)" }

    // MARK: AX helpers

    private func setSize(_ win: AXUIElement, _ s: CGSize) {
        var v = s
        if let value = AXValueCreate(.cgSize, &v) { AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, value) }
    }

    private func setPosition(_ win: AXUIElement, _ p: CGPoint) {
        var v = p
        if let value = AXValueCreate(.cgPoint, &v) { AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, value) }
    }

    private func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    private func point(_ el: AXUIElement) -> CGPoint? {
        guard let v = attr(el, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    private func size(_ el: AXUIElement) -> CGSize? {
        guard let v = attr(el, kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }
}

private let clearanceCallback: AXObserverCallback = { _, element, notification, refcon in
    guard let refcon else { return }
    Unmanaged<WindowClearance>.fromOpaque(refcon).takeUnretainedValue().enqueue(element, notification as String)
}
