import AppKit
import Combine

/// Idle stays idle, part two: what every repeating source consults before it wakes the Mac.
///
///  - `suspended`: the screen is locked, the displays are asleep, the Mac is going to sleep, or this user's session is in
///    the background (fast user switching). Nobody can see the docks, so nothing polls for them.
///  - `userIdle`: no mouse or keyboard input for a minute. Polls that only exist to follow what the user does (badges,
///    clipboard, full-screen apps) back off to a slow beat; any input brings them back to the normal one.
///  - `lowPower`: Low Power Mode is on, so every poll runs at half speed.
///
/// `IdlePolicy.didChange` is posted when any of them flips, so a timer can re-arm at once.
final class IdlePolicy: ObservableObject {
    static let shared: IdlePolicy = { let p = IdlePolicy(); p.start(); return p }()
    /// Suspended or Low Power Mode flipped.
    static let didChange = Notification.Name("DockDock.idlePolicyDidChange")
    /// The user went away or came back.
    static let idleDidChange = Notification.Name("DockDock.idlePolicyIdleDidChange")

    /// How long without input counts as "the user is away".
    static let idleAfter: TimeInterval = 60

    @Published private(set) var suspended = false
    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled { didSet { if lowPower != oldValue { post() } } }
    private var screenLocked = false, displaysAsleep = false, systemAsleep = false, sessionInactive = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var inputMonitor: Any?
    private var idleTimer: Timer?
    private var idle = false { didSet { if idle != oldValue { NotificationCenter.default.post(name: Self.idleDidChange, object: nil) } } }

    static var suspended: Bool { shared.suspended }
    static var lowPower: Bool { shared.lowPower }
    static var userIdle: Bool { shared.idle }

    /// `base` stretched for the current state: doubled in Low Power Mode, multiplied by `idleFactor` while the user is away.
    /// (Nil while suspended: don't run at all.)
    static func interval(_ base: TimeInterval, idleFactor: Double = 1) -> TimeInterval? {
        guard !suspended else { return nil }
        return base * (lowPower ? 2 : 1) * (userIdle ? idleFactor : 1)
    }

    /// Starts watching (idempotent). Cheap: a handful of notification observers, one mouse monitor and a timer that
    /// only runs while the user is active (and then once every 15 s).
    func start() {
        guard observers.isEmpty else { return }
        func add(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (IdlePolicy) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                change(self)
                self.updateSuspended()
            }))
        }
        let ws = NSWorkspace.shared.notificationCenter, dist = DistributedNotificationCenter.default()
        add(ws, NSWorkspace.screensDidSleepNotification) { $0.displaysAsleep = true }
        add(ws, NSWorkspace.screensDidWakeNotification) { $0.displaysAsleep = false }
        add(ws, NSWorkspace.willSleepNotification) { $0.systemAsleep = true }
        add(ws, NSWorkspace.didWakeNotification) { $0.systemAsleep = false }
        add(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        add(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        add(dist, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        add(dist, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false }
        observers.append((.default, NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil,
                                                                           queue: .main) { [weak self] _ in
            self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }))
        // Mouse input from anywhere (no permission needed) ends "away"; the clock below notices when it starts.
        inputMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel,
                                                                     .leftMouseDragged]) { [weak self] _ in self?.userActive() }
        displaysAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        screenLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        updateSuspended()
        armIdleCheck()
    }

    private func updateSuspended() {
        let now = screenLocked || displaysAsleep || systemAsleep || sessionInactive
        guard now != suspended else { return }
        suspended = now
        post()
    }

    /// A slow poll's own look at the clock: back to normal if input (the keyboard too) came since.
    func refresh() {
        guard idle, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < Self.idleAfter else { return }
        userActive()
    }

    /// Input arrived: not idle any more, and look again in a minute.
    private func userActive() {
        let was = idle
        idle = false
        if was || idleTimer == nil { armIdleCheck() }
    }

    /// One timer, every 15 s while the user is active, that reads the time since the last input; it stops itself once
    /// the user is away (the input monitor re-arms it).
    private func armIdleCheck() {
        idleTimer?.invalidate()
        let t = Timer(fire: Date().addingTimeInterval(4), interval: 15, repeats: true) { [weak self] t in
            guard let self else { return }
            let since = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if since >= Self.idleAfter {
                self.idle = true
                t.invalidate()
                self.idleTimer = nil
            }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }

    private func post() { NotificationCenter.default.post(name: Self.didChange, object: nil) }
}

/// A repeating poll that follows `IdlePolicy`: it doesn't run while the screen is locked or the displays sleep, runs at
/// half speed in Low Power Mode and slows by `idleFactor` while the user is away. Fires on the main run loop; `fire()`
/// is the work. (Use `PresenceTimer` for what only matters while a dock shows; this is for sources that must keep
/// watching while docks hide.)
final class AdaptiveTimer {
    private var base: TimeInterval
    private let idleFactor: Double
    private let action: () -> Void
    private var timer: Timer?
    private var token: NSObjectProtocol?
    private var idleToken: NSObjectProtocol?
    private let label: String

    init(_ label: String, every base: TimeInterval, idleFactor: Double = 1, action: @escaping () -> Void) {
        self.label = label
        self.base = base
        self.idleFactor = idleFactor
        self.action = action
        IdlePolicy.shared.start()
        token = NotificationCenter.default.addObserver(forName: IdlePolicy.didChange, object: nil, queue: .main) { [weak self] _ in
            // Back from a lock or sleep: look at once (the world may have moved), then settle.
            guard let self else { return }
            let wasStopped = self.timer == nil
            self.schedule()
            if wasStopped, self.timer != nil { self.fire() }
        }
        idleToken = NotificationCenter.default.addObserver(forName: IdlePolicy.idleDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.schedule()   // the user left or came back: the beat changes
        }
        schedule()
    }

    deinit { stop() }

    /// Changes the base interval (re-arms only when it differs).
    func setBase(_ new: TimeInterval) {
        guard new != base else { return }
        base = new
        schedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let t = token { NotificationCenter.default.removeObserver(t) }
        if let t = idleToken { NotificationCenter.default.removeObserver(t) }
        token = nil
        idleToken = nil
    }

    /// Re-arms with the interval the current state asks for (or not at all while suspended).
    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard token != nil, let interval = IdlePolicy.interval(base, idleFactor: idleFactor) else { return }
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.fire()
            self?.schedule()
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func fire() {
        IdleStats.hit("AdaptiveTimer \(label)")
        IdlePolicy.shared.refresh()
        action()
    }
}
