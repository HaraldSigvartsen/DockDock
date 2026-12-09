import AppKit
import ApplicationServices
import os

private let clearanceLog = Logger(subsystem: "app.dockdock.mac", category: "windows")

// MARK: - Keep windows clear of always-visible docks
//
// The macOS Dock takes its strip out of `NSScreen.visibleFrame`, so maximised, filled and snapped windows
// (macOS tiling, Rectangle, Vorssaint …) end just above it. A third-party dock can't change visibleFrame,
// so DockDock does what taskbar apps do: when a window of the frontmost app is moved or resized so that it
// reaches the screen edge under an always-visible dock, its edge is pulled back to just before the dock.
// Uses Accessibility (which DockDock already asks for); without it nothing happens.

/// Where windows stop for one always-visible edge dock, in AppKit screen coordinates.
struct ClearanceZone: Equatable {
    /// The display's full frame and its visibleFrame (menu bar and the macOS Dock already left out).
    var screen: CGRect
    var visible: CGRect
    var edge: DockEdge
    /// The line windows end at: a y value for bottom/top docks, an x value for left/right docks.
    var boundary: CGFloat
}

enum WindowClearanceMath {
    /// Space between a window and the resting dock bar.
    static let gap: CGFloat = 6
    /// A window edge this close to the usable screen edge counts as filled or snapped to it.
    static let tolerance: CGFloat = 6
    /// Windows aren't trimmed below this length (they'd become unusable); they stay as they are instead.
    static let minLength: CGFloat = 160

    /// The frame a window should get so it ends at the dock, or nil when it should stay as it is.
    /// Only windows that reach the dock's screen edge (filled, maximised or snapped there) are trimmed:
    /// a window dragged partly behind the dock, or past the screen edge, keeps its place, as with the macOS Dock.
    static func adjusted(_ w: CGRect, zones: [ClearanceZone]) -> CGRect? {
        guard w.width > 0, w.height > 0, !w.isInfinite else { return nil }
        var r = w
        var changed = false
        for z in zones where z.screen.contains(CGPoint(x: w.midX, y: w.midY)) {
            // A window over the whole display, menu bar area included, is full screen (a borderless game or video
            // player that doesn't report AXFullScreen): leave it as it is. macOS keeps ordinary windows below the
            // menu bar.
            if w.minX <= z.screen.minX + 1, w.maxX >= z.screen.maxX - 1,
               w.minY <= z.screen.minY + 1, w.maxY >= z.screen.maxY - 1 { return nil }
            switch z.edge {
            case .bottom:
                guard r.minY < z.boundary - 0.5, r.minY >= z.screen.minY - 1, r.minY <= z.visible.minY + tolerance,
                      r.maxY - z.boundary >= minLength else { continue }
                r = CGRect(x: r.minX, y: z.boundary, width: r.width, height: r.maxY - z.boundary)
            case .top:
                guard r.maxY > z.boundary + 0.5, r.maxY <= z.screen.maxY + 1, r.maxY >= z.visible.maxY - tolerance,
                      z.boundary - r.minY >= minLength else { continue }
                r = CGRect(x: r.minX, y: r.minY, width: r.width, height: z.boundary - r.minY)
            case .left:
                guard r.minX < z.boundary - 0.5, r.minX >= z.screen.minX - 1, r.minX <= z.visible.minX + tolerance,
                      r.maxX - z.boundary >= minLength else { continue }
                r = CGRect(x: z.boundary, y: r.minY, width: r.maxX - z.boundary, height: r.height)
            case .right:
                guard r.maxX > z.boundary + 0.5, r.maxX <= z.screen.maxX + 1, r.maxX >= z.visible.maxX - tolerance,
                      z.boundary - r.minX >= minLength else { continue }
                r = CGRect(x: r.minX, y: r.minY, width: z.boundary - r.minX, height: r.height)
            case .floating:
                continue
            }
            changed = true
        }
        return changed ? r : nil
    }

    /// Accessibility frames are top-left based with y growing down from the top of the main display.
    static func appKitFrame(axPosition p: CGPoint, size s: CGSize, primaryTop: CGFloat) -> CGRect {
        CGRect(x: p.x, y: primaryTop - p.y - s.height, width: s.width, height: s.height)
    }

    static func axPosition(of r: CGRect, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: r.minX, y: primaryTop - r.maxY)
    }
}

final class WindowClearance {
    static let shared = WindowClearance()

    private var started = false
    private var zones: [ClearanceZone] = []
    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var pending: [AXUIElement] = []
    private var flushItem: DispatchWorkItem?
    private var sweepItem: DispatchWorkItem?
    private var tokens: [NSObjectProtocol] = []
    private var trustTimer: Timer?
    private var wasTrusted = false
    /// Recent adjustments, so an app that resizes its window back can't start a tug of war.
    private var recent: [(window: AXUIElement, at: Date, count: Int)] = []

    private init() {}

    /// Starts watching windows. Never called for snapshot or self-test runs, so tests can't move real windows.
    func start() {
        guard !started else { return }
        started = true
        let wnc = NSWorkspace.shared.notificationCenter
        tokens.append(wnc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                      queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.watch(app)
            if let app { self?.checkWindows(of: app.processIdentifier) }
        })
        // Accessibility can be granted while DockDock runs: start watching as soon as it is. macOS announces changes
        // to the list; while it is still off, a slow poll covers a missed announcement. Once on, nothing polls.
        wasTrusted = AXIsProcessTrusted()
        tokens.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            // The announcement comes slightly before the permission reads as granted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.checkTrust() }
        })
        armTrustPoll()
        docksChanged()
        watchFrontmost()
        scheduleSweep()
    }

    private func checkTrust() {
        let trusted = AXIsProcessTrusted()
        if trusted && !wasTrusted { observedPID = 0; watchFrontmost(); scheduleSweep() }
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
        let grew = new.contains { !zones.contains($0) }
        zones = new
        if grew { scheduleSweep() }
    }

    // MARK: Watching the frontmost app

    private func watchFrontmost() { watch(NSWorkspace.shared.frontmostApplication) }

    private func watch(_ app: NSRunningApplication?) {
        guard let app, AXIsProcessTrusted() else { return }
        let pid = app.processIdentifier
        guard pid != observedPID, pid != getpid() else { return }
        if let old = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old), .commonModes)
            observer = nil
        }
        observedPID = pid
        var obs: AXObserver?
        guard AXObserverCreate(pid, clearanceCallback, &obs) == .success, let obs else { return }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowCreatedNotification,
                  kAXFocusedWindowChangedNotification, kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(obs, element, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        observer = obs
    }

    fileprivate func enqueue(_ element: AXUIElement) {
        guard !zones.isEmpty else { return }
        if !pending.contains(where: { CFEqual($0, element) }) { pending.append(element) }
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
        if NSEvent.pressedMouseButtons != 0 { scheduleFlush(after: 0.2); return }
        let list = pending
        pending.removeAll()
        for element in list {
            // Some apps report their application element instead of the window: check its focused window.
            if attr(element, kAXRoleAttribute) as? String == kAXWindowRole {
                check(element)
            } else if let w = attr(element, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
                check(w as! AXUIElement)
            }
        }
    }

    private func setSize(_ win: AXUIElement, _ s: CGSize) {
        var v = s
        if let value = AXValueCreate(.cgSize, &v) { AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, value) }
    }

    private func setPosition(_ win: AXUIElement, _ p: CGPoint) {
        var v = p
        if let value = AXValueCreate(.cgPoint, &v) { AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, value) }
    }

    // MARK: Checking windows

    private func scheduleSweep() {
        sweepItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.sweep() }
        sweepItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    /// Every visible app's windows: after a dock appears, grows or moves to another edge.
    private func sweep() {
        clearanceLog.info("sweep zones=\(self.zones.count, privacy: .public) trusted=\(AXIsProcessTrusted(), privacy: .public)")
        guard !zones.isEmpty, AXIsProcessTrusted() else { return }
        let me = getpid()
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && !app.isHidden && app.processIdentifier != me {
            checkWindows(of: app.processIdentifier)
        }
    }

    private func checkWindows(of pid: pid_t) {
        guard !zones.isEmpty, pid != getpid(), AXIsProcessTrusted() else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        for w in (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { check(w) }
    }

    private func check(_ win: AXUIElement) {
        guard !zones.isEmpty, AXIsProcessTrusted() else { return }
        AXUIElementSetMessagingTimeout(win, 0.3)
        var pid: pid_t = 0
        guard AXUIElementGetPid(win, &pid) == .success, pid != getpid(),
              attr(win, kAXRoleAttribute) as? String == kAXWindowRole,
              attr(win, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              (attr(win, "AXFullScreen") as? Bool) != true,
              (attr(win, kAXMinimizedAttribute) as? Bool) != true,
              let pos = point(win), let size = size(win) else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = WindowClearanceMath.appKitFrame(axPosition: pos, size: size, primaryTop: top)
        // Not on a display that shows a full-screen app: the docks there have stepped aside.
        let live = zones.filter { z in !FullScreenWatch.shared.covers(NSScreen.screens.first { $0.frame == z.screen }) }
        guard let target = WindowClearanceMath.adjusted(frame, zones: live) else { return }
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &settable) == .success,
              settable.boolValue, allowAttempt(win) else { return }
        // Shrink first, then move: the window never grows past the screen on the way.
        setSize(win, target.size)
        let newPos = WindowClearanceMath.axPosition(of: target, primaryTop: top)
        if abs(newPos.x - pos.x) > 0.5 || abs(newPos.y - pos.y) > 0.5 { setPosition(win, newPos) }
        clearanceLog.info("trim \(NSStringFromRect(frame), privacy: .public) -> \(NSStringFromRect(target), privacy: .public)")
    }

    /// At most two adjustments of one window within three seconds.
    private func allowAttempt(_ win: AXUIElement) -> Bool {
        let now = Date()
        recent.removeAll { now.timeIntervalSince($0.at) > 3 }
        if let i = recent.firstIndex(where: { CFEqual($0.window, win) }) {
            guard recent[i].count < 2 else { return false }
            recent[i].count += 1
            return true
        }
        recent.append((win, now, 1))
        return true
    }

    // MARK: AX helpers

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

private let clearanceCallback: AXObserverCallback = { _, element, _, refcon in
    guard let refcon else { return }
    Unmanaged<WindowClearance>.fromOpaque(refcon).takeUnretainedValue().enqueue(element)
}

