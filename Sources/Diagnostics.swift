import AppKit
import ApplicationServices
import OSLog

// MARK: - Copy Diagnostics
//
// One plain-text report for bug reports: versions, displays, permissions, the docks' shape, every setting's value and the
// last minutes of DockDock's own log. CoolDock calls this "Export Diagnostics" and promises nothing is uploaded; the
// same here: it only goes to the clipboard. It holds no app names, file names, window titles, widget content or anything
// from mail and calendars: docks are described by counts, and the home folder is written as ~.

/// App names stay out of the system log (and so out of Copy Diagnostics): log lines say "pid 123 app#3fa2", a short stable
/// hash of the name, which tells two apps apart without naming them. Real names live only in the opt-in reports
/// (Window Clearance Report, Full-Screen Diagnostics).
enum LogRedaction {
    static func token(_ name: String, pid: pid_t) -> String {
        var h: UInt32 = 2166136261                       // FNV-1a
        for b in name.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return "pid \(pid) app#" + String(format: "%04x", h & 0xffff)
    }

    /// Belt and braces for the log text in Copy Diagnostics: any running app's name (or one in `extra`) that still got in
    /// is replaced by <app>. Longest names first; names under 3 characters and our own are left (they would eat ordinary words).
    static func redact(_ text: String, names: [String]) -> String {
        var out = text
        for n in Set(names).filter({ $0.count >= 3 && $0 != "DockDock" }).sorted(by: { $0.count > $1.count }) {
            out = out.replacingOccurrences(of: n, with: "<app>")
        }
        return out
    }

    static func runningAppNames() -> [String] {
        let read = { NSWorkspace.shared.runningApplications.compactMap(\.localizedName) }
        return Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
    }
}

enum AppDiagnostics {
    static func report(includeLog: Bool = true) -> String {
        var out: [String] = []
        let pv = ProcessInfo.processInfo.operatingSystemVersion
        let info = Bundle.main.infoDictionary
        out.append("DockDock diagnostics, \(ISO8601DateFormatter().string(from: Date()))")
        out.append("DockDock \(info?["CFBundleShortVersionString"] as? String ?? "?") (build \(info?["CFBundleVersion"] as? String ?? "?")), "
                   + "macOS \(pv.majorVersion).\(pv.minorVersion).\(pv.patchVersion), \(model())")
        out.append("")
        out.append("PERMISSIONS")
        out.append("  Accessibility: \(AXIsProcessTrusted()), Screen Recording: \(CGPreflightScreenCaptureAccess())")
        out.append("  macOS Dock auto-hide: \(pref("autohide", "com.apple.dock") ?? "off (default)"), Stage Manager: "
                   + "\(pref("GloballyEnabled", "com.apple.WindowManager") ?? "off (default)"), Reduce Motion: "
                   + "\(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion), Reduce Transparency: "
                   + "\(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)")
        out.append("")
        out.append("DISPLAYS (\(NSScreen.screens.count))")
        for s in NSScreen.screens {
            out.append("  \(Int(s.frame.width))x\(Int(s.frame.height)) at \(Int(s.frame.minX)),\(Int(s.frame.minY)), scale \(Int(s.backingScaleFactor))"
                       + ", visible height \(Int(s.visibleFrame.height)), notch inset \(Int(s.safeAreaInsets.top))\(s == NSScreen.main ? " (key)" : "")")
        }
        out.append("")
        let config = Store.shared.config
        out.append("DOCKS (\(config.docks.count)) and \(config.profiles.count) profile(s)")
        for d in config.docks {
            let items = config.profiles.first { $0.id == d.profileID }?.items ?? []
            var kinds: [String: Int] = [:]
            for i in items { kinds["\(i.kind)", default: 0] += 1 }
            out.append("  dock \(d.enabled ? "on" : "off"): edge \(d.edge.rawValue), visibility \(d.effectiveVisibility.rawValue), "
                       + "display \(d.screenMode.rawValue), items \(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
        }
        out.append("")
        out.append("SETTINGS")
        for child in Mirror(reflecting: Store.shared.settings).children {
            guard let label = child.label else { continue }
            out.append("  \(label): \(summarise(child.value))")
        }
        out.append("")
        if includeLog { out += recentLog() }
        return redact(out.joined(separator: "\n"))
    }

    /// Plain values print as they are; lists and structures as a count.
    static func summarise(_ v: Any) -> String {
        switch v {
        case let b as Bool: return String(b)
        case let n as Int: return String(n)
        case let d as Double: return String(format: "%g", d)
        case let s as String: return s.count > 40 ? "text" : s
        case let a as [Any]: return "\(a.count) item(s)"
        default:
            let m = Mirror(reflecting: v)
            if m.displayStyle == .enum { return String(describing: v).prefix(40).description }
            return "set"
        }
    }

    /// The home folder and the user name never leave the Mac in a report.
    static func redact(_ s: String) -> String {
        var r = s.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let user = NSUserName()
        if user.count > 2 { r = r.replacingOccurrences(of: "/Users/\(user)", with: "/Users/~") }
        return r
    }

    private static func recentLog() -> [String] {
        var lines = ["LOG (DockDock's own, last 15 minutes, newest last, at most 150 lines)"]
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let entries = try store.getEntries(at: store.position(date: Date().addingTimeInterval(-900)),
                                               matching: NSPredicate(format: "subsystem == %@", "app.dockdock.mac"))
            let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
            let names = LogRedaction.runningAppNames()
            let all = entries.compactMap { $0 as? OSLogEntryLog }.map {
                "  \(f.string(from: $0.date)) [\($0.category)] " + LogRedaction.redact($0.composedMessage, names: names)
            }
            lines += all.suffix(150)
            if all.isEmpty { lines.append("  (nothing logged)") }
        } catch {
            lines.append("  (the log could not be read: \(error.localizedDescription))")
        }
        return lines
    }

    private static func model() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "unknown Mac" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    private static func pref(_ key: String, _ domain: String) -> String? {
        UserDefaults(suiteName: domain)?.object(forKey: key).map { "\($0)" }
    }

    @MainActor static func copy() {
        let text = report()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
