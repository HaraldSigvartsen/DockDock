import AppKit
import ApplicationServices

/// Actions on running apps used by the dock's right-click menu.
enum AppActions {
    static let finderID = "com.apple.finder"

    static func isFinder(_ app: NSRunningApplication) -> Bool { app.bundleIdentifier == finderID }

    /// Finder can't be quit the normal way, so its menu offers "Lukk alle vinduer" instead.
    static func canQuit(_ app: NSRunningApplication) -> Bool { !isFinder(app) }

    /// Hides every other app, like "Hide Others" in an app's own menu.
    static func hideOthers(_ keep: NSRunningApplication) {
        if keep.isHidden { keep.unhide() }
        keep.activate(options: [])
        for a in NSWorkspace.shared.runningApplications
        where a.activationPolicy == .regular && a.processIdentifier != keep.processIdentifier && a.processIdentifier != getpid() {
            a.hide()
        }
    }

    /// Closes every window of an app without quitting it.
    /// Uses Accessibility (already granted for badges) and falls back to AppleScript for Finder.
    static func closeAllWindows(_ app: NSRunningApplication) {
        if AXIsProcessTrusted(), closeViaAccessibility(app) { return }
        if isFinder(app) {
            DispatchQueue.global(qos: .userInitiated).async {
                var err: NSDictionary?
                NSAppleScript(source: "tell application \"Finder\" to close every window")?.executeAndReturnError(&err)
            }
            return
        }
        if !AXIsProcessTrusted() { BadgeMonitor.shared.requestAccess() }
    }

    /// Presses each window's close button. Returns false when the window list couldn't be read.
    private static func closeViaAccessibility(_ app: NSRunningApplication) -> Bool {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        for w in windows {
            var btn: CFTypeRef?
            guard AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &btn) == .success,
                  let b = btn, CFGetTypeID(b) == AXUIElementGetTypeID() else { continue }
            AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
        }
        return true
    }
}
