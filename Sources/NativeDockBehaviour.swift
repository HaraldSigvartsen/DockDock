import AppKit
import os

private let nativeLog = Logger(subsystem: "app.dockdock.mac", category: "native")

// MARK: - Modifier clicks on an app icon
//
// The macOS Dock has a few click-with-a-key moves people have in their fingers (Apple lists them in the Dock help and
// the keyboard shortcut pages):
//   ⌘-click      show the app in Finder, without opening it
//   ⌥-click      switch to the app and hide the one you came from
//   ⌘⌥-click     switch to the app and hide every other app
// DockDock does the same, on every dock and from the keyboard (Return on a focused icon). Off: Settings ▸ General.

enum DockClick: Equatable {
    case normal, revealInFinder, hidePrevious, hideOthers

    /// What a click with these keys means. Other keys (⇧, ⌃) change nothing; ⌃-click is the menu.
    static func kind(_ flags: NSEvent.ModifierFlags, enabled: Bool) -> DockClick {
        guard enabled else { return .normal }
        let f = flags.intersection([.command, .option, .control, .shift])
        if f == [.command] { return .revealInFinder }
        if f == [.option] { return .hidePrevious }
        if f == [.command, .option] { return .hideOthers }
        return .normal
    }

    /// The app ⌥-click hides: the frontmost one, unless that is the clicked app, DockDock itself or nothing.
    static func previous(frontmost: pid_t?, clicked: pid_t?, me: pid_t) -> pid_t? {
        guard let f = frontmost, f != me, f != clicked else { return nil }
        return f
    }
}

// MARK: - The poof

/// The little cloud macOS shows when an item is dragged out of the Dock and let go (`NSAnimationEffect.poof`).
/// Skipped when the Mac asks for reduced motion.
enum DockPoof {
    static func shouldShow(reduceMotion: Bool, removed: Bool) -> Bool { removed && !reduceMotion }

    static func show(at point: NSPoint) {
        guard shouldShow(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, removed: true) else { return }
        NSAnimationEffect.poof.show(centeredAt: point, size: .zero)
        nativeLog.info("poof at \(NSStringFromPoint(point), privacy: .public)")
    }
}

// MARK: - Hide from screen sharing

/// Keeps DockDock's windows out of screen sharing, recordings and screenshots, which CoolDock sells as a privacy
/// feature: `NSWindow.sharingType = .none`. Off by default.
enum ScreenSharingPrivacy {
    static func type(hidden: Bool) -> NSWindow.SharingType { hidden ? .none : .readOnly }

    static func apply(to window: NSWindow, hidden: Bool) {
        let t = type(hidden: hidden)
        if window.sharingType != t { window.sharingType = t }
    }
}
