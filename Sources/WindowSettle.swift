import CoreGraphics
import Foundation

// MARK: - Waiting for another app's window move to finish
//
// Window managers (Loop, Rectangle, Magnet, macOS tiling …) set a window's frame through Accessibility, often in
// animated steps (Loop: about 0.3 s, one position and size write per display frame) and some of them check the result
// and write it again. The macOS Dock is not reserved for them (see docs/research/wm-compat.md): they think the whole
// screen is free, so the final frame they ask for reaches under an always-visible DockDock.
//
// Correcting in the middle of such a move is wrong twice: the manager's next step undoes it, and every undo burns one
// of the tug-of-war guard's tries, so the real end frame can be refused. So the service asks this model what to do
// with each look at a window:
//   - while the frame is still changing, wait until it has been still for `quiet` (bounded by `maxWait`);
//   - then correct once, against the frame the manager ended on;
//   - a frame that equals what we wrote last is our own echo: nothing to do;
//   - a frame that differs from what we wrote within `reapplyWindow` means the manager wrote it again; after
//     `maxReapplies` of those we stop for `backoff` seconds (and say so in the log) instead of fighting.
// Pure: times are plain seconds from any monotonic clock, so the tests can play whole sequences.

struct ClearanceSettle {
    /// A frame that hasn't changed for this long is where the move ended.
    static let quiet: TimeInterval = 0.22
    /// Never wait longer than this for a window that keeps changing (an app that animates forever).
    static let maxWait: TimeInterval = 2.0
    /// A change this soon after our own write is a re-application by the other app, not the user.
    static let reapplyWindow: TimeInterval = 1.0
    /// Re-applications answered with another correction; the next one starts the back-off.
    static let maxReapplies = 2
    /// How long a window that keeps being re-applied is left alone.
    static let backoff: TimeInterval = 3.0
    /// Frames closer than this are the same frame (apps round to whole points).
    static let same: CGFloat = 1.0

    /// Test switch: behave like DockDock 3.0, which corrected whatever it saw at once (no waiting, no re-apply model).
    var actAtOnce = false

    private(set) var lastFrame: CGRect?
    private var lastChange: TimeInterval = 0
    private var burstStart: TimeInterval?
    private var ourFrame: CGRect?
    private var ourWrite: TimeInterval = -.infinity
    private var countedBurst = false
    private(set) var reapplies = 0
    private(set) var backoffUntil: TimeInterval?

    enum Verdict: Equatable {
        /// Correct now. The text says why it is time.
        case act(String)
        /// Still moving: look again in this many seconds.
        case wait(TimeInterval)
        /// Nothing to do, with the reason.
        case ignore(String)
        /// The other app keeps re-applying its frame: stop until this time.
        case backOff(until: TimeInterval)
        /// Still in a back-off: look again in this many seconds.
        case backedOff(TimeInterval)
    }

    static func equal(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= same && abs(a.minY - b.minY) <= same
            && abs(a.width - b.width) <= same && abs(a.height - b.height) <= same
    }

    /// One look at the window's frame. `motion` is true when something says the window may be in the middle of a
    /// move (a window event, a mouse button coming up, our own verification); false for sweeps and rechecks that
    /// run on a timer, where a frame that exists is taken as final.
    mutating func observe(frame: CGRect, now: TimeInterval, motion: Bool) -> Verdict {
        if actAtOnce { return .act("acting at once") }
        if let until = backoffUntil {
            if now < until { return .backedOff(until - now) }
            // The back-off is over: start fresh, the next look corrects the frame the other app left.
            backoffUntil = nil
            reapplies = 0
            lastFrame = nil
            ourFrame = nil
        }
        let changed = lastFrame.map { !Self.equal($0, frame) } ?? true
        if changed {
            lastFrame = frame
            lastChange = now
            if burstStart == nil { burstStart = now }
        }
        if let ours = ourFrame, Self.equal(ours, frame) {
            burstStart = nil
            countedBurst = false
            return .ignore("this is the frame we set")
        }
        if changed, let _ = ourFrame, now - ourWrite <= Self.reapplyWindow, !countedBurst {
            countedBurst = true
            reapplies += 1
            if reapplies > Self.maxReapplies {
                let until = now + Self.backoff
                backoffUntil = until
                burstStart = nil
                countedBurst = false
                return .backOff(until: until)
            }
        }
        guard motion else {
            burstStart = nil
            countedBurst = false
            return .act("no move in progress")
        }
        let still = now - lastChange
        if still >= Self.quiet {
            burstStart = nil
            countedBurst = false
            return .act("still for \(Int(still * 1000)) ms")
        }
        if let start = burstStart, now - start >= Self.maxWait {
            burstStart = nil
            countedBurst = false
            return .act("still moving after \(Int(Self.maxWait)) s, correcting anyway")
        }
        return .wait(Self.quiet - still + 0.02)
    }

    /// We wrote `target`; the app now reports `actual` (nil when it couldn't be read back).
    mutating func didWrite(target: CGRect, actual: CGRect?, now: TimeInterval) {
        ourFrame = target
        ourWrite = now
        lastFrame = actual ?? target
        lastChange = now
        burstStart = nil
        countedBurst = false
    }
}

// MARK: - One window's whole decision, without Accessibility

/// Everything the service decides about one window between "I looked at its frame" and "set this frame": waiting for
/// a move to finish, the rect rule, the tug-of-war guard and the no-resize memory. The service only reads the frame
/// and writes what this says, so the same code runs in the self-test against simulated window managers.
struct ClearancePlan {
    /// At most this many writes to one window within `attemptWindow` seconds: an app that resizes its window back
    /// itself can't start a tug of war.
    static let maxAttempts = 4
    static let attemptWindow: TimeInterval = 8

    var settle = ClearanceSettle()
    private var attemptsSince: TimeInterval = -.infinity
    private var attemptCount = 0
    /// The app handed back a bigger size than asked for (minimum size, grid steps): only move it from now on.
    private(set) var noResize = false

    enum Step: Equatable {
        /// Another app is still moving the window: look again in this many seconds.
        case wait(TimeInterval, String)
        /// Set the window to this frame.
        case write(CGRect, String)
        /// Nothing to do, with the reason ("clear of the dock" included).
        case leave(String)
        /// A correction was due but the guard refused it.
        case refused(String)
        /// The other app keeps putting the window back: stop until this time.
        case backOff(until: TimeInterval)
        /// Still backing off: look again in this many seconds.
        case backedOff(TimeInterval)
    }

    /// `canSize` is whether the window is ordinary and its size is settable. `hasButtons` is asked only when the window
    /// covers a whole display (it has a title bar's buttons: a manager maximised it with the menu bar hidden).
    mutating func look(frame: CGRect, now: TimeInterval, motion: Bool, external: Bool, zones: [ClearanceZone],
                       canSize: Bool, kind: WindowClearanceMath.Kind = .standard, hasButtons: () -> Bool) -> Step {
        var settled = "no move in progress"
        switch settle.observe(frame: frame, now: now, motion: motion) {
        case .ignore(let r): return .leave(r)
        case .wait(let d): return .wait(d, "still moving")
        case .backedOff(let d): return .backedOff(d)
        case .backOff(let until): return .backOff(until: until)
        case .act(let r): settled = r
        }
        let covers = zones.contains { WindowClearanceMath.coversDisplay(frame, $0.screen) }
        let chrome = covers ? hasButtons() : false
        let decision = WindowClearanceMath.decide(frame, zones: zones, canResize: canSize && !noResize, external: external,
                                                  coverIsFullScreen: !chrome, kind: kind)
        guard let target = decision.frame else { return .leave(decision.action) }
        guard allowAttempt(now) else {
            return .refused("\(Self.maxAttempts) changes in \(Int(Self.attemptWindow)) s and the window keeps coming back")
        }
        let how = decision.action + (chrome ? ", the window has title bar buttons so it is not full screen" : "")
            + (external ? ", placed by another app" : "") + "; \(settled)"
        return .write(target, how)
    }

    /// Records a write and what the app reports now. Returns how it went, for the log.
    mutating func wrote(target: CGRect, from old: CGRect, actual: CGRect?, now: TimeInterval) -> String {
        settle.didWrite(target: target, actual: actual, now: now)
        guard let got = actual else { return "frame not read back" }
        let sizeAsked = abs(target.width - old.width) > 0.5 || abs(target.height - old.height) > 0.5
        if sizeAsked, got.width > target.width + 1.5 || got.height > target.height + 1.5 {
            noResize = true
            return "app kept a bigger size, now \(Self.text(got)); will only move it"
        }
        if abs(got.minX - target.minX) > 1.5 || abs(got.minY - target.minY) > 1.5
            || abs(got.width - target.width) > 1.5 || abs(got.height - target.height) > 1.5 {
            return "app ended at \(Self.text(got))"
        }
        return "ok"
    }

    private mutating func allowAttempt(_ now: TimeInterval) -> Bool {
        if now - attemptsSince > Self.attemptWindow { attemptsSince = now; attemptCount = 0 }
        guard attemptCount < Self.maxAttempts else { return false }
        attemptCount += 1
        return true
    }

    static func text(_ r: CGRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))" }
}

// MARK: - Safety net for apps that never announce a move

/// Apps are supposed to post an Accessibility event when their window moves or resizes, but not every one does, and
/// some only after Accessibility has been switched on inside them (Electron and WebView apps such as Teams are the usual
/// suspects). A keyboard-driven manager like Loop then moves a window with no mouse button and no event, and nothing
/// would ever look at it. The window list (no permission needed, and already read once a second by FullScreenWatch) shows
/// every window's bounds, so this model picks out the windows that reach into a dock strip and have a frame it has not
/// seen yet; the service then asks the app over Accessibility and corrects as usual.
struct WindowListWatch {
    struct Entry: Equatable {
        var number: Int
        var pid: pid_t
        /// AppKit screen coordinates.
        var frame: CGRect
        /// The window-list level: 0 for ordinary windows, above 0 for floating panels, modal panels and pop-ups.
        var layer = 0
    }

    private var seen: [Int: CGRect] = [:]

    /// The processes to look at, given every ordinary window now on screen. A window that reaches a strip is reported
    /// once per frame, so one the service decided to leave alone isn't looked at again every second.
    mutating func pidsToCheck(_ entries: [Entry], zones: [ClearanceZone]) -> [pid_t] {
        var now: [Int: CGRect] = [:]
        var pids: [pid_t] = []
        for e in entries {
            // Level 0 may be an ordinary window (whole edge reserved) or a pop-up, which the Accessibility look sorts out. Higher
            // levels are floating panels and pop-ups: only the dock's own rect counts, and they may be small.
            let popup = e.layer > 0
            if popup ? (e.frame.width < WindowClearanceMath.minAuxiliarySide || e.frame.height < WindowClearanceMath.minAuxiliarySide)
                     : (e.frame.width < 120 || e.frame.height < 80) { continue }
            // Whether a window that covers a display is full screen is the service's call (title bar buttons): list it.
            guard WindowClearanceMath.decide(e.frame, zones: zones, canResize: !popup, external: true, coverIsFullScreen: false,
                                             kind: popup ? .auxiliary : .standard).frame != nil else { continue }
            now[e.number] = e.frame
            if let old = seen[e.number], ClearanceSettle.equal(old, e.frame) { continue }
            if !pids.contains(e.pid) { pids.append(e.pid) }
        }
        seen = now
        return pids
    }
}
