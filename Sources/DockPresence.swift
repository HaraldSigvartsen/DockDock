import SwiftUI

/// Idle stays idle: which docks are on screen right now, so that widgets and models that only feed a display stop
/// polling and animating while every dock is hidden (auto-hide, hotkey, or a dock whose display is gone).
/// Models that must keep collecting while hidden (clipboard history, badges, the timer and Pomodoro) don't use it.
enum DockPresence {
    /// Posted when the first dock appears or the last one hides.
    static let didChange = Notification.Name("DockDock.dockPresenceDidChange")
    private static var shown = Set<UUID>()

    static var anyVisible: Bool { !shown.isEmpty }

    /// Called by each dock controller whenever its dock shows or hides.
    static func set(_ dock: UUID, visible: Bool) {
        let before = anyVisible
        if visible { shown.insert(dock) } else { shown.remove(dock) }
        if before != anyVisible { NotificationCenter.default.post(name: didChange, object: nil) }
    }
}

/// A repeating timer that only runs while some dock is on screen. It fires once as soon as a dock comes back, so what
/// the widget shows is fresh by the time it slides in. (Created idle-safe: it doesn't fire at creation.)
final class PresenceTimer {
    private let interval: TimeInterval, tolerance: TimeInterval
    private let action: () -> Void
    private var timer: Timer?
    private var token: NSObjectProtocol?
    private var policyToken: NSObjectProtocol?

    init(interval: TimeInterval, tolerance: TimeInterval = 0, action: @escaping () -> Void) {
        self.interval = interval
        self.tolerance = tolerance
        self.action = action
        IdlePolicy.shared.start()
        token = NotificationCenter.default.addObserver(forName: DockPresence.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.sync(fire: true)
        }
        // A lock or sleep stops it, and the unlock fires it once (like a dock coming back); Low Power Mode changes its speed.
        policyToken = NotificationCenter.default.addObserver(forName: IdlePolicy.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.timer?.invalidate()
            self?.timer = nil
            self?.sync(fire: true)
        }
        sync(fire: false)
    }

    deinit { stop() }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let t = token { NotificationCenter.default.removeObserver(t) }
        if let t = policyToken { NotificationCenter.default.removeObserver(t) }
        token = nil
        policyToken = nil
    }

    private func sync(fire: Bool) {
        if DockPresence.anyVisible, !IdlePolicy.suspended {
            guard timer == nil, token != nil else { return }
            if fire { action() }
            let t = Timer(timeInterval: interval * (IdlePolicy.lowPower ? 2 : 1), repeats: true) { [weak self] _ in
                IdleStats.hit("PresenceTimer \(self?.interval ?? 0) s")
                self?.action()
            }
            t.tolerance = tolerance
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate()
            timer = nil
        }
    }
}

// MARK: Hidden docks don't tick

private struct DockVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Whether the dock this view lives in is showing. True everywhere else (popovers, Settings previews).
    var dockVisible: Bool {
        get { self[DockVisibleKey.self] }
        set { self[DockVisibleKey.self] = newValue }
    }
}

/// What a `VisibleTimeline`'s content gets: the date to draw.
struct TimelineTick { let date: Date }

/// `TimelineView` that only ticks while its dock is showing. A hidden dock draws it once with the current time and
/// ticks again from the moment it shows, so clocks and countdowns cost nothing while auto-hidden.
struct VisibleTimeline<Schedule: TimelineSchedule, Content: View>: View {
    @Environment(\.dockVisible) private var visible
    /// Restarts the schedule after sleep, a clock or time-zone change and midnight (see `ClockEvents`).
    @ObservedObject private var clock = ClockEvents.shared
    /// A locked screen or sleeping display stops the ticking too (the clock is drawn once, and ticks again after unlock).
    @ObservedObject private var policy = IdlePolicy.shared
    let schedule: Schedule
    let content: (TimelineTick) -> Content

    init(_ schedule: Schedule, @ViewBuilder content: @escaping (TimelineTick) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    var body: some View {
        if visible && !policy.suspended {
            TimelineView(schedule) { ctx in content(TimelineTick(date: ctx.date)) }.id(clock.epoch)
        } else {
            content(TimelineTick(date: Date()))
        }
    }
}
