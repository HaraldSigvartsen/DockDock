import AppKit
import os

// Everything transient that floats above or next to a dock (widget and folder popovers, the folder fan, window
// previews) follows one set of rules, written down here so each surface doesn't grow its own:
//
//   closes on   a click outside it, Esc, a Space change, another app coming to the front, a display change,
//               the screen sleeping or locking, its dock being hidden, edited away or removed
//   stays on    pointer movement (a macOS Dock menu stays until you click too), clicks inside it, clicks on a menu or a
//               popover that belongs to it, anything while a modal panel runs (a save panel opened from a popover)
//
// Why DockDock has to do it itself: the dock's panel never becomes the key window, so the system's "transient"
// handling of an NSPopover (close when the user clicks elsewhere) never runs for clicks on the dock, the desktop or other
// apps. `TransientDismissal` watches for those clicks while a surface is open, and costs nothing while none is.

let transientLog = Logger(subsystem: "app.dockdock.mac", category: "transient")

enum TransientReason: String {
    case click, escape, space, display, appSwitch, sleep
    case dockHidden, dockGone, edited, replaced
}

/// What an event landed in, as far as the rules care.
enum TransientWindow: Equatable {
    case none        // another app, the desktop, the menu bar (global events carry no window)
    case dockPanel   // one of our docks: its icons handle their own click first
    case popover     // a popover of a dock, or one nested inside it (date pickers and the like)
    case owned       // the surface's own panel (the fan, a window preview)
    case menu        // a menu (a Picker or Menu inside a popover)
    case other       // Settings, the gallery, an alert, a popover of another window
}

enum TransientInput: Equatable {
    case click(left: Bool, control: Bool)
    case escape
}

enum TransientVerdict: Equatable {
    case keep
    case close
    /// A plain click on the dock: the icon under it toggles or switches its own popover when the button comes up, so
    /// the decision waits for that. Closing on the press would reopen the same popover on release.
    case closeUnlessHandled
}

enum TransientRules {
    static let dockPanelName = "DockPanel"

    static func isPopoverName(_ n: String) -> Bool { n.contains("Popover") }
    static func isMenuName(_ n: String) -> Bool { n.contains("Menu") }

    /// The class names of `window` and of the windows it hangs from, nearest first. Our dock panel is spelled
    /// `dockPanelName` whatever it is called at run time.
    static func chain(of window: NSWindow) -> [String] {
        var names: [String] = []
        var cur: NSWindow? = window
        while let w = cur, names.count < 8 {
            names.append(w is DockPanel ? dockPanelName : String(describing: type(of: w)))
            cur = w.parent
        }
        return names
    }

    /// Pure: which kind of window a chain of class names is. A popover is a window named like one whose ancestors are
    /// popovers up to a dock panel (or up to nothing: a nested popover whose parent link is missing is still a popover).
    static func classify(chain: [String]) -> TransientWindow {
        guard let first = chain.first else { return .none }
        if first == dockPanelName { return .dockPanel }
        if isPopoverName(first) {
            let ancestors = chain.drop { isPopoverName($0) }
            if ancestors.isEmpty || ancestors.first == dockPanelName { return .popover }
            return .other
        }
        if isMenuName(first) { return .menu }
        return .other
    }

    /// Pure: what to do with an event. `modal` is true while a modal panel runs (a save panel or alert opened from a
    /// popover); that is part of what the surface is doing, not a click outside it.
    static func verdict(_ input: TransientInput, in window: TransientWindow, modal: Bool) -> TransientVerdict {
        if modal { return .keep }
        switch input {
        case .escape:
            return .close
        case .click(let left, let control):
            switch window {
            case .popover, .owned, .menu: return .keep
            case .dockPanel: return left && !control ? .closeUnlessHandled : .close
            case .none, .other: return .close
            }
        }
    }

    /// Pure: whether the popover `id` (`widget-<uuid>`, `folder-<uuid>`) still has a tile among the dock's entries.
    /// Anything else (the old "add" id, a deleted item) has nothing to hang from, and would keep the dock awake for good.
    static func popoverStillValid(_ id: String, entryIDs: [String]) -> Bool {
        for prefix in ["widget-", "folder-"] where id.hasPrefix(prefix) {
            return entryIDs.contains(String(id.dropFirst(prefix.count)))
        }
        return false
    }

    /// Esc.
    static func isEscape(_ keyCode: UInt16) -> Bool { keyCode == 53 }
}

// MARK: - Watching for dismissals

/// Installs the event monitors and system observers that close one transient surface, from `start()` until `stop()`.
/// Every monitor lives exactly that long, so nothing is installed while no surface is open.
final class TransientDismissal {
    enum DockClicks {
        /// A click on a dock closes the surface at once (window previews).
        case immediate
        /// A plain click on a dock waits for the button to come up; the surface closes unless the click changed it
        /// (`changes` counts the changes of whatever the dock's icons toggle).
        case afterClick(changes: () -> Int)
    }

    /// How many are running right now (the self-test checks this returns to zero).
    private(set) static var live = 0

    let label: String
    private let dockClicks: DockClicks
    private let isOwned: (NSWindow) -> Bool
    private let watchSystem: Bool
    private let dismiss: (TransientReason) -> Void
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var pending: Int?
    private(set) var running = false
    private var startedAt = Date.distantPast

    /// `isOwned` says whether a window is part of the surface itself (the fan's panel). `watchSystem` is false for a
    /// surface that already watches Spaces, app switches and displays on its own.
    init(label: String, dockClicks: DockClicks, isOwned: @escaping (NSWindow) -> Bool = { _ in false },
         watchSystem: Bool = true, dismiss: @escaping (TransientReason) -> Void) {
        self.label = label
        self.dockClicks = dockClicks
        self.isOwned = isOwned
        self.watchSystem = watchSystem
        self.dismiss = dismiss
    }

    deinit { stop() }

    func start() {
        guard !running else { return }
        running = true
        Self.live += 1
        pending = nil
        startedAt = Date()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Clicks in other apps and on the desktop (mouse events need no permission).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in self?.outsideClick() }) {
            monitors.append(m)
        }
        // Esc while another app is in front: only with Accessibility (a global key monitor is silent without it, and
        // asking for it just for this would be rude). Without it Esc still works when the popover has the keyboard.
        if AXIsProcessTrusted(),
           let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
               if TransientRules.isEscape(e.keyCode) { self?.fire(.escape) }
           }) {
            monitors.append(m)
        }
        // Everything inside our own windows: clicks, Esc, and the button coming up or a drag starting.
        let local: NSEvent.EventTypeMask = clicks.union([.keyDown, .leftMouseUp, .leftMouseDragged])
        if let m = NSEvent.addLocalMonitorForEvents(matching: local, handler: { [weak self] e in
            self?.handleLocal(e) ?? e
        }) {
            monitors.append(m)
        }
        if watchSystem { observeSystem() }
    }

    func stop() {
        guard running else { return }
        running = false
        Self.live -= 1
        pending = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    private func observeSystem() {
        func add(_ center: NotificationCenter, _ name: Notification.Name, _ reason: TransientReason,
                 when: @escaping (Notification) -> Bool = { _ in true }) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                if when(n) { self?.fire(reason) }
            }))
        }
        let ws = NSWorkspace.shared.notificationCenter
        add(ws, NSWorkspace.activeSpaceDidChangeNotification, .space)
        // Another app coming to the front (⌘Tab, a click elsewhere). DockDock activating itself for a text field is not that.
        // (Activation is announced a moment after the fact: one that was already under way when the surface opened is not a switch away from it.)
        add(ws, NSWorkspace.didActivateApplicationNotification, .appSwitch) { [weak self] n in
            (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid()
                && Date().timeIntervalSince(self?.startedAt ?? .distantFuture) > 0.4
        }
        add(ws, NSWorkspace.screensDidSleepNotification, .sleep)
        add(ws, NSWorkspace.willSleepNotification, .sleep)
        add(ws, NSWorkspace.sessionDidResignActiveNotification, .sleep)
        add(.default, NSApplication.didChangeScreenParametersNotification, .display)
        add(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"), .sleep)
    }

    // MARK: Events

    func classify(_ window: NSWindow?) -> TransientWindow {
        guard let window else { return .none }
        if isOwned(window) { return .owned }
        return TransientRules.classify(chain: TransientRules.chain(of: window))
    }

    /// What a local monitor does with an event (internal so the self-test can feed it made-up events).
    func handleLocal(_ e: NSEvent) -> NSEvent? {
        switch e.type {
        case .keyDown:
            guard TransientRules.isEscape(e.keyCode) else { return e }
            // Esc in Settings or the gallery is theirs.
            let kind = classify(e.window)
            guard kind != .other, kind != .menu else { return e }
            return apply(TransientRules.verdict(.escape, in: kind, modal: NSApp.modalWindow != nil), reason: .escape) ? nil : e
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let input = TransientInput.click(left: e.type == .leftMouseDown, control: e.modifierFlags.contains(.control))
            _ = apply(TransientRules.verdict(input, in: classify(e.window), modal: NSApp.modalWindow != nil), reason: .click)
            return e
        case .leftMouseDragged:
            // Dragging an icon away: it will not toggle anything.
            resolvePending()
            return e
        case .leftMouseUp:
            guard pending != nil else { return e }
            // The icon's tap runs as this same event is dispatched, right after the monitor; look once it has.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.resolvePending() }
            return e
        default:
            return e
        }
    }

    private func outsideClick() {
        guard NSApp.modalWindow == nil else { return }
        fire(.click)
    }

    /// Returns true when the surface was (or will be) closed.
    @discardableResult
    func apply(_ verdict: TransientVerdict, reason: TransientReason) -> Bool {
        switch verdict {
        case .keep:
            return false
        case .close:
            fire(reason)
            return true
        case .closeUnlessHandled:
            switch dockClicks {
            case .immediate: fire(reason)
            case .afterClick(let changes): pending = changes()
            }
            return true
        }
    }

    /// The button came up (or the click turned into a drag) on the dock: close unless the click changed the surface.
    func resolvePending() {
        guard running, let before = pending, case .afterClick(let changes) = dockClicks else { pending = nil; return }
        pending = nil
        if changes() == before { fire(.click) }
    }

    /// Whether a dock click is waiting to be resolved (tests).
    var hasPendingClick: Bool { pending != nil }

    private func fire(_ reason: TransientReason) {
        guard running else { return }
        transientLog.info("\(self.label, privacy: .public): closing on \(reason.rawValue, privacy: .public)")
        dismiss(reason)
    }
}

// MARK: - Giving a popover the keyboard

/// DockDock keeps the user's app in front when a popover opens: the popover panel does not activate the app, and
/// clicks and hover work without it. Only a popover with a text field needs typing, and typing needs the keyboard.
enum PopoverFocus {
    static func wantsKeyboard(_ window: NSWindow) -> Bool {
        if window.firstResponder is NSText { return true }
        guard let root = window.contentView?.superview ?? window.contentView else { return false }
        return hasEditableText(root)
    }

    private static func hasEditableText(_ v: NSView) -> Bool {
        if let t = v as? NSTextView, t.isEditable { return true }
        if let f = v as? NSTextField, f.isEditable { return true }
        return v.subviews.contains(where: hasEditableText)
    }
}
