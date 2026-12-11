import AppKit
import ApplicationServices

/// A plain-text report of everything the full-screen detection looks at, for "the dock still shows over my full-screen
/// app" reports: the menu bar icon's **Copy Full-Screen Diagnostics**, or `DockDock --fullscreen-report` in Terminal.
/// It holds app names and window sizes, no window titles, no file names.
extension FullScreenWatch {
    /// Looks right now (the report doesn't depend on the background scan) and writes everything down.
    @MainActor static func report() -> String {
        var out: [String] = []
        let pv = ProcessInfo.processInfo.operatingSystemVersion
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        out.append("DockDock \(version) full-screen diagnostics, \(ISO8601DateFormatter().string(from: Date()))")
        out.append("This report names apps (the frontmost one, apps with full-screen windows) but no window titles or file names; check it before you share it.")
        out.append("macOS \(pv.majorVersion).\(pv.minorVersion).\(pv.patchVersion) (\(ProcessInfo.processInfo.operatingSystemVersionString)), \(machineModel())")
        out.append("")

        // What the detector sees right now.
        var seen = Set<CGDirectDisplayID>()
        let inputs = mainThreadInputs()
        let e = evaluate(inputs, desktopSeen: &seen)
        out.append("VERDICT NOW (a fresh look): " + (e.verdict.displays.isEmpty ? "no display shows a full-screen app" : "full screen on display(s) \(e.verdict.displays.sorted())"))
        out += e.signals.map { "  " + $0 }
        out.append("Watcher's own answer: \(shared.displays.sorted()) " + (shared.reasons.isEmpty ? "" : "\(shared.reasons)"))
        out.append("")

        out.append("SPACES (private Spaces API \(SpaceProbe.isAvailable ? "present" : "MISSING"))")
        out += e.spaceDetails.map { "  " + $0 }
        out.append("  Displays have separate Spaces: \(spansDisplays())")
        out.append("")

        out.append("DISPLAYS")
        for s in NSScreen.screens {
            let id = Displays.displayID(s)
            out.append("  \(id) \(Displays.name(s)) uuid \(Displays.uuid(s)?.prefix(8) ?? "?") frame \(rect(s.frame)) visible \(rect(s.visibleFrame))"
                + " safe-area top \(Int(s.safeAreaInsets.top)) scale \(Int(s.backingScaleFactor))"
                + (s == NSScreen.main ? " (key display)" : ""))
        }
        out.append("")

        out.append("SETTINGS")
        out.append("  menu bar hides in full screen: " + menuBarSetting())
        out.append("  macOS Dock auto-hide: \(pref("autohide", "com.apple.dock") ?? "off (default)"), Stage Manager: \(pref("GloballyEnabled", "com.apple.WindowManager") ?? "off (default)")")
        out.append("  Accessibility: \(AXIsProcessTrusted()), Screen Recording: \(CGPreflightScreenCaptureAccess()), window owners readable: \(ownersReadable())")
        out.append("  DockDock 'Show docks in full screen': \(Store.shared.settings.showDocksInFullScreen)")
        out.append("")

        out.append("FRONTMOST APP")
        if let f = NSWorkspace.shared.frontmostApplication {
            let policy = f.activationPolicy == .regular ? "regular" : (f.activationPolicy == .accessory ? "accessory" : "prohibited")
            out.append("  \(f.localizedName ?? "?") (\(f.bundleIdentifier ?? "?"), pid \(f.processIdentifier), \(policy))"
                + ", reports AXFullScreen: \(AXIsProcessTrusted() ? String(appIsFullScreen(f.processIdentifier)) : "unknown, needs Accessibility")")
        }
        out.append("  presentation options now: \(NSApp.currentSystemPresentationOptions.rawValue) (hideDock \(NSApp.currentSystemPresentationOptions.contains(.hideDock)), hideMenuBar \(NSApp.currentSystemPresentationOptions.contains(.hideMenuBar)))")
        out.append("")

        out.append("BIG WINDOWS (cover at least half a display, front to back; layer, pid, frame, what it means)")
        let screens = inputs.screens
        var listed = 0
        for w in windowList() where listed < 20 {
            guard let s = screens.max(by: { overlap(w.frame, $0.bounds) < overlap(w.frame, $1.bounds) }),
                  overlap(w.frame, s.bounds) >= 0.5 else { continue }
            out.append("  \(w.owner.isEmpty ? "(no name)" : w.owner) pid \(w.pid) layer \(w.layer) \(rect(w.frame)) on display \(s.id): \(match(w.frame, s))")
            listed += 1
        }
        if listed == 0 { out.append("  none") }
        out.append("")

        out.append("DOCKS")
        let docks = AppDelegate.shared?.orderedControllers ?? []
        if docks.isEmpty { out.append("  (no docks in this run)") }
        out += docks.map { "  " + $0.fullScreenLine }
        out.append("")

        out.append("RECENT CHANGES (this run, newest last)")
        out += shared.history.isEmpty ? ["  none yet"] : shared.history.suffix(25).map { "  " + $0 }
        out.append("")
        out.append("Live log: log stream --predicate 'subsystem == \"app.dockdock.mac\" AND category == \"fullscreen\"'")
        return out.joined(separator: "\n")
    }

    /// Puts the report on the clipboard.
    @MainActor static func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report(), forType: .string)
    }

    /// The same, a few seconds later, so you can switch to the full-screen app first.
    @MainActor static func copyReport(after seconds: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            MainActor.assumeIsolated {
                copyReport()
                NSSound(named: "Glass")?.play()
            }
        }
    }

    // MARK: Helpers

    private static func rect(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))" }

    private static func machineModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    private static func pref(_ key: String, _ domain: String) -> String? {
        guard let v = CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return nil }
        return "\(v)"
    }

    /// `defaults read com.apple.spaces spans-displays`: 1 means displays share Spaces (the separate-Spaces switch is off).
    private static func spansDisplays() -> String {
        switch pref("spans-displays", "com.apple.spaces") {
        case "1": return "NO (displays share one Space, spans-displays = 1)"
        case "0", nil: return "yes (default)"
        case let other?: return "unclear (spans-displays = \(other))"
        }
    }

    /// System Settings > Menu Bar > "Automatically hide and show the menu bar".
    private static func menuBarSetting() -> String {
        let visible = pref("AppleMenuBarVisibleInFullscreen", kCFPreferencesAnyApplication as String)
        let hide = pref("_HIHideMenuBar", kCFPreferencesAnyApplication as String)
        let text = visible == "1" ? "no, it stays visible (Never)" : "yes (default)"
        return "\(text) [AppleMenuBarVisibleInFullscreen = \(visible ?? "unset"), _HIHideMenuBar = \(hide ?? "unset")]"
    }

    /// Whether other apps' names show up in the window list; they don't when Screen Recording is refused on some macOS versions.
    private static func ownersReadable() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = getpid()
        let others = list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) != me }
        return others.isEmpty || others.contains { (($0[kCGWindowOwnerName as String] as? String) ?? "").isEmpty == false }
    }
}

extension DockController {
    /// One line for the diagnostics report: where this dock is and what the full-screen logic does to it.
    var fullScreenLine: String {
        let d = dock
        return "\(d.name): edge \(d.edge), shown \(d.effectiveVisibility), display \(Displays.describe(d)), visible \(state.visible), "
            + "panel on screen \(panel.isVisible), full screen here \(FullScreenWatch.shared.covers(screenForReport)), "
            + "hidden for full screen \(isHiddenForFullScreen)"
    }
}
