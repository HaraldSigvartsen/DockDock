import AppKit
import SwiftUI

// App widgets, part 1: App Badge, Unread Hub, App Grid (Dock badges of the apps people live in) and Workday.
// Registered in AppWidgets.swift. Unread counts come from BadgeMonitor (Accessibility, the same reading the dock's
// own badges use); nothing else is read and nothing leaves the Mac.

// MARK: - Live state shared by the three badge widgets

/// One app as a tile sees it.
struct AWAppState: Identifiable, Equatable {
    var path: String
    var badge: AWBadge.Value?
    var running: Bool
    var id: String { path }
    var name: String { AWApps.name(path) }
}

private enum AWStates {
    static func live(_ paths: [String], badges: BadgeMonitor, running: RunningApps) -> [AWAppState] {
        paths.map { p in AWAppState(path: p, badge: AWBadge.parse(badges.badge(forPath: p)), running: running.app(forPath: p) != nil) }
    }
    static func sample(_ paths: [String]) -> [AWAppState] {
        paths.enumerated().map { i, p in AWAppState(path: p, badge: AWApps.sampleBadges[p], running: i < 3) }
    }
}

// MARK: - App Badge

enum AWSingle {
    /// The chosen app, or the first well-known installed one.
    static func path(_ cfg: [String: String]) -> String {
        if let p = cfg["app"], !p.isEmpty { return p }
        return AWApps.defaultPaths(count: 1).first ?? "/System/Applications/Mail.app"
    }
}

struct AppBadgeWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            AppBadgeLive(ctx: ctx)
        } else {
            AppBadgeContent(ctx: ctx, state: AWStates.sample(["/System/Applications/Mail.app"]).map { var s = $0; s.badge = AWBadge.Value(count: 3); return s }[0], trusted: true)
        }
    }
}

private struct AppBadgeLive: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var running = RunningApps.shared
    var body: some View {
        let path = AWSingle.path(ctx.config)
        AppBadgeContent(ctx: ctx, state: AWStates.live([path], badges: badges, running: running)[0], trusted: badges.trusted)
    }
}

private struct AppBadgeContent: View {
    let ctx: WidgetContext
    let state: AWAppState
    let trusted: Bool

    var body: some View {
        let s = ctx.size
        let text = AWBadge.text(state.badge)
        AWAppIcon(path: state.path, size: s * 0.66, badge: state.badge, running: state.running)
            .frame(width: s, height: s)
            .tile(width: s, height: s, enabled: ctx.tiles)
            .awFlash(text, color: AWColor.red, size: s)
            .overlay(alignment: .bottomTrailing) {
                if !trusted && state.running {
                    Image(systemName: "lock.fill").font(.system(size: s * 0.11, weight: .bold)).foregroundStyle(.secondary)
                        .padding(s * 0.06)
                }
            }
            .onTapGesture { if ctx.interactive { AWApps.launch(state.path) } }
            .help(help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(state.name), \(trusted ? AWBadge.spoken(state.badge) : "unread counts need Accessibility")")
            .accessibilityAddTraits(.isButton)
    }

    private var help: String {
        if !trusted { return "\(state.name): allow Accessibility to see unread counts" }
        if !state.running { return "Open \(state.name)" }
        return "\(state.name): \(AWBadge.spoken(state.badge))"
    }
}

struct AppBadgeWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    var body: some View {
        let path = AWSingle.path(ctx.config)
        Button("Open \(AWApps.name(path))") { AWApps.launch(path) }
        AWPickMenu(title: "Change App", excluding: [path]) { ctx.setConfig("app", $0) }
        if !badges.trusted {
            Button("Show Unread (Requires Accessibility)…") { AWAccess.fix() }
        }
    }
}

// MARK: - Unread Hub

enum AWHub {
    static let limit = 6

    static func paths(_ cfg: [String: String]) -> [String] {
        let chosen = AWApps.list(cfg["apps"])
        return chosen.isEmpty ? AWApps.defaultPaths(count: 4) : Array(chosen.prefix(limit))
    }

    /// The apps the strip shows: those with something waiting first (most first), then the rest in the chosen order.
    static func strip(_ apps: [AWAppState], limit: Int) -> [AWAppState] {
        let ranked = apps.enumerated().sorted {
            let a = $0.element.badge, b = $1.element.badge
            let ka = (a?.count ?? (a == nil ? -1 : 0)), kb = (b?.count ?? (b == nil ? -1 : 0))
            return ka != kb ? ka > kb : $0.offset < $1.offset
        }
        return ranked.prefix(limit).map(\.element)
    }

    static func total(_ apps: [AWAppState]) -> AWBadge.Value { AWBadge.total(apps.map(\.badge)) }

    /// The app a click on the tile should open: the one with the most waiting (first one if all are clear).
    static func target(_ apps: [AWAppState]) -> AWAppState? { strip(apps, limit: 1).first }
}

struct UnreadHubWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            UnreadHubLive(ctx: ctx)
        } else {
            UnreadHubContent(ctx: ctx, apps: AWStates.sample(Array(AWApps.samplePaths.prefix(3))), trusted: true)
        }
    }
}

private struct UnreadHubLive: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var running = RunningApps.shared
    var body: some View {
        UnreadHubContent(ctx: ctx, apps: AWStates.live(AWHub.paths(ctx.config), badges: badges, running: running), trusted: badges.trusted)
    }
}

private struct UnreadHubContent: View {
    let ctx: WidgetContext
    let apps: [AWAppState]
    let trusted: Bool

    var body: some View {
        let s = ctx.size
        let total = AWHub.total(apps)
        let text = AWBadge.totalText(total)
        let shown = AWHub.strip(apps, limit: 3)
        HStack(spacing: s * 0.08) {
            VStack(alignment: .leading, spacing: s * 0.01) {
                if trusted {
                    Text(text)
                        .font(.system(size: s * 0.4, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(total.count > 0 || total.dot ? Color.primary : Color.secondary)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .wmRoll(text)
                        .wmPop(text, amount: 0.1)
                    mwCaption(total.count > 0 || total.dot ? "Unread" : "All clear", size: s)
                } else {
                    Image(systemName: "lock.fill").font(.system(size: s * 0.24, weight: .semibold)).foregroundStyle(ctx.accent)
                    Text("Allow Accessibility").font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .frame(width: s * 0.74, alignment: .leading)
            HStack(spacing: s * 0.08) {
                ForEach(shown) { a in
                    AWAppIcon(path: a.path, size: s * 0.37, badge: trusted ? a.badge : nil, running: a.running)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, s * 0.05)
        }
        .padding(.leading, s * 0.12)
        .padding(.trailing, s * 0.08)
        .tile(width: s * 2.3, height: s, enabled: ctx.tiles)
        .awFlash(text, color: AWColor.red, size: s)
        .onTapGesture {
            guard ctx.interactive else { return }
            if !trusted { AWAccess.fix() } else { ctx.openPopover() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trusted ? "Unread hub: \(text == "0" ? "all clear" : text + " unread")" : "Unread hub: allow Accessibility to see unread counts")
        .accessibilityAddTraits(.isButton)
    }
}

struct UnreadHubWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    var body: some View {
        let paths = AWHub.paths(ctx.config)
        if let t = AWHub.target(AWStates.live(paths, badges: badges, running: RunningApps.shared)) {
            Button("Open \(t.name)") { AWApps.launch(t.path) }
        }
        if paths.count < AWHub.limit {
            AWPickMenu(title: "Add App", excluding: paths) { ctx.setConfig("apps", AWApps.encode(paths + [$0])) }
        }
        if paths.count > 1 {
            Menu("Remove App") {
                ForEach(paths, id: \.self) { p in Button(AWApps.name(p)) { ctx.setConfig("apps", AWApps.encode(paths.filter { $0 != p })) } }
            }
        }
        if !AWApps.list(ctx.config["apps"]).isEmpty { Button("Use Suggested Apps") { ctx.setConfig("apps", nil) } }
        if !badges.trusted { Button("Show Unread (Requires Accessibility)…") { AWAccess.fix() } }
    }
}

struct UnreadHubWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var running = RunningApps.shared
    var body: some View {
        let apps = ctx.interactive ? AWStates.live(AWHub.paths(ctx.config), badges: badges, running: running) : AWStates.sample(Array(AWApps.samplePaths.prefix(3)))
        let total = AWHub.total(apps)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Unread", symbol: "tray.full")
            Text(total.count > 0 || total.dot ? "\(AWBadge.totalText(total)) waiting across \(apps.filter { $0.badge != nil }.count) \(apps.filter { $0.badge != nil }.count == 1 ? "app" : "apps")" : "Nothing waiting")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            ForEach(AWHub.strip(apps, limit: AWHub.limit)) { a in
                Button { if ctx.interactive { AWApps.launch(a.path); ctx.closePopover() } } label: {
                    HStack(spacing: 8) {
                        AWAppIcon(path: a.path, size: 22, badge: nil, running: a.running)
                        Text(a.name).font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 8)
                        if a.badge != nil {
                            AWBadgeView(text: AWBadge.text(a.badge), height: 16)
                        } else {
                            Text(a.running ? "Clear" : "Closed").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .mwRow()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if ctx.interactive && !badges.trusted {
                nwAction("Allow Accessibility to see counts", symbol: "lock.open") { AWAccess.fix() }
            }
        }
        .nwPopover(width: 260)
    }
}

// MARK: - App Grid

struct AppGridWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            AppGridLive(ctx: ctx)
        } else {
            AppGridContent(ctx: ctx, apps: AWStates.sample(AWApps.samplePaths), trusted: true)
        }
    }
}

enum AWGrid {
    static let slots = 4
    static func paths(_ cfg: [String: String]) -> [String] {
        let chosen = AWApps.list(cfg["apps"])
        return chosen.isEmpty ? AWApps.defaultPaths(count: slots) : Array(chosen.prefix(slots))
    }
}

private struct AppGridLive: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var running = RunningApps.shared
    var body: some View {
        AppGridContent(ctx: ctx, apps: AWStates.live(AWGrid.paths(ctx.config), badges: badges, running: running), trusted: badges.trusted)
    }
}

private struct AppGridContent: View {
    let ctx: WidgetContext
    let apps: [AWAppState]
    let trusted: Bool

    var body: some View {
        let s = ctx.size
        let icon = s * 0.33
        let total = AWBadge.totalText(AWHub.total(apps))
        VStack(spacing: s * 0.075) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: s * 0.1) {
                    ForEach(0..<2, id: \.self) { col in
                        let i = row * 2 + col
                        if i < apps.count {
                            AWAppIcon(path: apps[i].path, size: icon, badge: trusted ? apps[i].badge : nil, running: apps[i].running, showDot: true)
                                .contentShape(Rectangle())
                                .onTapGesture { if ctx.interactive { AWApps.launch(apps[i].path) } }
                                .help(apps[i].name)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(apps[i].name), \(AWBadge.spoken(trusted ? apps[i].badge : nil))")
                                .accessibilityAddTraits(.isButton)
                        } else {
                            RoundedRectangle(cornerRadius: icon * 0.22, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                .frame(width: icon, height: icon)
                        }
                    }
                }
            }
        }
        .frame(width: s, height: s)
        .tile(width: s, height: s, enabled: ctx.tiles)
        .awFlash(total, color: AWColor.red, size: s)
    }
}

struct AppGridWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var badges = BadgeMonitor.shared
    var body: some View {
        let paths = AWGrid.paths(ctx.config)
        if paths.count < AWGrid.slots {
            AWPickMenu(title: "Add App", excluding: paths) { ctx.setConfig("apps", AWApps.encode(paths + [$0])) }
        }
        if paths.count > 1 {
            Menu("Remove App") {
                ForEach(paths, id: \.self) { p in Button(AWApps.name(p)) { ctx.setConfig("apps", AWApps.encode(paths.filter { $0 != p })) } }
            }
        }
        if !AWApps.list(ctx.config["apps"]).isEmpty { Button("Use Suggested Apps") { ctx.setConfig("apps", nil) } }
        if !badges.trusted { Button("Show Unread (Requires Accessibility)…") { AWAccess.fix() } }
    }
}

// MARK: - Workday

enum AWWorkday {
    /// Start and end of the working day, in minutes after midnight.
    struct Hours: Equatable {
        var start: Int
        var end: Int
        static let standard = Hours(start: 8 * 60, end: 16 * 60)
    }

    enum State: Equatable {
        case off
        case before(minutesUntil: Int)
        case working(fraction: Double, minutesLeft: Int)
        case after
    }

    /// "08:00-16:00", "8-16", "8.30 – 16.15": hours and optional minutes. nil when it isn't a day (end before start).
    static func parse(_ s: String?) -> Hours? {
        guard let s else { return nil }
        let parts = s.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
            .split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let a = minutes(parts[0]), let b = minutes(parts[1]), b > a else { return nil }
        return Hours(start: a, end: b)
    }

    private static func minutes(_ s: String) -> Int? {
        let bits = s.split(whereSeparator: { ":.".contains($0) }).map(String.init)
        guard (1...2).contains(bits.count), let h = Int(bits[0]), (0...24).contains(h) else { return nil }
        let m = bits.count == 2 ? Int(bits[1]) : 0
        guard let m, (0..<60).contains(m), h * 60 + m <= 24 * 60 else { return nil }
        return h * 60 + m
    }

    static func format(_ h: Hours) -> String { "\(clock(h.start))-\(clock(h.end))" }

    static func clock(_ minutes: Int) -> String {
        let h = minutes / 60 % 24, m = minutes % 60
        return String(format: "%02d:%02d", h, m)
    }

    static func hours(_ cfg: [String: String]) -> Hours { parse(cfg["hours"]) ?? .standard }
    static func includesWeekends(_ cfg: [String: String]) -> Bool { cfg["weekends"] == "1" }

    static func state(now: Date, hours: Hours, weekends: Bool = false, calendar: Calendar = appCalendar) -> State {
        if !weekends && calendar.isDateInWeekend(now) { return .off }
        let c = calendar.dateComponents([.hour, .minute, .second], from: now)
        let secs = Double((c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0))
        let start = Double(hours.start * 60), end = Double(hours.end * 60)
        if secs < start { return .before(minutesUntil: Int(((start - secs) / 60).rounded(.up))) }
        if secs >= end { return .after }
        return .working(fraction: (secs - start) / (end - start), minutesLeft: Int(((end - secs) / 60).rounded(.up)))
    }

    /// "3:20" with "left" under it, "45" with "min left".
    static func left(_ minutes: Int) -> (value: String, unit: String) {
        minutes >= 60 ? ("\(minutes / 60):" + String(format: "%02d", minutes % 60), "left") : ("\(max(1, minutes))", "min left")
    }

    static func sample(_ hours: Hours = .standard) -> State { .working(fraction: 0.58, minutesLeft: 3 * 60 + 22) }
}

struct WorkdayWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            VisibleTimeline(.everyMinute) { t in
                WorkdayContent(ctx: ctx, state: AWWorkday.state(now: t.date, hours: AWWorkday.hours(ctx.config), weekends: AWWorkday.includesWeekends(ctx.config)),
                               hours: AWWorkday.hours(ctx.config))
            }
        } else {
            WorkdayContent(ctx: ctx, state: AWWorkday.sample(), hours: .standard)
        }
    }
}

private struct WorkdayContent: View {
    let ctx: WidgetContext
    let state: AWWorkday.State
    let hours: AWWorkday.Hours

    var body: some View {
        let s = ctx.size
        let (fraction, color) = ring
        ZStack {
            WMRing(fraction: fraction, color: color, lineWidth: s * 0.085)
                .padding(s * 0.13)
            centre
        }
        .frame(width: s, height: s)
        .tile(width: s, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var ring: (Double, Color) {
        switch state {
        case .working(let f, let left): return (f, left <= 30 ? .orange : ctx.accent)
        case .after: return (1, .green)
        default: return (0, ctx.accent)
        }
    }

    @ViewBuilder private var centre: some View {
        let s = ctx.size
        switch state {
        case .working(_, let left):
            let l = AWWorkday.left(left)
            VStack(spacing: 0) {
                Text(l.value).font(.system(size: s * 0.25, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).wmRoll(l.value)
                Text(l.unit).font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
        case .before:
            VStack(spacing: 0) {
                Text(AWWorkday.clock(hours.start)).font(.system(size: s * 0.23, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text("starts").font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary)
            }
        case .after:
            VStack(spacing: s * 0.01) {
                Image(systemName: "checkmark").font(.system(size: s * 0.24, weight: .bold)).foregroundStyle(.green)
                Text("done").font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary)
            }
        case .off:
            VStack(spacing: s * 0.01) {
                Image(systemName: "moon.stars.fill").font(.system(size: s * 0.22)).foregroundStyle(ctx.accent)
                Text("weekend").font(.system(size: s * 0.11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    private var spoken: String {
        switch state {
        case .working(_, let left): return "Workday, \(left / 60) hours \(left % 60) minutes left"
        case .before(let m): return "Workday starts in \(m / 60) hours \(m % 60) minutes"
        case .after: return "Workday done"
        case .off: return "Weekend"
        }
    }
}

struct WorkdayWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let h = AWWorkday.hours(ctx.config)
        Menu("Working Hours (\(AWWorkday.format(h)))") {
            ForEach(["07:00-15:00", "08:00-16:00", "08:00-17:00", "09:00-17:00", "09:00-18:00"], id: \.self) { p in
                Button { ctx.setConfig("hours", p) } label: {
                    if AWWorkday.parse(p) == h { Label(p, systemImage: "checkmark") } else { Text(p) }
                }
            }
            Divider()
            Button("Other…") {
                if let v = promptText("Working hours", message: "From and to, like 08:30-16:15.", value: AWWorkday.format(h)) {
                    if AWWorkday.parse(v) != nil { ctx.setConfig("hours", v) } else { NSSound.beep() }
                }
            }
        }
        let weekends = AWWorkday.includesWeekends(ctx.config)
        Button(weekends ? "Skip Weekends" : "Count Weekends as Workdays") { ctx.setConfig("weekends", weekends ? nil : "1") }
    }
}

struct WorkdayWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        VisibleTimeline(.everyMinute) { t in
            let hours = ctx.interactive ? AWWorkday.hours(ctx.config) : .standard
            let st = ctx.interactive ? AWWorkday.state(now: t.date, hours: hours, weekends: AWWorkday.includesWeekends(ctx.config)) : AWWorkday.sample()
            VStack(alignment: .leading, spacing: 8) {
                nwPopoverHeader("Workday", symbol: "briefcase")
                nwRow("Hours", AWWorkday.format(hours))
                switch st {
                case .working(let f, let left):
                    nwBar(f, color: ctx.accent)
                    nwRow("Done", NW.percent(f))
                    nwRow("Left", left >= 60 ? "\(left / 60) h \(left % 60) min" : "\(left) min")
                    nwRow("Finishes", AWWorkday.clock(hours.end))
                case .before(let m):
                    nwRow("Starts in", m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min")
                case .after:
                    Text("The working day is done.").font(.system(size: 12)).foregroundStyle(.secondary)
                case .off:
                    Text("It is the weekend. Right-click to count weekends as workdays.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .nwPopover(width: 240)
        }
    }
}
