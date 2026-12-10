import AppKit
import ApplicationServices

/// Actions on running apps used by the dock's right-click menu.
enum AppActions {
    static let finderID = "com.apple.finder"

    /// A click on an app's icon in a dock (shared with keyboard access): hides the app when it's the active one and the
    /// setting says so, otherwise opens or brings it forward, bouncing the icon while it launches.
    static func openFromDock(path: String, app: NSRunningApplication?, state: DockState, settings: DockEnv, hidingFront: Bool = false) {
        if hidingFront {
            // ⌥-click: the app you were in steps aside as the clicked one comes forward.
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != app?.processIdentifier,
               front.processIdentifier != getpid() { front.hide() }
        } else if settings.clickActiveToHide, let app, app.isActive { app.hide(); return }
        if app == nil && settings.dock.bounceOnLaunch {
            state.bounce(path: URL(fileURLWithPath: path).standardizedFileURL.path, times: 2)
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
    }

    /// ⌘⌥-click on an app that isn't running yet: open it, then hide everything else once it has launched.
    static func hideOthersAfterLaunch(path: String) {
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if let started = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL.path == target }) {
                hideOthers(started)
            }
        }
    }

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
        AXUIElementSetMessagingTimeout(ax, 1)   // a hung app must not freeze the dock's menu for the default 6 s
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        for w in windows {
            AXUIElementSetMessagingTimeout(w, 1)
            var btn: CFTypeRef?
            guard AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &btn) == .success,
                  let b = btn, CFGetTypeID(b) == AXUIElementGetTypeID() else { continue }
            AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
        }
        return true
    }
}
