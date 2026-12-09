import AppKit
import ApplicationServices
import os

private let fullScreenLog = Logger(subsystem: "app.dockdock.mac", category: "fullscreen")

/// Notices which displays show a full-screen app, so the docks there can step aside the way the macOS Dock does.
///
/// Two kinds of full screen are caught:
/// - a window that covers the whole display, menu bar area included: borderless full screen in games and video
///   players, and native full screen when the menu bar hides in full screen;
/// - native full screen with the window just below the top of the display: below the notch, or below the menu bar
///   when it's set to stay visible in full screen. A maximized window sits in exactly the same place, so something
///   else has to tell them apart:
///   - the "Fullscreen Backdrop" window that macOS puts behind a full-screen Space;
///   - Finder's desktop layer, which is on screen on every ordinary Space and missing on a full-screen Space.
///     It's only trusted on displays where the desktop has been seen since launch, so turning the Finder desktop
///     off can't make every big window count as full screen;
///   - otherwise the app is asked over Accessibility whether its window is in full screen.
///   The first two need no permission: owner names and layers are in the window list without Screen Recording.
///
/// The window list is read off the main thread (Accessibility calls can stall on a busy app), once a second and
/// right after a Space or app switch.
final class FullScreenWatch {
    static let shared = FullScreenWatch()
    /// Posted when the set of full-screen displays changes, so docks asleep between pointer events look again.
    static let didChange = Notification.Name("DockDock.fullScreenDidChange")

    /// Displays that show a full-screen window right now.
    private(set) var displays: Set<CGDirectDisplayID> = []

    private let queue = DispatchQueue(label: "DockDock.FullScreenWatch", qos: .utility)
    private var timer: Timer?
    private var started = false
    /// Displays where Finder's desktop has been on screen since launch. Only touched on `queue`.
    private var desktopSeen = Set<CGDirectDisplayID>()

    /// Whether `screen` shows a full-screen app. Cheap: reads the last scan. Never true in tool runs (self-test,
    /// snapshots), so a full-screen app on the Mac can't change their results.
    func covers(_ screen: NSScreen?) -> Bool {
        guard let screen, !AppDelegate.isToolRun else { return false }
        if !started { start() }
        return displays.contains(Displays.displayID(screen))
    }

    private func start() {
        started = true
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.scan() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // Again once the full-screen animation has settled.
                self?.scan()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.scan() }
            }
        }
        scan()
    }

    private func scan() {
        let screens = NSScreen.screens.map {
            // The notch, or the menu bar where it stays visible (then a full-screen window starts below it).
            Self.Screen(id: Displays.displayID($0), bounds: CGDisplayBounds(Displays.displayID($0)),
                        top: max($0.safeAreaInsets.top, $0.frame.maxY - $0.visibleFrame.maxY))
        }
        queue.async { [weak self] in
            guard let self else { return }
            let found = Self.fullScreenDisplays(screens, desktopSeen: &self.desktopSeen)
            DispatchQueue.main.async {
                if found != self.displays {
                    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
                    fullScreenLog.notice("full screen on displays \(found.sorted(), privacy: .public) (front: \(front, privacy: .public))")
                }
                let changed = found != self.displays
                self.displays = found
                if changed { NotificationCenter.default.post(name: Self.didChange, object: nil) }
            }
        }
    }

    struct Screen {
        let id: CGDirectDisplayID
        /// In global display coordinates (top-left origin, like the window list).
        let bounds: CGRect
        /// How far below the display's top a full-screen window starts: the notch, or a menu bar that stays
        /// visible; 0 when full screen reaches the top.
        let top: CGFloat
    }

    /// An on-screen window as the window list reports it.
    struct Window {
        let pid: pid_t
        let owner: String
        let layer: Int
        let frame: CGRect
    }

    static let desktopIconLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
    /// WindowManager's "Fullscreen Backdrop" window, just above the wallpaper (seen on macOS 27).
    static let backdropLayer = -2_147_483_622

    static func fullScreenDisplays(_ screens: [Screen], desktopSeen: inout Set<CGDirectDisplayID>) -> Set<CGDirectDisplayID> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = getpid()
        let windows: [Window] = list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bd) else { return nil }
            return Window(pid: pid, owner: (w[kCGWindowOwnerName as String] as? String) ?? "",
                          layer: (w[kCGWindowLayer as String] as? Int) ?? 0, frame: frame)
        }
        var asked: [pid_t: Bool] = [:]
        return decide(windows, screens, desktopSeen: &desktopSeen) { pid in
            if asked[pid] == nil { asked[pid] = appIsFullScreen(pid) }
            return asked[pid]!
        }
    }

    /// The decision, apart from the window list and Accessibility so the self-test can feed it made-up windows.
    static func decide(_ windows: [Window], _ screens: [Screen], desktopSeen: inout Set<CGDirectDisplayID>,
                       askApp: (pid_t) -> Bool) -> Set<CGDirectDisplayID> {
        func display(of w: Window) -> CGDirectDisplayID? {
            let mid = CGPoint(x: w.frame.midX, y: w.frame.midY)
            return screens.first { $0.bounds.contains(mid) }?.id
        }
        // Displays that show Finder's desktop layer, and a full-screen backdrop, right now.
        let desktopNow = Set(windows.filter { $0.layer == desktopIconLayer }.compactMap(display(of:)))
        let backdrop = Set(windows.filter { $0.layer == backdropLayer && $0.owner == "WindowManager" }.compactMap(display(of:)))
        desktopSeen.formUnion(desktopNow)

        var found = Set<CGDirectDisplayID>()
        for w in windows where w.layer == 0 {
            for s in screens where !found.contains(s.id) {
                switch match(w.frame, s) {
                case .covers:
                    found.insert(s.id)
                case .belowTop:
                    let desktopGone = desktopSeen.contains(s.id) && !desktopNow.contains(s.id)
                    if backdrop.contains(s.id) || desktopGone || askApp(w.pid) { found.insert(s.id) }
                case .none:
                    break
                }
            }
        }
        return found
    }

    enum Match { case covers, belowTop, none }

    /// How a window's frame relates to a display, with a point of slack for rounding.
    static func match(_ w: CGRect, _ s: Screen) -> Match {
        let b = s.bounds, e: CGFloat = 1.5
        guard w.minX <= b.minX + e, w.maxX >= b.maxX - e, w.maxY >= b.maxY - e else { return .none }
        if w.minY <= b.minY + e { return .covers }
        if s.top > 0, abs(w.minY - (b.minY + s.top)) <= 2 { return .belowTop }
        return .none
    }

    /// Whether one of the app's windows is in native full screen. Needs Accessibility; false without it.
    private static func appIsFullScreen(_ pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        return windows.contains { win in
            AXUIElementSetMessagingTimeout(win, 0.3)
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(win, "AXFullScreen" as CFString, &v) == .success && (v as? Bool) == true
        }
    }
}
