import AppKit
import SwiftUI

// "Apps people actually use" widgets (docs/research/app-widgets.md, docs/audit/app-widgets.md). This file registers them
// (NewWidgets5 hands everything it doesn't know to `AppWidgets`) and holds what they share: reading a Dock badge as a
// number, the list of well-known apps, picking apps from a menu, and the small views (icon, badge, flash) every tile
// uses. The widgets themselves are in AppWidgets1.swift and the files after it.
//
// Data sources, all without a new permission and without the network: the Dock badges that BadgeMonitor already reads
// through Accessibility (the same switch as the dock's own badges), NSWorkspace (running apps, activation), the file
// system, the clock. Each widget degrades to a still, honest tile when its source isn't available.

enum AppWidgets {
    static let specs: [WidgetSpec] = [
        // Apps and unread counts
        WidgetSpec(raw: "appBadge", title: "App Badge", symbol: "app.badge", category: "Work & AI", hoverLabel: true),
        WidgetSpec(raw: "unreadHub", title: "Unread Hub", symbol: "tray.full", category: "Work & AI", widthFactor: 2.3, hasPopover: true),
        WidgetSpec(raw: "appGrid", title: "App Grid", symbol: "square.grid.2x2.fill", category: "Work & AI"),
        // Time
        WidgetSpec(raw: "workday", title: "Workday", symbol: "briefcase", category: "Time & Calendar", hasPopover: true),
        WidgetSpec(raw: "appTime", title: "App Time", symbol: "hourglass", category: "Work & AI", widthFactor: 1.7, hasPopover: true),
        // Mac
        WidgetSpec(raw: "appMemory", title: "App Memory", symbol: "memorychip", category: "Mac", widthFactor: 1.7, hasPopover: true),
        WidgetSpec(raw: "devPorts", title: "Dev Ports", symbol: "network", category: "Mac", widthFactor: 1.7, hasPopover: true),
        WidgetSpec(raw: "onAir", title: "On Air", symbol: "mic.fill", category: "Mac", hoverLabel: true),
        // Files and focus
        WidgetSpec(raw: "screenshotShelf", title: "Screenshot Shelf", symbol: "photo.stack", category: "Files & Content", widthFactor: 2.3, hoverLabel: true),
        WidgetSpec(raw: "downloads", title: "Downloads", symbol: "arrow.down.circle", category: "Files & Content", widthFactor: 1.5, hasPopover: true),
        WidgetSpec(raw: "recentDocs", title: "Recent Documents", symbol: "doc.text", category: "Files & Content", hasPopover: true),
        WidgetSpec(raw: "timesheet", title: "Timesheet", symbol: "clock.badge.checkmark", category: "Productivity", widthFactor: 1.8, hasPopover: true),
    ]

    @ViewBuilder static func view(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "appBadge": AppBadgeWidget(ctx: ctx)
        case "unreadHub": UnreadHubWidget(ctx: ctx)
        case "appGrid": AppGridWidget(ctx: ctx)
        case "workday": WorkdayWidget(ctx: ctx)
        case "appTime": AppTimeWidget(ctx: ctx)
        case "appMemory": AppMemoryWidget(ctx: ctx)
        case "devPorts": DevPortsWidget(ctx: ctx)
        case "onAir": OnAirWidget(ctx: ctx)
        case "screenshotShelf": ScreenshotsWidget(ctx: ctx)
        case "downloads": DownloadsWidget(ctx: ctx)
        case "recentDocs": RecentDocsWidget(ctx: ctx)
        case "timesheet": TimesheetWidget(ctx: ctx)
        default: EmptyView()
        }
    }

    @ViewBuilder static func menu(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "appBadge": AppBadgeWidgetMenu(ctx: ctx)
        case "unreadHub": UnreadHubWidgetMenu(ctx: ctx)
        case "appGrid": AppGridWidgetMenu(ctx: ctx)
        case "workday": WorkdayWidgetMenu(ctx: ctx)
        case "appTime": AppTimeWidgetMenu(ctx: ctx)
        case "appMemory": AppMemoryWidgetMenu(ctx: ctx)
        case "devPorts": DevPortsWidgetMenu(ctx: ctx)
        case "onAir": OnAirWidgetMenu(ctx: ctx)
        case "screenshotShelf": ScreenshotsWidgetMenu(ctx: ctx)
        case "downloads": DownloadsWidgetMenu(ctx: ctx)
        case "recentDocs": RecentDocsWidgetMenu(ctx: ctx)
        case "timesheet": TimesheetWidgetMenu(ctx: ctx)
        default: EmptyView()
        }
    }

    @ViewBuilder static func popover(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "unreadHub": UnreadHubWidgetPopover(ctx: ctx)
        case "workday": WorkdayWidgetPopover(ctx: ctx)
        case "appTime": AppTimeWidgetPopover(ctx: ctx)
        case "appMemory": AppMemoryWidgetPopover(ctx: ctx)
        case "devPorts": DevPortsWidgetPopover(ctx: ctx)
        case "downloads": DownloadsWidgetPopover(ctx: ctx)
        case "recentDocs": RecentDocsWidgetPopover(ctx: ctx)
        case "timesheet": TimesheetWidgetPopover(ctx: ctx)
        default: EmptyView()
        }
    }

    /// Widgets without a context menu of their own.
    static let noMenu: Set<String> = []

    /// Widgets that start their own drag (a file out of the tile), so the dock must not reorder by dragging them.
    static let ownsDrag: Set<String> = ["screenshotShelf"]

    static func didRemove(_ raw: String, id: UUID) {}


    private static let accessibility = WidgetNeed(kind: .optional, name: "Accessibility (optional)",
        detail: "Unread counts are read from the Dock badges, like the dock's own badges: Accessibility and Show badges on. Without them the tile still opens the app.")

    static let gallery: [String: WidgetGalleryEntry] = [
        "appBadge": .init(blurb: "Any app's icon with its unread count, such as Outlook, Teams, Slack or Mail.", keywords: ["unread", "notifications", "outlook", "teams", "slack", "mail", "messages", "whatsapp", "discord", "badge", "inbox"], need: accessibility),
        "unreadHub": .init(blurb: "The unread count of your chat and mail apps added together, with each app beside it.", keywords: ["unread", "inbox", "notifications", "messages", "mail", "teams", "slack", "total", "badge"], need: accessibility),
        "appGrid": .init(blurb: "Four apps in one tile, each with its unread count and a dot while it runs.", keywords: ["launcher", "apps", "group", "folder", "unread", "badge", "quick"], need: accessibility),
        "appTime": .init(blurb: "How long you have spent in each app today, with the app you used most.", keywords: ["screen time", "focus", "tracking", "usage", "front app", "hours", "productivity", "timer"]),
        "appMemory": .init(blurb: "The apps using the most memory right now, Chrome's helpers included, with a Quit button.", keywords: ["ram", "chrome", "browser", "slow", "heavy", "activity monitor", "hog"]),
        "devPorts": .init(blurb: "The ports your dev servers listen on; click one to open it in the browser.", keywords: ["localhost", "server", "node", "developer", "vite", "docker", "tcp", "web"]),
        "onAir": .init(blurb: "Glows red with a timer while any app is using the microphone, such as in a call.", keywords: ["microphone", "call", "meeting", "teams", "zoom", "recording", "live", "privacy"]),
        "screenshotShelf": .init(blurb: "Your latest screenshots as thumbnails: click to open, drag one into a mail or a chat.", keywords: ["screenshot", "screen capture", "screen recording", "images", "drag", "latest", "shelf"],
                                 need: .init(kind: .permission, name: "Folder access",
                                             detail: "macOS asks before DockDock may look inside Desktop, Documents or Downloads, if that is where your screenshots go.")),
        "downloads": .init(blurb: "Downloads in progress with their speed, and how many files arrived today.", keywords: ["download", "chrome", "safari", "firefox", "progress", "files", "folder"],
                           need: .init(kind: .permission, name: "Folder access", detail: "macOS asks before DockDock may look inside your Downloads folder, the first time you add it.")),
        "recentDocs": .init(blurb: "The documents you opened in the last week, from Word, Excel, Preview and any other app.", keywords: ["recent", "files", "documents", "word", "excel", "pdf", "history", "spotlight"]),
        "timesheet": .init(blurb: "A work timer with today's hours and your week against a 37.5 hour target.", keywords: ["time tracking", "hours", "work", "toggl", "clock in", "billable", "week", "flex"]),
        "workday": .init(blurb: "A ring for your working day: time left until you finish, or until you start.", keywords: ["work", "hours", "office", "shift", "day", "left", "home time", "progress"]),
    ]
}

// MARK: - Dock badges as numbers

enum AWBadge {
    struct Value: Equatable {
        var count: Int
        /// "99+" style: the app only says "at least".
        var plus = false
        /// A badge without a number (a dot, "!"): something wants attention.
        var dot = false
    }

    /// Reads a Dock badge label ("3", "1,234", "99+", "•", "!"). nil = no badge (empty or zero).
    static func parse(_ label: String?) -> Value? {
        guard let raw = label?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        var digits = ""
        var plus = false
        var rest = raw[...]
        while let c = rest.first, c.isNumber || ",. \u{00A0}\u{202F}".contains(c) {
            if c.isNumber { digits.append(c) }
            rest = rest.dropFirst()
        }
        if !digits.isEmpty, let n = Int(digits) {
            if n == 0 { return nil }
            if rest.first == "+" { plus = true }
            return Value(count: n, plus: plus)
        }
        return Value(count: 0, dot: true)
    }

    /// "4", "99+", "•".
    static func text(_ v: Value?) -> String {
        guard let v else { return "" }
        if v.count > 0 { return v.count > 99 ? "99+" : "\(v.count)\(v.plus ? "+" : "")" }
        return "•"
    }

    /// The sum of several apps: numbers add up, dots count as "something is waiting".
    static func total(_ vs: [Value?]) -> Value {
        var t = Value(count: 0)
        for v in vs.compactMap({ $0 }) {
            t.count += v.count
            t.plus = t.plus || v.plus
            t.dot = t.dot || v.dot
        }
        return t
    }

    /// Big number for the hub: the sum, "999+" when huge, "•" when only dots, "0" when clear.
    static func totalText(_ t: Value) -> String {
        if t.count > 0 { return t.count > 999 ? "999+" : "\(t.count)\(t.plus ? "+" : "")" }
        return t.dot ? "•" : "0"
    }

    static func spoken(_ v: Value?) -> String {
        guard let v else { return "no unread" }
        return v.count > 0 ? "\(v.count)\(v.plus ? " or more" : "") unread" : "needs attention"
    }
}

// MARK: - Apps: the well-known ones, config lists, picking

struct AWApp: Equatable {
    let name: String
    let bundleIDs: [String]
}

enum AWApps {
    /// What people at a desk keep open, in the order a fresh widget picks them (work chat and mail first).
    static let known: [AWApp] = [
        AWApp(name: "Outlook", bundleIDs: ["com.microsoft.Outlook"]),
        AWApp(name: "Teams", bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"]),
        AWApp(name: "Slack", bundleIDs: ["com.tinyspeck.slackmacgap"]),
        AWApp(name: "Mail", bundleIDs: ["com.apple.mail"]),
        AWApp(name: "Messages", bundleIDs: ["com.apple.MobileSMS"]),
        AWApp(name: "WhatsApp", bundleIDs: ["net.whatsapp.WhatsApp", "desktop.WhatsApp"]),
        AWApp(name: "Discord", bundleIDs: ["com.hnc.Discord"]),
        AWApp(name: "Telegram", bundleIDs: ["ru.keepcoder.Telegram", "org.telegram.desktop"]),
        AWApp(name: "Signal", bundleIDs: ["org.whispersystems.signal-desktop"]),
        AWApp(name: "Notion Calendar", bundleIDs: ["com.cron.electron"]),
        AWApp(name: "Spark", bundleIDs: ["com.readdle.SparkDesktop", "com.readdle.SparkDesktop.appstore"]),
        AWApp(name: "FaceTime", bundleIDs: ["com.apple.FaceTime"]),
        AWApp(name: "Reminders", bundleIDs: ["com.apple.reminders"]),
    ]

    static func path(for app: AWApp) -> String? {
        for id in app.bundleIDs {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u.standardizedFileURL.path }
        }
        return nil
    }

    /// Well-known apps that are installed, in `known` order.
    static func installed() -> [(app: AWApp, path: String)] {
        known.compactMap { a in path(for: a).map { (a, $0) } }
    }

    /// What a new widget shows when nothing is chosen yet: the first `count` well-known apps that are installed
    /// (Mail and Messages come with every Mac, so there is always something).
    static func defaults(installed paths: [String], count: Int) -> [String] { Array(paths.prefix(max(0, count))) }

    private static var defaultCache: [String]?
    static func defaultPaths(count: Int) -> [String] {
        if defaultCache == nil { defaultCache = installed().map(\.path) }
        return defaults(installed: defaultCache ?? [], count: count)
    }

    /// The paths in a widget's config ("apps" is one path per line).
    static func list(_ raw: String?) -> [String] {
        var seen = Set<String>()
        return (raw ?? "").split(separator: "\n").map(String.init).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    static func encode(_ paths: [String]) -> String? { paths.isEmpty ? nil : paths.joined(separator: "\n") }

    static func name(_ path: String) -> String {
        var n = FileManager.default.displayName(atPath: path)
        if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        return n
    }

    static func launch(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { NSSound.beep(); return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
    }

    /// Sample apps for gallery previews: apps every Mac has, so a picture never shows what is on this Mac.
    static let samplePaths = ["/System/Applications/Mail.app", "/System/Applications/Messages.app",
                              "/System/Applications/FaceTime.app", "/System/Applications/Reminders.app"]
    static let sampleBadges: [String: AWBadge.Value] = [
        "/System/Applications/Mail.app": AWBadge.Value(count: 4),
        "/System/Applications/Messages.app": AWBadge.Value(count: 2),
        "/System/Applications/FaceTime.app": AWBadge.Value(count: 0, dot: true),
    ]
}

/// "Change App" style menus: running apps, well-known ones, and "Choose…".
struct AWPickMenu: View {
    let title: String
    /// Paths that are already chosen (left out of the list).
    var excluding: [String] = []
    let pick: (String) -> Void

    var body: some View {
        let skip = Set(excluding)
        let running = RunningApps.shared.apps.compactMap { a -> (String, String)? in
            guard let p = a.bundleURL?.standardizedFileURL.path, !skip.contains(p) else { return nil }
            return (a.localizedName ?? AWApps.name(p), p)
        }
        let suggested = AWApps.installed().filter { s in !skip.contains(s.path) && !running.contains(where: { r in r.1 == s.path }) }
        Menu(title) {
            if !suggested.isEmpty {
                Section("Suggested") { ForEach(suggested, id: \.path) { s in Button(s.app.name) { pick(s.path) } } }
            }
            if !running.isEmpty {
                Section("Running") { ForEach(running, id: \.1) { r in Button(r.0) { pick(r.1) } } }
            }
            Divider()
            Button("Choose…") { AWPick.choose(multiple: false) { if let p = $0.first, !skip.contains(p) { pick(p) } } }
        }
    }
}

enum AWPick {
    /// The standard open panel for apps. Opened a moment later so the context menu has closed first.
    static func choose(multiple: Bool, done: @escaping ([String]) -> Void) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.title = "Choose App"
            panel.prompt = "Choose"
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = multiple
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            guard panel.runModal() == .OK else { return }
            done(panel.urls.map { $0.standardizedFileURL.path }.filter { $0.hasSuffix(".app") })
        }
    }
}

// MARK: - Small views

enum AWColor {
    static let red = Color(red: 1.0, green: 0.23, blue: 0.19)
}

/// The red unread pill, drawn like the Dock's (white rim).
struct AWBadgeView: View {
    let text: String
    let height: CGFloat
    var body: some View {
        Text(text.count > 3 ? String(text.prefix(2)) + "…" : text)
            .font(.system(size: height * 0.62, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, height * 0.26)
            .frame(minWidth: height, minHeight: height)
            .background(Capsule().fill(AWColor.red))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: max(0.75, height * 0.07)))
            .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
            .fixedSize()
            .allowsHitTesting(false)
            .wmRoll(text)
    }
}

/// An app icon with its badge and, optionally, a running dot underneath. Greyed a little while the app is closed.
struct AWAppIcon: View {
    let path: String
    let size: CGFloat
    var badge: AWBadge.Value?
    var running = true
    var showDot = false

    var body: some View {
        let h = max(9, size * 0.42)
        Image(nsImage: IconCache.icon(forPath: path))
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
            .saturation(running ? 1 : 0.55)
            .opacity(running ? 1 : 0.8)
            .overlay(alignment: .topTrailing) {
                if let badge {
                    AWBadgeView(text: AWBadge.text(badge), height: h)
                        .wmPop(AWBadge.text(badge))
                        .offset(x: h * 0.38, y: -h * 0.38)
                }
            }
            .overlay(alignment: .bottom) {
                if showDot && running {
                    Circle().fill(Color.primary.opacity(0.6)).frame(width: max(2.5, size * 0.1), height: max(2.5, size * 0.1))
                        .offset(y: max(2.5, size * 0.1) * 1.9)
                }
            }
    }
}

/// A one-shot rim of light around the tile when `trigger` changes (a new message). Nothing runs at rest; none under Reduce Motion.
private struct AWFlash<T: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    let trigger: T
    let color: Color
    let radius: CGFloat
    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            content.overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(color, lineWidth: 2)
                    .keyframeAnimator(initialValue: 0.0, trigger: trigger) { v, o in v.opacity(o) } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(1.0, duration: 0.12)
                            CubicKeyframe(0.0, duration: 1.0)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    /// A rim of light around the tile whenever `trigger` changes.
    func awFlash<T: Equatable>(_ trigger: T, color: Color, size: CGFloat) -> some View {
        modifier(AWFlash(trigger: trigger, color: color, radius: size * 0.24))
    }
}

/// What the unread widgets say when Dock badges can't be read.
enum AWAccess {
    static func fix() { BadgeMonitor.shared.requestAccess() }
}

/// A plain yes/no alert for a destructive menu item.
func awConfirm(_ title: String, message: String, button: String) -> Bool {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = title
    a.informativeText = message
    a.addButton(withTitle: button)
    a.addButton(withTitle: "Cancel")
    return a.runModal() == .alertFirstButtonReturn
}
