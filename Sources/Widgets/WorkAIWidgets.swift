import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

// Work and AI: Outlook, AI Agents, Ask AI.
// No property-wrapper macros (@State etc.) – state lives in ObservableObject singletons.

// MARK: - Shared helpers

fileprivate enum WorkAI {
    static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "HH:mm"
        return f
    }()

    static func time(_ d: Date) -> String { hhmm.string(from: d) }

    static func appName(_ path: String) -> String {
        var n = FileManager.default.displayName(atPath: path)
        if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        return n
    }

    /// Launches the app, or brings it to the front if it is already running.
    static func launch(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { NSSound.beep(); return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
    }

    static func unreadText(_ badge: String?) -> String {
        guard let b = badge?.trimmingCharacters(in: .whitespaces), !b.isEmpty else { return "No unread" }
        if let n = Int(b) { return n == 1 ? "1 unread" : "\(n) unread" }
        if b.hasSuffix("+") { return "\(b) unread" }
        return "New emails"
    }

    static let red = Color(red: 1, green: 0.23, blue: 0.19)
}

/// Small red notification badge (own copy so we don't depend on DockViews internals).
fileprivate struct WorkAIBadge: View {
    let text: String
    let height: CGFloat
    var body: some View {
        Text(text.count > 3 ? String(text.prefix(2)) + "…" : text)
            .font(.system(size: height * 0.64, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, height * 0.26)
            .frame(minWidth: height, minHeight: height)
            .background(Capsule().fill(WorkAI.red))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: max(0.75, height * 0.07)))
            .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
            .fixedSize()
            .allowsHitTesting(false)
    }
}

/// Capsule button used in tiles and popovers (custom, so it themes with the accent colour).
fileprivate struct WorkAIPillStyle: ButtonStyle {
    var tint: Color
    var prominent = true
    var font: Font = .system(size: 12, weight: .semibold, design: .rounded)
    var hPad: CGFloat = 10
    var vPad: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background(Capsule().fill(prominent ? AnyShapeStyle(tint) : AnyShapeStyle(Color.primary.opacity(0.08))))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(prominent ? 0 : 0.08), lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - 1. Outlook

/// A calendar event reduced to what the Outlook widget shows.
struct OutlookWidgetMeeting: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let color: Color
    let location: String?
    let joinURL: URL?
    var isAllDay = false
    /// Cancelled by the organiser. Outlook keeps these in the calendar with a "Canceled:" title until you remove them.
    var canceled = false

    init(id: String, title: String, start: Date, end: Date, color: Color, location: String?, joinURL: URL?,
         isAllDay: Bool = false, canceled: Bool = false) {
        self.id = id; self.title = title; self.start = start; self.end = end
        self.color = color; self.location = location; self.joinURL = joinURL
        self.isAllDay = isAllDay; self.canceled = canceled
    }

    init(event e: EKEvent) {
        id = (e.calendarItemIdentifier) + "@" + String(Int(e.startDate.timeIntervalSince1970))
        let t = (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        title = t.isEmpty ? "Untitled" : t
        start = e.startDate
        end = e.endDate
        color = e.calendar.map { Color(nsColor: $0.color) } ?? .blue
        joinURL = OutlookJoin.link(in: e)
        location = OutlookWidgetMeeting.cleanLocation(e.location, hasLink: joinURL != nil)
        isAllDay = e.isAllDay
        canceled = CanceledMeeting.check(e)
    }

    /// The title without Outlook's "Canceled:" prefix (the list shows cancelled meetings struck through instead).
    var listTitle: String {
        guard canceled, let i = CanceledMeeting.prefixEnd(in: title) else { return title }
        let rest = title[i...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? title : rest
    }

    /// Drops locations that only repeat the meeting link or Outlook's "Microsoft Teams Meeting" placeholder.
    static func cleanLocation(_ raw: String?, hasLink: Bool) -> String? {
        let loc = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if loc.isEmpty || loc.lowercased().hasPrefix("http") { return nil }
        let l = loc.lowercased()
        if hasLink, l.contains("microsoft teams") || l.hasPrefix("zoom") || l.hasPrefix("google meet") { return nil }
        return loc
    }

    func isOngoing(at now: Date) -> Bool { start <= now && end > now }
    /// Within 15 minutes of start, or already running.
    func isImminent(at now: Date) -> Bool { end > now && start.timeIntervalSince(now) <= 15 * 60 }
}

/// Finds and opens Teams / Zoom / Google Meet / Webex links.
fileprivate enum OutlookJoin {
    private static let meeting = try! NSRegularExpression(pattern:
        #"https://(?:teams\.microsoft\.com/(?:l/meetup-join|meet)/|teams\.live\.com/meet/|(?:[a-z0-9-]+\.)*zoom\.us/(?:j|my|w|s)/|meet\.google\.com/[a-z]|(?:[a-z0-9-]+\.)*webex\.com/(?:meet/|join/|[a-z0-9-]+/j\.php))[^\s<>"'\)\]\}]+"#,
        options: [.caseInsensitive])
    /// Outlook "Safe Links" wrap the real URL in a `url=` query parameter.
    private static let safeLink = try! NSRegularExpression(pattern:
        #"https://[a-z0-9.-]*safelinks\.protection\.outlook\.com/\?[^\s<>"']+"#, options: [.caseInsensitive])

    static func link(in e: EKEvent) -> URL? {
        for s in [e.url?.absoluteString, e.location, e.notes] {
            if let s, let u = firstLink(in: s) { return u }
        }
        return nil
    }

    static func firstLink(in s: String) -> URL? {
        let range = NSRange(s.startIndex..., in: s)
        if let m = meeting.firstMatch(in: s, range: range), let r = Range(m.range, in: s) {
            var str = String(s[r])
            while let last = str.last, ".,;:!>*".contains(last) { str.removeLast() }
            return URL(string: str)
        }
        if let m = safeLink.firstMatch(in: s, range: range), let r = Range(m.range, in: s),
           let inner = URLComponents(string: String(s[r]))?.queryItems?.first(where: { $0.name == "url" })?.value,
           !inner.contains("safelinks.protection.outlook.com") {
            return firstLink(in: inner)
        }
        return nil
    }

    static func provider(_ u: URL) -> String {
        let h = (u.host ?? "").lowercased()
        if h.contains("teams.") { return "Teams" }
        if h.hasSuffix("zoom.us") { return "Zoom" }
        if h == "meet.google.com" { return "Google Meet" }
        if h.hasSuffix("webex.com") { return "Webex" }
        return "Meeting Link"
    }

    /// Teams meetup links go straight to the Teams app via `msteams:` when a handler is installed.
    static func appURL(for u: URL) -> URL {
        let host = "https://teams.microsoft.com"
        guard u.absoluteString.lowercased().hasPrefix(host + "/l/meetup-join"),
              let probe = URL(string: "msteams:"), NSWorkspace.shared.urlForApplication(toOpen: probe) != nil,
              let deep = URL(string: "msteams:" + u.absoluteString.dropFirst(host.count)) else { return u }
        return deep
    }

    static func open(_ u: URL) { NSWorkspace.shared.open(appURL(for: u)) }
}

fileprivate enum OutlookApp {
    static let defaultPath = "/Applications/Microsoft Outlook.app"
    static var path: String {
        if FileManager.default.fileExists(atPath: defaultPath) { return defaultPath }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Outlook")?.path ?? defaultPath
    }
    static var icon: NSImage { IconCache.icon(forPath: path) }
    static func open() { WorkAI.launch(path) }
    static func openCalendarApp() { WorkAI.launch("/System/Applications/Calendar.app") }
    static func openCalendarPrivacy() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(u)
        }
    }
    static var calendarDenied: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .denied || s == .restricted
    }
}

/// The calendar for the coming days, for the popover (own store – CalendarModel only exposes the next event).
final class OutlookWidgetAgenda: ObservableObject {
    static let shared = OutlookWidgetAgenda()
    /// How many days the popover covers, today included.
    static let days = 7
    @Published private(set) var upcoming: [OutlookWidgetMeeting] = []
    private let store = EKEventStore()
    private var observing = false

    func reload() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            if !upcoming.isEmpty { upcoming = [] }
            return
        }
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                self?.reload()
            }
        }
        let now = Date()
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: Self.days, to: dayStart) ?? now.addingTimeInterval(Double(Self.days) * 86_400)
        let pred = store.predicateForEvents(withStart: dayStart, end: end, calendars: nil)
        // A week of a very busy (or huge, subscribed) calendar can hold thousands of events: the popover lists the first
        // 300 by start time, which is far more than it can show, and building rows for the rest would only cost time.
        upcoming = store.events(matching: pred)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(300)
            .map(OutlookWidgetMeeting.init(event:))
    }

    /// Meetings grouped by day, starting today. All-day events come first in each day; an event that began
    /// before today (a multi-day holiday, say) is listed under today.
    static func byDay(_ meetings: [OutlookWidgetMeeting], now: Date) -> [(day: Date, meetings: [OutlookWidgetMeeting])] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let groups = Dictionary(grouping: meetings) { max(cal.startOfDay(for: $0.start), today) }
        return groups.keys.sorted().map { day in
            (day, groups[day]!.sorted {
                if $0.isAllDay != $1.isAllDay { return $0.isAllDay }
                return $0.start != $1.start ? $0.start < $1.start : $0.title < $1.title
            })
        }
    }
}

fileprivate enum OutlookSamples {
    /// Static "now" for gallery previews: today 13:48, so the next meeting reads "14:00 · Weekly Meeting / In 12 min".
    static var now: Date {
        Calendar.current.date(bySettingHour: 13, minute: 48, second: 0, of: Date()) ?? Date()
    }
    static func at(_ h: Int, _ m: Int, day: Int = 0) -> Date {
        let cal = Calendar.current
        let d = cal.date(byAdding: .day, value: day, to: Date()) ?? Date()
        return cal.date(bySettingHour: h, minute: m, second: 0, of: d) ?? d
    }
    static func allDay(_ day: Int, days: Int = 1) -> (Date, Date) {
        let start = Calendar.current.startOfDay(for: at(12, 0, day: day))
        return (start, Calendar.current.date(byAdding: .day, value: days, to: start) ?? start)
    }
    static let teams = URL(string: "https://teams.microsoft.com/l/meetup-join/19%3ameeting_sample%40thread.v2/0")
    static let zoom = URL(string: "https://acme.zoom.us/j/123456789")
    static var agenda: [OutlookWidgetMeeting] {
        [
            OutlookWidgetMeeting(id: "a", title: "Weekly Meeting", start: at(14, 0), end: at(14, 30), color: .blue,
                                 location: nil, joinURL: teams),
            OutlookWidgetMeeting(id: "b", title: "Customer Meeting – Acme", start: at(15, 0), end: at(16, 0), color: .purple,
                                 location: nil, joinURL: zoom),
            OutlookWidgetMeeting(id: "c", title: "Budget Review", start: at(16, 15), end: at(16, 45), color: .orange,
                                 location: "Fjord Room, 3rd Floor", joinURL: nil),
            OutlookWidgetMeeting(id: "d", title: "1:1 with Manager", start: at(17, 0), end: at(17, 30), color: .blue,
                                 location: nil, joinURL: teams),
        ]
    }
    /// Today's agenda plus the rest of the week, for the popover.
    static var week: [OutlookWidgetMeeting] {
        let offsite = allDay(2, days: 2)
        return agenda + [
            OutlookWidgetMeeting(id: "e", title: "Sprint Planning", start: at(9, 15, day: 1), end: at(10, 0, day: 1), color: .blue,
                                 location: nil, joinURL: teams),
            OutlookWidgetMeeting(id: "f", title: "Canceled: Vendor Demo", start: at(11, 0, day: 1), end: at(11, 30, day: 1),
                                 color: .purple, location: nil, joinURL: teams, canceled: true),
            OutlookWidgetMeeting(id: "g", title: "Lunch with the Design Team", start: at(12, 0, day: 1), end: at(13, 0, day: 1),
                                 color: .green, location: "Café Fjord", joinURL: nil),
            OutlookWidgetMeeting(id: "h", title: "Team Offsite", start: offsite.0, end: offsite.1, color: .orange,
                                 location: nil, joinURL: nil, isAllDay: true),
            OutlookWidgetMeeting(id: "i", title: "Quarterly Review", start: at(10, 0, day: 3), end: at(11, 30, day: 3), color: .purple,
                                 location: nil, joinURL: zoom),
        ]
    }
}

fileprivate struct OutlookTileState {
    var meeting: OutlookWidgetMeeting?
    var calendarAuthorized: Bool
    var unread: String?
    var badgesTrusted: Bool
    var outlookRunning: Bool
}

struct OutlookWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            OutlookLiveTile(ctx: ctx)
        } else {
            OutlookTileContent(ctx: ctx, s: OutlookTileState(meeting: OutlookSamples.agenda.first, calendarAuthorized: true,
                                                             unread: "3", badgesTrusted: true, outlookRunning: true),
                               now: OutlookSamples.now)
        }
    }
}

fileprivate struct OutlookLiveTile: View {
    let ctx: WidgetContext
    @ObservedObject var cal = CalendarModel.shared
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var running = RunningApps.shared

    var body: some View {
        let path = OutlookApp.path
        VisibleTimeline(.everyMinute) { t in
            OutlookTileContent(ctx: ctx,
                               s: OutlookTileState(meeting: cal.next.map(OutlookWidgetMeeting.init(event:)),
                                                   calendarAuthorized: cal.authorized,
                                                   unread: badges.badge(forPath: path),
                                                   badgesTrusted: badges.trusted,
                                                   outlookRunning: running.app(forPath: path) != nil),
                               now: t.date)
        }
    }
}

fileprivate struct OutlookTileContent: View {
    let ctx: WidgetContext
    let s: OutlookTileState
    let now: Date

    var body: some View {
        let size = ctx.size
        HStack(spacing: size * 0.1) {
            Image(nsImage: OutlookApp.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size * 0.58, height: size * 0.58)
                .overlay(alignment: .topTrailing) {
                    if let b = s.unread, !b.isEmpty {
                        WorkAIBadge(text: b, height: max(11, size * 0.27))
                            .offset(x: size * 0.03, y: -size * 0.07)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { if ctx.interactive { OutlookApp.open() } }
                .help("Open Outlook")

            VStack(alignment: .leading, spacing: size * 0.025) {
                Text(line1)
                    .font(.system(size: size * 0.18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(line2)
                    .font(.system(size: size * 0.155, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(soon ? ctx.accent : Color.secondary)
                line3
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { tapDetails() }
            .help(s.calendarAuthorized ? "Show Upcoming Meetings" : "Give DockDock Access to Calendar")
        }
        .padding(.leading, size * 0.13)
        .padding(.trailing, size * 0.08)
        .tile(width: size * 2.6, height: size, enabled: ctx.tiles)
    }

    private var soon: Bool { s.meeting?.isImminent(at: now) ?? false }

    private var line1: String {
        guard s.calendarAuthorized else { return "Outlook" }
        guard let m = s.meeting else { return "No Meetings" }
        return "\(WorkAI.time(m.start)) · \(m.title)"
    }

    private var line2: String {
        guard s.calendarAuthorized else { return "Grant Calendar Access" }
        guard let m = s.meeting else { return "Free for the rest of the day" }
        if m.isOngoing(at: now) { return "Now · until \(WorkAI.time(m.end))" }
        let mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
        if mins < 60 { return "In \(max(1, mins)) min" }
        if Calendar.current.isDate(m.start, inSameDayAs: now) {
            return mins % 60 == 0 ? "In \(mins / 60) h" : "In \(mins / 60) h \(mins % 60) min"
        }
        return Calendar.current.isDateInTomorrow(m.start) ? "Tomorrow" : m.start.formatted(.dateTime.weekday(.wide).locale(appLocale))
    }

    @ViewBuilder private var line3: some View {
        let size = ctx.size
        if let m = s.meeting, let url = m.joinURL, m.isImminent(at: now) {
            Button {
                if ctx.interactive { OutlookJoin.open(url) }
            } label: {
                HStack(spacing: size * 0.05) {
                    Image(systemName: "video.fill")
                    Text("Join")
                }
            }
            .buttonStyle(WorkAIPillStyle(tint: ctx.accent,
                                         font: .system(size: size * 0.15, weight: .semibold, design: .rounded),
                                         hPad: size * 0.12, vPad: size * 0.03))
            .help("Join “\(m.title)” (\(OutlookJoin.provider(url)))")
        } else {
            HStack(spacing: size * 0.05) {
                Image(systemName: unreadSymbol)
                Text(unreadLabel)
            }
            .font(.system(size: size * 0.145, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }

    private var unreadSymbol: String {
        if !s.badgesTrusted { return "lock" }
        if !s.outlookRunning { return "moon.zzz" }
        return s.unread == nil ? "envelope.open" : "envelope.badge"
    }

    private var unreadLabel: String {
        if !s.badgesTrusted { return "Unread: Grant Access" }
        if !s.outlookRunning { return "Outlook is closed" }
        return WorkAI.unreadText(s.unread)
    }

    private func tapDetails() {
        guard ctx.interactive else { return }
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            CalendarModel.shared.requestAccess()
        } else {
            ctx.openPopover()
        }
    }
}

struct OutlookWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var cal = CalendarModel.shared
    @ObservedObject var badges = BadgeMonitor.shared

    var body: some View {
        Button("Open Outlook") { OutlookApp.open() }
        Button("Upcoming Meetings…") { ctx.openPopover() }
        if let e = cal.next, let url = OutlookJoin.link(in: e) {
            Button("Join “\(e.title ?? "Next Meeting")”") { OutlookJoin.open(url) }
        }
        if !cal.authorized {
            Button("Grant Calendar Access…") {
                OutlookApp.calendarDenied ? OutlookApp.openCalendarPrivacy() : CalendarModel.shared.requestAccess()
            }
        }
        if !badges.trusted {
            Button("Show Unread (Requires Accessibility)…") { BadgeMonitor.shared.requestAccess() }
        }
    }
}

struct OutlookWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        // Snapshot runs show the sample week, so pictures never contain real meetings.
        if ctx.interactive && !AppDelegate.isToolRun {
            OutlookAgendaLive(ctx: ctx)
        } else {
            OutlookAgendaContent(ctx: ctx, meetings: OutlookSamples.week, authorized: true, denied: false,
                                 unread: "3", now: OutlookSamples.now)
        }
    }
}

fileprivate struct OutlookAgendaLive: View {
    let ctx: WidgetContext
    @ObservedObject var agenda = OutlookWidgetAgenda.shared
    @ObservedObject var cal = CalendarModel.shared
    @ObservedObject var badges = BadgeMonitor.shared

    var body: some View {
        VisibleTimeline(.everyMinute) { t in
            OutlookAgendaContent(ctx: ctx, meetings: agenda.upcoming.filter { $0.end > t.date },
                                 authorized: cal.authorized, denied: OutlookApp.calendarDenied,
                                 unread: badges.badge(forPath: OutlookApp.path), now: t.date)
        }
        .onAppear { agenda.reload() }
        .onChange(of: cal.authorized) { _, _ in agenda.reload() }
    }
}

fileprivate struct OutlookAgendaContent: View {
    let ctx: WidgetContext
    let meetings: [OutlookWidgetMeeting]
    let authorized: Bool
    let denied: Bool
    let unread: String?
    let now: Date

    // Fixed heights, so the list knows its height before it is drawn and only scrolls when it has to.
    private static let rowHeight: CGFloat = 44
    private static let allDayHeight: CGFloat = 28
    private static let headerHeight: CGFloat = 18
    private static let rowSpacing: CGFloat = 6
    private static let daySpacing: CGFloat = 12
    /// About six meetings and their day headers; longer lists scroll.
    private static let maxListHeight: CGFloat = 340

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            if !authorized {
                accessNotice
            } else if meetings.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(ctx.accent)
                    Text("No meetings in the next \(OutlookWidgetAgenda.days) days").font(.system(size: 13, weight: .semibold))
                    Text("Don’t see your Outlook meetings? Add your work account in the Calendar app.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else {
                agenda
            }
            Divider()
            HStack(spacing: 8) {
                Button {
                    OutlookApp.open()
                    ctx.closePopover()
                } label: {
                    Label("Open Outlook", systemImage: "envelope")
                }
                .buttonStyle(WorkAIPillStyle(tint: ctx.accent))
                Button {
                    OutlookApp.openCalendarApp()
                    ctx.closePopover()
                } label: {
                    Label("Calendar", systemImage: "calendar")
                }
                .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: false))
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: OutlookApp.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Upcoming Meetings").font(.headline)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            let has = unread != nil
            Label(WorkAI.unreadText(unread), systemImage: has ? "envelope.badge.fill" : "envelope.open")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(has ? WorkAI.red : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill((has ? WorkAI.red : Color.primary).opacity(has ? 0.12 : 0.06)))
        }
    }

    private var subtitle: String {
        let n = meetings.filter { !$0.canceled }.count
        let days = "next \(OutlookWidgetAgenda.days) days"
        guard authorized, n > 0 else { return "The " + days }
        return n == 1 ? "1 in the \(days)" : "\(n) in the \(days)"
    }

    private var accessNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No Calendar Access", systemImage: "calendar.badge.exclamationmark")
                .font(.system(size: 13, weight: .semibold))
            Text("DockDock reads your meetings from the Calendar app. Add your Outlook/Exchange account under System Settings › Internet Accounts, and give DockDock access to Calendar.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(denied ? "Open System Settings" : "Grant Access") {
                guard ctx.interactive else { return }
                denied ? OutlookApp.openCalendarPrivacy() : CalendarModel.shared.requestAccess()
            }
            .buttonStyle(WorkAIPillStyle(tint: ctx.accent))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Agenda list

    @ViewBuilder private var agenda: some View {
        let days = OutlookWidgetAgenda.byDay(meetings, now: now)
        let height = Self.height(of: days)
        if height <= Self.maxListHeight {
            list(days)
        } else if AppDelegate.isToolRun {
            // ImageRenderer can't draw a ScrollView (it's AppKit underneath): show the top of the list instead.
            list(days).frame(height: Self.maxListHeight, alignment: .top).clipped()
        } else {
            ScrollView(.vertical) { list(days) }
                .frame(height: Self.maxListHeight)
        }
    }

    private static func height(of days: [(day: Date, meetings: [OutlookWidgetMeeting])]) -> CGFloat {
        let perDay = days.map { d in
            headerHeight + rowSpacing * CGFloat(d.meetings.count)
                + d.meetings.reduce(0) { $0 + ($1.isAllDay ? allDayHeight : rowHeight) }
        }
        return perDay.reduce(0, +) + daySpacing * CGFloat(max(0, days.count - 1))
    }

    private func list(_ days: [(day: Date, meetings: [OutlookWidgetMeeting])]) -> some View {
        VStack(alignment: .leading, spacing: Self.daySpacing) {
            ForEach(days, id: \.day) { d in
                VStack(alignment: .leading, spacing: Self.rowSpacing) {
                    dayHeader(d.day)
                    ForEach(d.meetings) { m in
                        if m.isAllDay { allDayRow(m) } else { row(m, today: Calendar.current.isDate(d.day, inSameDayAs: now)) }
                    }
                }
            }
        }
    }

    private func dayHeader(_ day: Date) -> some View {
        let cal = Calendar.current
        let name: String
        let date: String
        if cal.isDate(day, inSameDayAs: now) {
            name = "Today"; date = day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(appLocale))
        } else if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(day, inSameDayAs: t) {
            name = "Tomorrow"; date = day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(appLocale))
        } else {
            name = day.formatted(.dateTime.weekday(.wide).locale(appLocale))
            date = day.formatted(.dateTime.day().month(.abbreviated).locale(appLocale))
        }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(.system(size: 12, weight: .bold, design: .rounded))
            Text(date).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.horizontal, 2)
        .frame(height: Self.headerHeight)
    }

    private func allDayRow(_ m: OutlookWidgetMeeting) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(m.color)
                .frame(width: 4, height: 16)
            Text("All day")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
            Text(m.listTitle)
                .font(.system(size: 12, weight: .medium))
                .strikethrough(m.canceled)
            Spacer(minLength: 4)
            if let until = allDayUntil(m) {
                Text(until).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .opacity(m.canceled ? 0.55 : 1)
        .padding(.horizontal, 8)
        .frame(height: Self.allDayHeight)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(m.color.opacity(0.12)))
    }

    /// "Until Fri" for an all-day event that runs past the day it's listed under.
    private func allDayUntil(_ m: OutlookWidgetMeeting) -> String? {
        let cal = Calendar.current
        let lastDay = m.end.addingTimeInterval(-1)
        let listedOn = max(cal.startOfDay(for: m.start), cal.startOfDay(for: now))
        guard !cal.isDate(lastDay, inSameDayAs: listedOn), lastDay > listedOn else { return nil }
        return "Until " + lastDay.formatted(.dateTime.weekday(.abbreviated).locale(appLocale))
    }

    private func row(_ m: OutlookWidgetMeeting, today: Bool) -> some View {
        let ongoing = !m.canceled && m.isOngoing(at: now)
        let imminent = !m.canceled && m.isImminent(at: now)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(m.color)
                .frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(WorkAI.time(m.start)).font(.system(size: 12, weight: .semibold, design: .rounded))
                Text(WorkAI.time(m.end)).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .frame(width: 42, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.listTitle).font(.system(size: 13, weight: .semibold)).strikethrough(m.canceled).lineLimit(1)
                Text(subtitle(m, ongoing: ongoing, today: today))
                    .font(.system(size: 11, weight: imminent ? .medium : .regular))
                    .foregroundStyle(imminent ? ctx.accent : Color.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            // Join only makes sense today; later meetings show where they happen in the subtitle instead.
            if today, !m.canceled, let url = m.joinURL {
                Button {
                    guard ctx.interactive else { return }
                    OutlookJoin.open(url)
                    ctx.closePopover()
                } label: {
                    Label("Join", systemImage: "video.fill")
                }
                .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: imminent,
                                             font: .system(size: 11, weight: .semibold, design: .rounded), hPad: 9, vPad: 4))
                .help("Join via \(OutlookJoin.provider(url))")
            }
        }
        .opacity(m.canceled ? 0.55 : 1)
        .frame(height: 32)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(ongoing ? ctx.accent.opacity(0.12) : Color.primary.opacity(0.04)))
    }

    private func subtitle(_ m: OutlookWidgetMeeting, ongoing: Bool, today: Bool) -> String {
        if m.canceled { return "Canceled" }
        var parts: [String] = []
        if ongoing {
            parts.append("In progress")
        } else if today {
            let mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
            if mins < 60 { parts.append("In \(max(1, mins)) min") }
        }
        if let loc = m.location { parts.append(loc) } else if let u = m.joinURL { parts.append(OutlookJoin.provider(u)) }
        return parts.isEmpty ? Self.duration(m) : parts.joined(separator: " · ")
    }

    private static func duration(_ m: OutlookWidgetMeeting) -> String {
        let mins = Int(m.end.timeIntervalSince(m.start) / 60)
        if mins < 60 { return "\(mins) min" }
        return mins % 60 == 0 ? "\(mins / 60) h" : "\(mins / 60) h \(mins % 60) min"
    }
}

// MARK: - 2. AI Agents

final class AIAgentsWidgetModel: ObservableObject {
    static let shared = AIAgentsWidgetModel()
    /// Widget instances currently in "Edit" mode (keyed by item id).
    @Published var editing: Set<UUID> = []

    static let defaultPaths = [
        "/Applications/ChatGPT.app",
        "/Applications/Claude.app",
        "/Applications/Perplexity.app",
    ]

    static func defaults() -> [String] { defaultPaths.filter { FileManager.default.fileExists(atPath: $0) } }

    /// Configured paths (JSON array in config "apps"); falls back to the default AI apps.
    static func paths(_ ctx: WidgetContext) -> [String] { paths(config: ctx.config) }

    /// The same list straight from an item's config, for code that has no widget context (the Dock's
    /// running-apps section treats these apps as kept in the Dock).
    static func paths(config: [String: String]?) -> [String] {
        if let s = config?["apps"], let d = s.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: d) {
            return list
        }
        return defaults()
    }

    /// Paths that still exist on disk (deleted apps are skipped, but kept in the config).
    static func visiblePaths(_ ctx: WidgetContext) -> [String] {
        var seen = Set<String>()
        return paths(ctx).filter { FileManager.default.fileExists(atPath: $0) && seen.insert($0).inserted }
    }

    static func save(_ paths: [String], _ ctx: WidgetContext) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? enc.encode(paths), let s = String(data: data, encoding: .utf8) else { return }
        ctx.setConfig("apps", s)
    }

    static func remove(_ path: String, _ ctx: WidgetContext) {
        save(paths(ctx).filter { $0 != path }, ctx)
    }

    static func resetToDefaults(_ ctx: WidgetContext) { ctx.setConfig("apps", nil) }

    static func addApps(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        let current = paths(ctx)
        ctx.closePopover()
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.title = "Add App"
            panel.message = "Choose one or more apps to add to the AI group."
            panel.prompt = "Add"
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.treatsFilePackagesAsDirectories = false
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            guard panel.runModal() == .OK else { return }
            var list = current
            for u in panel.urls {
                let p = u.standardizedFileURL.path
                if p.hasSuffix(".app"), !list.contains(p) { list.append(p) }
            }
            if list != current { save(list, ctx) }
        }
    }
}

struct AIAgentsWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            AIAgentsLiveTile(ctx: ctx)
        } else {
            let paths = AIAgentsWidgetModel.defaults()
            AIAgentsTileContent(ctx: ctx, paths: paths, running: Set(paths.prefix(2).suffix(1)), anyBadge: false)
        }
    }
}

fileprivate struct AIAgentsLiveTile: View {
    let ctx: WidgetContext
    @ObservedObject var running = RunningApps.shared
    @ObservedObject var badges = BadgeMonitor.shared

    var body: some View {
        let paths = AIAgentsWidgetModel.visiblePaths(ctx)
        AIAgentsTileContent(ctx: ctx, paths: paths,
                            running: Set(paths.filter { running.app(forPath: $0) != nil }),
                            anyBadge: paths.contains { badges.badge(forPath: $0) != nil })
    }
}

fileprivate struct AIAgentsTileContent: View {
    let ctx: WidgetContext
    let paths: [String]
    let running: Set<String>
    let anyBadge: Bool

    var body: some View {
        let size = ctx.size
        Group {
            if paths.isEmpty {
                Image(systemName: "plus.square.dashed")
                    .font(.system(size: size * 0.38, weight: .regular))
                    .foregroundStyle(.secondary)
            } else {
                let gap = size * 0.05
                VStack(spacing: gap) {
                    HStack(spacing: gap) { cell(0); cell(1) }
                    HStack(spacing: gap) { cell(2); cell(3) }
                }
            }
        }
        .tile(width: size, height: size, enabled: ctx.tiles)
        .overlay(alignment: .topTrailing) {
            if anyBadge {
                Circle()
                    .fill(WorkAI.red)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
                    .frame(width: size * 0.2, height: size * 0.2)
                    .offset(x: size * 0.05, y: -size * 0.05)
                    .allowsHitTesting(false)
            }
        }
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(paths.isEmpty ? "AI Agents – Add Apps" : paths.map(WorkAI.appName).joined(separator: ", "))
    }

    @ViewBuilder private func cell(_ i: Int) -> some View {
        let size = ctx.size
        let side = size * 0.36
        if i < paths.count {
            let p = paths[i]
            Image(nsImage: IconCache.icon(forPath: p))
                .resizable()
                .interpolation(.high)
                .frame(width: side, height: side)
                .overlay(alignment: .bottomTrailing) {
                    if running.contains(p) {
                        Circle()
                            .fill(ctx.accent)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: max(0.75, size * 0.018)))
                            .frame(width: size * 0.11, height: size * 0.11)
                            .offset(x: size * 0.015, y: size * 0.015)
                    }
                }
        } else {
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: side * 0.86, height: side * 0.86)
                .frame(width: side, height: side)
        }
    }
}

struct AIAgentsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let paths = AIAgentsWidgetModel.visiblePaths(ctx)
        ForEach(paths, id: \.self) { p in
            Button(WorkAI.appName(p)) { WorkAI.launch(p) }
        }
        if !paths.isEmpty { Divider() }
        Button("Add App…") { AIAgentsWidgetModel.addApps(ctx) }
        Button("Reset to Default") { AIAgentsWidgetModel.resetToDefaults(ctx) }
    }
}

struct AIAgentsWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            AIAgentsPopoverLive(ctx: ctx)
        } else {
            let paths = AIAgentsWidgetModel.defaults()
            AIAgentsPopoverContent(ctx: ctx, paths: paths,
                                   running: Set(paths.prefix(2).suffix(1) + paths.suffix(1)),
                                   badges: paths.first.map { [$0: "2"] } ?? [:],
                                   editing: false)
        }
    }
}

fileprivate struct AIAgentsPopoverLive: View {
    let ctx: WidgetContext
    @ObservedObject var model = AIAgentsWidgetModel.shared
    @ObservedObject var running = RunningApps.shared
    @ObservedObject var monitor = BadgeMonitor.shared

    var body: some View {
        let paths = AIAgentsWidgetModel.visiblePaths(ctx)
        var badges: [String: String] = [:]
        for p in paths { if let b = monitor.badge(forPath: p) { badges[p] = b } }
        return AIAgentsPopoverContent(ctx: ctx, paths: paths,
                                      running: Set(paths.filter { running.app(forPath: $0) != nil }),
                                      badges: badges,
                                      editing: model.editing.contains(ctx.item.id))
            .onDisappear { model.editing.remove(ctx.item.id) }
    }
}

fileprivate struct AIAgentsPopoverContent: View {
    let ctx: WidgetContext
    let paths: [String]
    let running: Set<String>
    let badges: [String: String]
    let editing: Bool

    private let columns = 4
    private let cellWidth: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Agents").font(.headline)
                    Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if !paths.isEmpty {
                    Button(editing ? "Done" : "Edit") { toggleEditing() }
                        .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: editing,
                                                     font: .system(size: 11, weight: .semibold, design: .rounded), hPad: 9, vPad: 3))
                }
            }

            if paths.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("No apps in the group").font(.system(size: 13, weight: .semibold))
                    Text("Add the AI apps you want together in one place in the Dock.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else {
                let rows = stride(from: 0, to: paths.count, by: columns).map { Array(paths[$0..<min($0 + columns, paths.count)]) }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows.indices, id: \.self) { r in
                        HStack(spacing: 6) {
                            ForEach(rows[r], id: \.self) { p in cell(p) }
                        }
                    }
                }
            }

            Divider()
            HStack {
                Button { AIAgentsWidgetModel.addApps(ctx) } label: {
                    Label("Add App…", systemImage: "plus")
                }
                .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: false))
                Spacer()
                if editing {
                    Button("Default List") { if ctx.interactive { AIAgentsWidgetModel.resetToDefaults(ctx) } }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Click to open").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(width: CGFloat(columns) * cellWidth + CGFloat(columns - 1) * 6 + 28)
    }

    private var statusText: String {
        let n = running.count
        let apps = paths.count == 1 ? "1 app" : "\(paths.count) apps"
        return n == 0 ? apps : "\(apps) · \(n) running"
    }

    private func toggleEditing() {
        guard ctx.interactive else { return }
        let m = AIAgentsWidgetModel.shared
        if m.editing.contains(ctx.item.id) { m.editing.remove(ctx.item.id) } else { m.editing.insert(ctx.item.id) }
    }

    private func cell(_ p: String) -> some View {
        let name = WorkAI.appName(p)
        let isRunning = running.contains(p)
        return ZStack(alignment: .topLeading) {
            Button {
                guard ctx.interactive, !editing else { return }
                WorkAI.launch(p)
                ctx.closePopover()
            } label: {
                VStack(spacing: 3) {
                    Image(nsImage: IconCache.icon(forPath: p))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 46, height: 46)
                        .overlay(alignment: .topTrailing) {
                            if let b = badges[p] { WorkAIBadge(text: b, height: 17).offset(x: 6, y: -4) }
                        }
                        .opacity(editing ? 0.75 : 1)
                    Circle()
                        .fill(isRunning ? Color.primary.opacity(0.7) : Color.clear)
                        .frame(width: 4, height: 4)
                    Text(name)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(width: cellWidth)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(isRunning ? "\(name) is running – click to show" : "Open \(name)")
            .contextMenu {
                Button(isRunning ? "Show" : "Open") { WorkAI.launch(p); ctx.closePopover() }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
                if isRunning {
                    Divider()
                    // The popover stays open, so several apps can be quit in a row.
                    Button("Quit") { RunningApps.shared.app(forPath: p)?.terminate() }
                }
                Divider()
                Button("Remove from Group") { AIAgentsWidgetModel.remove(p, ctx) }
            }

            if editing {
                Button {
                    AIAgentsWidgetModel.remove(p, ctx)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, WorkAI.red)
                }
                .buttonStyle(.plain)
                .offset(x: -4, y: -4)
                .help("Remove \(name) from group")
            }
        }
    }
}

// MARK: - 3. Ask AI

enum AskAIService: String, CaseIterable, Identifiable {
    case claude, chatgpt, grok, perplexity
    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .grok: return "Grok"
        case .perplexity: return "Perplexity"
        }
    }

    private var queryBase: String {
        switch self {
        case .claude: return "https://claude.ai/new?q="
        case .chatgpt: return "https://chatgpt.com/?q="
        case .grok: return "https://grok.com/?q="
        case .perplexity: return "https://www.perplexity.ai/search?q="
        }
    }

    private var home: String {
        switch self {
        case .claude: return "https://claude.ai/new"
        case .chatgpt: return "https://chatgpt.com/"
        case .grok: return "https://grok.com/"
        case .perplexity: return "https://www.perplexity.ai/"
        }
    }

    private static let allowed: CharacterSet = {
        var c = CharacterSet.urlQueryAllowed
        c.remove(charactersIn: "&+=?")
        return c
    }()

    /// The service URL with the prompt pre-filled (or the service's start page for an empty prompt).
    func url(for prompt: String) -> URL? {
        var text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return URL(string: home) }
        // Browsers and servers refuse very long addresses (a pasted document would just open an error page):
        // the prompt is cut to what fits in about 8,000 characters of URL.
        while true {
            guard let q = text.addingPercentEncoding(withAllowedCharacters: AskAIService.allowed) else { return nil }
            if queryBase.count + q.count <= AskAIService.maxURLLength || text.count <= 1 { return URL(string: queryBase + q) }
            text = String(text.prefix(max(1, text.count * 3 / 4)))
        }
    }

    static let maxURLLength = 8000
}

final class AskAIWidgetModel: ObservableObject {
    static let shared = AskAIWidgetModel()
    /// Draft prompt per widget instance.
    @Published var drafts: [UUID: String] = [:]

    static func service(_ ctx: WidgetContext) -> AskAIService {
        AskAIService(rawValue: ctx.config["service"] ?? "") ?? .claude
    }

    /// Only ever called from a user click / ⌘↩.
    static func send(_ text: String, to s: AskAIService, ctx: WidgetContext) {
        guard ctx.interactive, let url = s.url(for: text) else { return }
        if ctx.config["service"] != s.rawValue { ctx.setConfig("service", s.rawValue) }
        NSWorkspace.shared.open(url)
        ctx.closePopover()
    }

    static func clipboardText() -> String? {
        let pb = NSPasteboard.general
        let types = pb.types ?? []
        // Respect password managers' "concealed" marker.
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) { return nil }
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    /// Call from `WidgetRegistry.didRemove` to drop the instance's draft.
    func forget(_ id: UUID) { drafts[id] = nil }

    func pasteClipboard(into id: UUID) {
        guard let s = AskAIWidgetModel.clipboardText() else { NSSound.beep(); return }
        let cur = drafts[id] ?? ""
        if cur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            drafts[id] = s
        } else {
            drafts[id] = cur + (cur.hasSuffix("\n") ? "\n" : "\n\n") + s
        }
    }
}

struct AskAIWidget: View {
    let ctx: WidgetContext
    var body: some View {
        let size = ctx.size
        let service = AskAIWidgetModel.service(ctx)
        VStack(spacing: size * 0.02) {
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.34, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(ctx.accent)
            Text(service.title)
                .font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .tile(width: size, height: size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("Ask AI (\(service.title))")
    }
}

struct AskAIWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let current = AskAIWidgetModel.service(ctx)
        Button("Ask AI…") { ctx.openPopover() }
        Menu("Send Clipboard To") {
            ForEach(AskAIService.allCases) { s in
                Button(s.title) {
                    if let text = AskAIWidgetModel.clipboardText() { AskAIWidgetModel.send(text, to: s, ctx: ctx) } else { NSSound.beep() }
                }
            }
        }
        Menu("Default for ⌘↩") {
            ForEach(AskAIService.allCases) { s in
                Button((s == current ? "✓ " : "") + s.title) { ctx.setConfig("service", s.rawValue) }
            }
        }
    }
}

struct AskAIWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AskAIWidgetModel.shared

    private static let sample = "Write a short reply to Kari’s email about the project plan, friendly and to the point."

    var body: some View {
        let id = ctx.item.id
        let text = Binding<String>(get: { model.drafts[id] ?? "" }, set: { model.drafts[id] = $0 })
        let current = AskAIWidgetModel.service(ctx)
        let value = ctx.interactive ? text.wrappedValue : AskAIWidgetPopover.sample
        let long = (current.url(for: value)?.absoluteString.count ?? 0) > 7000

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(ctx.accent)
                Text("Ask AI").font(.headline)
                Spacer()
                if !value.isEmpty {
                    Text("\(value.count) characters")
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(long ? Color.orange : Color.secondary)
                }
            }

            ZStack(alignment: .topLeading) {
                if ctx.interactive {
                    TextEditor(text: text)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                } else {
                    Text(value)
                        .font(.system(size: 13))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                }
                if value.isEmpty {
                    Text("Type or paste a question …")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 120, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))

            HStack(spacing: 8) {
                Button {
                    if ctx.interactive { model.pasteClipboard(into: id) }
                } label: {
                    Label("Paste Clipboard", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: false,
                                             font: .system(size: 11, weight: .semibold, design: .rounded), hPad: 9, vPad: 4))
                if !value.isEmpty {
                    Button {
                        if ctx.interactive { model.drafts[id] = nil }
                    } label: {
                        Label("Clear", systemImage: "xmark")
                    }
                    .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: false,
                                                 font: .system(size: 11, weight: .semibold, design: .rounded), hPad: 9, vPad: 4))
                }
                Spacer()
            }

            HStack(spacing: 6) {
                ForEach(AskAIService.allCases) { s in
                    Button {
                        AskAIWidgetModel.send(text.wrappedValue, to: s, ctx: ctx)
                    } label: {
                        Text(s.title).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(WorkAIPillStyle(tint: ctx.accent, prominent: s == current,
                                                 font: .system(size: 12, weight: .semibold, design: .rounded), hPad: 4, vPad: 6))
                    .keyboardShortcut(s == current ? KeyboardShortcut(.return, modifiers: .command) : nil)
                    .help(s == current ? "Send to \(s.title) (⌘↩)" : "Send to \(s.title)")
                }
            }

            Text(long ? "Long text – the service may truncate it. ⌘↩ sends to \(current.title)."
                      : "⌘↩ sends to \(current.title). Nothing is sent until you click.")
                .font(.system(size: 11))
                .foregroundStyle(long ? Color.orange : Color.secondary)
        }
        .padding(14)
        .frame(width: 360)
        .onAppear { if ctx.interactive { AskAIFocus.focusTextEditor() } }
    }
}

/// Puts the cursor in the popover's text editor when it opens (no @FocusState available).
fileprivate enum AskAIFocus {
    static func focusTextEditor() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            for w in NSApp.windows where w.isVisible && String(describing: type(of: w)).contains("Popover") {
                if let tv = findTextView(in: w.contentView), tv.isEditable {
                    w.makeKey()
                    w.makeFirstResponder(tv)
                    tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                    return
                }
            }
        }
    }

    private static func findTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let tv = view as? NSTextView { return tv }
        for sub in view.subviews { if let tv = findTextView(in: sub) { return tv } }
        return nil
    }
}
