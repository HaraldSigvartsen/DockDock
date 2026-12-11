import AppKit
import ApplicationServices
import os

private let fullScreenLog = Logger(subsystem: "app.dockdock.mac", category: "fullscreen")

/// Notices which displays show a full-screen app, so the docks there can get out of the way the way the macOS Dock
/// does. Several signals are layered, because no single one covers every kind of full screen (measured on macOS 27 with
/// throwaway native and borderless full-screen windows):
///
/// 1. **The Space itself.** The private Spaces API (`SLSCopyManagedDisplaySpaces`, loaded by name at run time, see
///    `SpaceProbe`) says which Space each display shows and its type; type 4 is a full-screen Space, which covers
///    native full screen and Split View, with or without a notch or a visible menu bar, and needs no permission.
///    It says nothing about borderless windows that only look like full screen.
/// 2. **Windows that cover the display** (window list, no permission needed):
///    - a layer-0 window over the whole display, menu bar included;
///    - a window over the whole display at a higher level (VLC, SDL and Java games, presentation modes: they stay in
///      an ordinary Space, so signal 1 never sees them). Only trusted when it belongs to the frontmost regular app,
///      because overlays from background tools sit at the same levels;
///    - native full screen with the window just below the notch or a visible menu bar. A maximized window sits in
///      exactly the same place, so it needs the "Fullscreen Backdrop" window macOS puts behind a full-screen Space, or
///      Finder's desktop layer being gone, or the app saying over Accessibility that its window is in full screen.
/// 3. **The frontmost app asking for the Dock to be hidden** (`NSApp.currentSystemPresentationOptions` has
///    `.hideDock`): a kiosk-style app, its window needn't match the display exactly.
///
/// The window list is read off the main thread (Accessibility calls can stall on a busy app), once a second and in a
/// quick series right after a Space or app switch, display change or wake. Every change is logged with the signal that
/// decided it (category `fullscreen`), and `report()` gives the same facts as text.
final class FullScreenWatch {
    static let shared = FullScreenWatch()
    /// Posted when the set of full-screen displays changes, so docks asleep between pointer events look again.
    static let didChange = Notification.Name("DockDock.fullScreenDidChange")

    /// Displays that show a full-screen window right now.
    private(set) var displays: Set<CGDirectDisplayID> = []
    /// Why each of those displays counts (the first signal that said yes), for the log and the report.
    private(set) var reasons: [CGDirectDisplayID: String] = [:]
    /// The latest scan's view of every display, whatever the answer: shown in the report.
    private(set) var lastSignals: [String] = []
    /// Recent changes, newest last, for the report.
    private(set) var history: [String] = []

    private let queue = DispatchQueue(label: "DockDock.FullScreenWatch", qos: .utility)
    private var timer: AdaptiveTimer?   // 1 s; 5 s while the user is away; not at all while the screen is locked or asleep
    private var started = false
    /// Displays where Finder's desktop has been on screen since launch. Only touched on `queue`.
    private var desktopSeen = Set<CGDirectDisplayID>()

    /// Whether `screen` shows a full-screen app. Cheap: reads the last scan. Never true in tool runs (self-test,
    /// snapshots), so a full-screen app on the Mac can't change their results.
    func covers(_ screen: NSScreen?) -> Bool {
        guard let screen, !AppDelegate.isToolRun || IdleReport.isRequested else { return false }
        if !started { start() }
        return displays.contains(Displays.displayID(screen))
    }

    /// Whether any display shows a full-screen app.
    var anyFullScreen: Bool {
        guard !AppDelegate.isToolRun || IdleReport.isRequested else { return false }
        if !started { start() }
        return !displays.isEmpty
    }

    private func start() {
        started = true
        timer = AdaptiveTimer("FullScreenWatch", every: 1, idleFactor: 5) { [weak self] in self?.scan() }
        // The Space notification fires when the switch has finished, but the window list needs a moment more to
        // settle, so look again a few times.
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.scanSoon() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.scanSoon() }
        scan()
    }

    private func scanSoon() {
        scan()
        for delay in [0.25, 0.6, 1.2, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.scan() }
        }
    }

    private func scan() {
        let inputs = Self.mainThreadInputs()
        queue.async { [weak self] in
            guard let self else { return }
            let result = Self.evaluate(inputs, desktopSeen: &self.desktopSeen)
            DispatchQueue.main.async { self.apply(result) }
        }
    }

    private func apply(_ r: Evaluation) {
        lastSignals = r.signals
        let changed = r.verdict.displays != displays
        if changed || r.verdict.reasons != reasons {
            let line = "full screen on displays \(r.verdict.displays.sorted()): " + r.signals.joined(separator: "; ")
            let logLine = "full screen on displays \(r.verdict.displays.sorted()): " + r.logSignals.joined(separator: "; ")
            fullScreenLog.notice("\(logLine, privacy: .public)")   // no app names in the system log (Copy Diagnostics)
            history.append("\(Self.stamp()) \(line)")
            if history.count > 60 { history.removeFirst(history.count - 60) }
        }
        displays = r.verdict.displays
        reasons = r.verdict.reasons
        WindowClearance.shared.windowListSeen(r.windows)
        if changed { NotificationCenter.default.post(name: Self.didChange, object: nil) }
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }

    // MARK: Types

    struct Screen {
        let id: CGDirectDisplayID
        /// In global display coordinates (top-left origin, like the window list).
        let bounds: CGRect
        /// How far below the display's top a full-screen window starts: the notch, or a menu bar that stays
        /// visible; 0 when full screen reaches the top.
        let top: CGFloat
        /// The display's UUID string, to find its entry in the Spaces list.
        var uuid: String? = nil
    }

    /// An on-screen window as the window list reports it.
    struct Window {
        let pid: pid_t
        let owner: String
        let layer: Int
        let frame: CGRect
        /// The window server's number for it (0 when unknown, as in the self-test's made-up windows).
        var number: Int = 0
    }

    /// What the decision knows besides windows and displays.
    struct Context {
        /// Space type of what each display shows now, keyed by upper-case display UUID (or "MAIN" when displays share
        /// Spaces); nil when the private API isn't there or gave nothing readable.
        var spaceTypes: [String: Int]? = nil
        /// The frontmost app asks for the Dock to be hidden (`NSApplicationPresentationOptions.hideDock`).
        var kioskHint = false
        var frontmostPID: pid_t? = nil
        /// The frontmost app is an ordinary Dock-icon app (not a menu bar tool or background agent).
        var frontmostIsRegular = false
    }

    struct Verdict: Equatable {
        var displays: Set<CGDirectDisplayID> = []
        /// First signal that said yes, per full-screen display.
        var reasons: [CGDirectDisplayID: String] = [:]
        /// What was known about every display, for the log.
        var notes: [CGDirectDisplayID: String] = [:]
    }

    /// Everything a scan reads on the main thread.
    struct MainInputs {
        var screens: [Screen]
        var context: Context
        var accessibility: Bool
    }

    struct Evaluation {
        var verdict: Verdict
        var signals: [String]
        /// `signals` with the frontmost app's name replaced by pid + hash, for the system log.
        var logSignals: [String] = []
        var spaceDetails: [String]
        /// The window list this evaluation read, handed on to WindowClearance's safety net.
        var windows: [Window] = []
    }

    static let desktopIconLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
    /// WindowManager's "Fullscreen Backdrop" window, just above the wallpaper (seen on macOS 27).
    static let backdropLayer = -2_147_483_622
    /// `CGSSpaceType` of a full-screen Space (native full screen and Split View).
    static let fullScreenSpaceType = 4
    /// Owners whose big windows are the system's own, never an app in full screen.
    static let systemOwners: Set<String> = ["Dock", "Window Server", "WindowManager", "Finder", "SystemUIServer",
                                            "Control Center", "Notification Center", "loginwindow", "Spotlight"]

    // MARK: Reading the system

    static func mainThreadInputs() -> MainInputs {
        let screens = NSScreen.screens.map { s -> Screen in
            let id = Displays.displayID(s)
            // The notch, or the menu bar where it stays visible (then a full-screen window starts below it).
            return Screen(id: id, bounds: CGDisplayBounds(id),
                          top: max(s.safeAreaInsets.top, s.frame.maxY - s.visibleFrame.maxY), uuid: Displays.uuid(s))
        }
        var ctx = Context()
        let front = NSWorkspace.shared.frontmostApplication
        ctx.frontmostPID = front?.processIdentifier
        ctx.frontmostIsRegular = front?.activationPolicy == .regular
        ctx.kioskHint = NSApp.currentSystemPresentationOptions.contains(.hideDock)
        return MainInputs(screens: screens, context: ctx, accessibility: AXIsProcessTrusted())
    }

    /// The window list, front to back, without our own windows and invisible ones.
    static func windowList() -> [Window] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = getpid()
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bd) else { return nil }
            return Window(pid: pid, owner: (w[kCGWindowOwnerName as String] as? String) ?? "",
                          layer: (w[kCGWindowLayer as String] as? Int) ?? 0, frame: frame,
                          number: (w[kCGWindowNumber as String] as? Int) ?? 0)
        }
    }

    /// One full look: Spaces, window list, then the decision. Safe on any thread.
    static func evaluate(_ inputs: MainInputs, desktopSeen: inout Set<CGDirectDisplayID>) -> Evaluation {
        let spaces = SpaceProbe.read()
        var ctx = inputs.context
        ctx.spaceTypes = spaces?.types
        let windows = windowList()
        var asked: [pid_t: Bool] = [:]
        let v = verdict(windows, inputs.screens, ctx, desktopSeen: &desktopSeen) { pid in
            if asked[pid] == nil { asked[pid] = inputs.accessibility && appIsFullScreen(pid) }
            return asked[pid]!
        }
        var signals: [String] = []
        for s in inputs.screens {
            let tag = "display \(s.id)" + (s.uuid.map { " (\($0.prefix(8)))" } ?? "")
            if let why = v.reasons[s.id] {
                signals.append("\(tag): FULL SCREEN via \(why)")
            } else {
                signals.append("\(tag): no (\(v.notes[s.id] ?? "no signal"))")
            }
        }
        let front = NSRunningApplication(processIdentifier: ctx.frontmostPID ?? -1)?.localizedName ?? "?"
        let tail = "\(ctx.frontmostIsRegular ? "" : " (not a regular app)")\(ctx.kioskHint ? ", asks to hide the Dock" : "")"
        let pid = ctx.frontmostPID ?? -1
        let logSignals = signals + ["front: \(LogRedaction.token(front, pid: pid))\(tail)"]
        signals.append("front: \(front)\(tail)")
        return Evaluation(verdict: v, signals: signals, logSignals: logSignals, spaceDetails: spaces?.details ?? ["Spaces API not available"],
                          windows: windows)
    }

    // MARK: The decision

    /// Compatibility form: windows and displays only, no Space or presentation signals.
    static func decide(_ windows: [Window], _ screens: [Screen], desktopSeen: inout Set<CGDirectDisplayID>,
                       askApp: (pid_t) -> Bool) -> Set<CGDirectDisplayID> {
        verdict(windows, screens, Context(), desktopSeen: &desktopSeen, askApp: askApp).displays
    }

    /// The decision, apart from the window list, Spaces and Accessibility so the self-test can feed it made-up
    /// situations. `windows` run front to back, in global display coordinates (top-left origin).
    static func verdict(_ windows: [Window], _ screens: [Screen], _ ctx: Context,
                        desktopSeen: inout Set<CGDirectDisplayID>, askApp: (pid_t) -> Bool) -> Verdict {
        func display(of w: Window) -> CGDirectDisplayID? {
            let mid = CGPoint(x: w.frame.midX, y: w.frame.midY)
            return screens.first { $0.bounds.contains(mid) }?.id
        }
        // Displays that show Finder's desktop layer, and a full-screen backdrop, right now. Owner names are empty
        // when the Mac hides them without Screen Recording, so the layer decides and the name only has to not
        // contradict it.
        let desktopNow = Set(windows.filter { $0.layer == desktopIconLayer }.compactMap(display(of:)))
        let backdrop = Set(windows.filter { $0.layer == backdropLayer && ($0.owner == "WindowManager" || $0.owner.isEmpty) }
            .compactMap(display(of:)))
        desktopSeen.formUnion(desktopNow)
        let frontIsApp = { (w: Window) in w.pid == ctx.frontmostPID && ctx.frontmostIsRegular && !systemOwners.contains(w.owner) }

        var out = Verdict()
        for s in screens {
            let spaceType = Self.spaceType(of: s, in: ctx.spaceTypes)
            var why: String?
            if spaceType == fullScreenSpaceType {
                why = "space type 4 (full-screen Space)"
            } else {
                for w in windows where w.layer >= 0 {
                    switch match(w.frame, s) {
                    case .covers:
                        if w.layer == 0 {
                            why = "window covers the display (\(w.owner.isEmpty ? "pid \(w.pid)" : w.owner))"
                        } else if frontIsApp(w) {
                            why = "frontmost app's window covers the display at layer \(w.layer) (\(w.owner.isEmpty ? "pid \(w.pid)" : w.owner))"
                        }
                    case .belowTop:
                        guard w.layer == 0 else { break }
                        // A gone desktop is also what Stage Manager (or hidden desktop items) looks like with an
                        // ordinary maximized window, so once the Spaces list says "ordinary Space" it proves nothing.
                        let desktopGone = spaceType == nil && desktopSeen.contains(s.id) && !desktopNow.contains(s.id)
                        if backdrop.contains(s.id) { why = "window below the notch or menu bar + Fullscreen Backdrop" }
                        else if desktopGone { why = "window below the notch or menu bar + Finder desktop gone" }
                        else if askApp(w.pid) { why = "window below the notch or menu bar + AXFullScreen" }
                    case .none:
                        if ctx.kioskHint, frontIsApp(w), overlap(w.frame, s.bounds) >= 0.9 {
                            why = "frontmost app asks to hide the Dock and its window fills the display"
                        }
                    }
                    if why != nil { break }
                }
            }
            if let why { out.displays.insert(s.id); out.reasons[s.id] = why }
            out.notes[s.id] = "space type \(spaceType.map(String.init) ?? "unknown"), \(windows.filter { $0.layer >= 0 && match($0.frame, s) != .none }.count) window(s) fit the display"
                + (backdrop.contains(s.id) ? ", backdrop" : "") + (desktopNow.contains(s.id) ? ", desktop shown" : "")
        }
        return out
    }

    /// The type of the Space `s` shows, if the Spaces list says. With "Displays have separate Spaces" off the list has
    /// one entry, "Main" (stored as "MAIN"), that stands for every display.
    static func spaceType(of s: Screen, in types: [String: Int]?) -> Int? {
        guard let types, !types.isEmpty else { return nil }
        if let u = s.uuid, let t = types[u.uppercased()] { return t }
        return types["MAIN"]
    }

    /// The part of `display` that `frame` covers, 0…1.
    static func overlap(_ frame: CGRect, _ display: CGRect) -> CGFloat {
        let i = frame.intersection(display)
        guard !i.isNull, display.width > 0, display.height > 0 else { return 0 }
        return (i.width * i.height) / (display.width * display.height)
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
    static func appIsFullScreen(_ pid: pid_t) -> Bool {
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

// MARK: - Spaces (private API)

/// Which Space each display shows, from the private SkyLight/CoreGraphics Spaces API that yabai, Ice and Hammerspoon
/// use. The functions are looked up by name when first needed, so a macOS that drops them only costs this signal:
/// nothing links against them and `read()` returns nil. Both the `SLS` and the older `CGS` names are tried. Everything
/// that comes back is read defensively (wrong types are skipped), and the calls only read.
enum SpaceProbe {
    struct Snapshot {
        /// Type of each display's current Space, keyed by display UUID or "MAIN", upper case.
        var types: [String: Int]
        /// One line per display for the report.
        var details: [String]
    }

    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias CopySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let handle = dlopen(nil, RTLD_NOW)
    private static func load<T>(_ names: [String], as type: T.Type) -> T? {
        for n in names {
            if let p = dlsym(handle, n) { return unsafeBitCast(p, to: type) }
        }
        return nil
    }
    private static let connection = load(["SLSMainConnectionID", "CGSMainConnectionID"], as: ConnectionFn.self)
    private static let copySpaces = load(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], as: CopySpacesFn.self)

    static var isAvailable: Bool { connection != nil && copySpaces != nil }

    static func read() -> Snapshot? {
        guard let connection, let copySpaces,
              let raw = copySpaces(connection())?.takeRetainedValue() as? [[String: Any]], !raw.isEmpty else { return nil }
        return parse(raw)
    }

    /// Reads the answer's shape: one dictionary per display (or "Main") with "Current Space" and "Spaces".
    static func parse(_ raw: [[String: Any]]) -> Snapshot? {
        var types: [String: Int] = [:]
        var details: [String] = []
        for d in raw {
            guard let ident = d["Display Identifier"] as? String,
                  let cur = d["Current Space"] as? [String: Any],
                  let type = (cur["type"] as? NSNumber)?.intValue else { continue }
            types[ident.uppercased()] = type
            let id = (cur["id64"] as? NSNumber)?.uint64Value
            var line = "\(ident.prefix(8)): Space \(id.map(String.init) ?? "?") type \(type)"
            if type == FullScreenWatch.fullScreenSpaceType {
                if let pid = (cur["pid"] as? NSNumber)?.intValue { line += ", full-screen app pid \(pid)" }
            }
            line += ", \((d["Spaces"] as? [Any])?.count ?? 0) Space(s)"
            details.append(line)
        }
        return types.isEmpty ? nil : Snapshot(types: types, details: details)
    }
}
