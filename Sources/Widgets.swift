import AppKit
import EventKit
import SwiftUI

extension View {
    /// A widget's frame and card background; Size, Style, inner padding and corner radius come from the environment
    /// (see WidgetCustomise.swift).
    func tile(width: CGFloat, height: CGFloat, enabled: Bool) -> some View {
        modifier(WidgetTileFrame(width: width, height: height, enabled: enabled))
    }
}

func openApp(_ path: String) {
    guard FileManager.default.fileExists(atPath: path) else { return }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
}

@discardableResult
func runAppleScript(_ source: String) -> NSAppleEventDescriptor? {
    runAppleScriptChecked(source).result
}

/// Like `runAppleScript`, plus the AppleScript error number (-1743: the user hasn't allowed DockDock to control that app).
func runAppleScriptChecked(_ source: String) -> (result: NSAppleEventDescriptor?, error: Int?) {
    var err: NSDictionary?
    let r = NSAppleScript(source: source)?.executeAndReturnError(&err)
    if let err { return (nil, (err[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? -1) }
    return (r, nil)
}

/// Tells the user why a click did nothing, with a way to fix it, instead of failing silently.
func offerAutomationSettings(app: String, for what: String) {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "Allow DockDock to control \(app)"
    a.informativeText = "\(what) needs permission in System Settings › Privacy & Security › Automation."
    a.addButton(withTitle: "Open Settings…")
    a.addButton(withTitle: "Not Now")
    if a.runModal() == .alertFirstButtonReturn, let u = URL(string: AutomationAccess.privacyURL) { NSWorkspace.shared.open(u) }
}

func promptText(_ title: String, message: String, value: String) -> String? {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = title
    a.informativeText = message
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.stringValue = value
    a.accessoryView = field
    a.addButton(withTitle: "OK")
    a.addButton(withTitle: "Cancel")
    a.window.initialFirstResponder = field
    guard a.runModal() == .alertFirstButtonReturn else { return nil }
    let v = field.stringValue.trimmingCharacters(in: .whitespaces)
    return v.isEmpty ? nil : v
}

// MARK: - Tile in the dock (adds menu, label, popovers)

struct WidgetTile: View {
    let item: DockItem
    let scale: CGFloat
    let hovered: Bool
    @ObservedObject var state: DockState
    let settings: DockEnv
    /// Tile size (nil = the dock's icon size); smaller for very wide widgets in a vertical dock.
    var tile: CGFloat? = nil
    /// Lift effect (only the Trash, the one widget that magnifies, gets a non-zero value).
    var lift: CGFloat = 0

    private var size: CGFloat { tile ?? state.geo.size }

    var body: some View {
        let kind = item.widget ?? .clock
        let pid = "widget-" + item.id.uuidString
        let close = { if state.openPopover == pid { state.openPopover = nil } }
        let cid = "customise-" + item.id.uuidString
        let g = state.geo
        // Cards follow the bar's corners (concentric with the bar's rounding, inset by its padding) and get some air inside.
        let barRadius = min(g.barThickness * settings.theme.cornerRadius, g.barThickness / 2)
        let corner = min(size * 0.32, max(size * 0.2, barRadius - g.pad))
        WidgetContent(item: item, size: size, scale: scale, theme: settings.theme, interactive: true,
                      openPopover: { state.togglePopover(pid) }, closePopover: close,
                      reflection: (settings.edge.side, state.geo.pad))
            .widgetCard(inset: (size * settings.dock.widgetSpacing.cardInset).rounded(), corner: corner)
            .environment(\.wmHovered, hovered)
            .offset(settings.edge.awayOffset(lift))
            // A custom label (set in the visual editor) shows for every widget, even ones that display text.
            .hoverLabel(item.customLabel ?? label(kind), show: hovered && settings.showLabels && state.draggingID == nil && state.openPopover != pid
                        && (item.customLabel != nil || (item.widgetTitleOverride ?? WidgetCustomiseView.defaultShowsTitle(kind))),
                        edge: settings.edge, lift: lift)
            .livePopover(isPresented: state.popoverBinding(pid), arrowEdge: settings.edge.away) {
                if kind == .clipboard {
                    ClipboardPopover(close: { state.openPopover = nil })
                } else if kind.spec?.hasPopover == true {
                    WidgetRegistry.popover(kind.rawValue, ctx: ctx(close: close))
                }
            }
            .livePopover(isPresented: state.popoverBinding(cid), arrowEdge: settings.edge.away) {
                WidgetCustomiseView(itemID: item.id, accent: (item.tint ?? settings.theme.accent).color,
                                    themeTiles: settings.theme.tileBackgrounds)
            }
            .liveContextMenu {
                Text(kind.title)
                Button("Customise…") { state.openPopover = cid }
                Divider()
                if WidgetRegistry.hasMenu(kind.rawValue) {
                    WidgetRegistry.menu(kind.rawValue, ctx: ctx(close: close))
                    Divider()
                } else {
                    extraMenu(kind)
                }
                Button("Remove from Dock") { withAnimation(.spring(duration: 0.3)) { Store.shared.remove(item.id) } }
                DockSubmenu(dockID: state.dockID, show: settings.global.appMenuHas(.dockMenu))
            }
    }

    private func ctx(close: @escaping () -> Void) -> WidgetContext {
        let pid = "widget-" + item.id.uuidString
        return WidgetContext(item: item, size: size, tiles: settings.theme.tileBackgrounds,
                             accent: (item.tint ?? settings.theme.accent).color, interactive: true,
                             openPopover: { [state] in if state.openPopover != pid { state.togglePopover(pid) } }, closePopover: close)
    }

    private func label(_ k: WidgetKind) -> String {
        switch k {
        case .volume: return "Volume – click to mute, scroll to adjust"
        case .water: return "Click when you have drunk a glass"
        default: return k.title
        }
    }

    @ViewBuilder private func extraMenu(_ kind: WidgetKind) -> some View {
        switch kind {
        case .pomodoro:
            let p = Pomodoro.shared
            Button(p.running ? "Pause" : "Start") { p.toggle() }
            Button("Reset") { p.reset() }
            Menu("Duration") {
                ForEach([5.0, 15, 25, 45, 50, 90], id: \.self) { m in
                    Button("\(Int(m)) min") { p.reset(minutes: m) }
                }
            }
            Divider()
        case .analogClock:
            // Without the second hand the clock redraws once a minute instead of once a second.
            let on = item.config?["seconds"] != "0"
            Button { Store.shared.updateItem(item.id) { var c = $0.config ?? [:]; c["seconds"] = on ? "0" : nil; $0.config = c.isEmpty ? nil : c } } label: {
                if on { Label("Show Second Hand", systemImage: "checkmark") } else { Text("Show Second Hand") }
            }
            Divider()
        case .stopwatch:
            Button("Reset") { StopwatchModel.shared.reset() }
            Divider()
        case .water:
            Button("Undo One Glass") { WaterModel.shared.add(-1) }
            Button("Reset Today") { WaterModel.shared.reset() }
            Menu("Daily Goal") {
                ForEach([4, 6, 8, 10, 12], id: \.self) { n in Button("\(n) glasses") { WaterModel.shared.goal = n } }
            }
            Divider()
        case .worldClock:
            Menu("Choose City") {
                ForEach(WorldClockWidget.cities, id: \.1) { city, tz in
                    Button(city) { Store.shared.updateItem(item.id) { $0.config = ["tz": tz, "city": city] } }
                }
            }
            Divider()
        case .weather:
            Button("Change City…") {
                let cur = item.config?["city"] ?? "Oslo"
                if let city = promptText("Which city?", message: "Weather is fetched from Open-Meteo.", value: cur) {
                    Store.shared.updateItem(item.id) { $0.config = ["city": city] }
                }
            }
            Button("Refresh") { WeatherModel.shared.refresh(city: item.config?["city"] ?? "Oslo", force: true) }
            Divider()
        case .volume:
            ForEach([0, 25, 50, 75, 100], id: \.self) { v in
                Button("\(v) %") { VolumeModel.shared.set(Double(v) / 100) }
            }
            Divider()
        case .clipboard:
            Button("Clear History") { ClipboardModel.shared.items.removeAll() }
            Divider()
        case .nextEvent:
            if let url = CalendarModel.shared.nextLink {
                Button("Join \(MeetingLink.service(url) ?? "Meeting")") { MeetingLink.open(url) }
            }
            Button("Open Calendar") { openApp("/System/Applications/Calendar.app") }
            Divider()
        case .trash:
            Button("Open Trash") { TrashWidget.openTrash() }
            Button("Empty Trash…") { TrashWidget.confirmEmpty() }
            Divider()
        case .stats:
            Button("Open Activity Monitor") { openApp("/System/Applications/Utilities/Activity Monitor.app") }
            Divider()
        case .nowPlaying:
            let m = NowPlayingModel.shared
            if let t = m.track {
                Button(t.playing ? "Pause" : "Play") { m.send("playpause") }
                Button("Next Track") { m.send("next track") }
                Button("Previous Track") { m.send("previous track") }
                Button("Open \(t.player.title)") { m.openPlayer() }
            } else {
                Button("Open Music") { m.openPlayer() }
            }
            Divider()
        default:
            EmptyView()
        }
    }
}

/// Pure widget rendering, used both in the dock and in the gallery previews.
struct WidgetContent: View {
    let item: DockItem
    let size: CGFloat
    var scale: CGFloat = 1
    let theme: Theme
    var interactive = true
    var openPopover: () -> Void = {}
    var closePopover: () -> Void = {}
    /// Icon-like widgets (the Trash) mirror the theme's icon reflection: towards this screen edge, this long.
    var reflection: (side: Edge, length: CGFloat)? = nil

    var body: some View {
        let tiles = theme.tileBackgrounds
        // An item's own colour (`config["tint"]`) replaces the theme accent for that widget.
        let accent = (item.tint ?? theme.accent).color
        Group {
            switch item.widget ?? .clock {
            case .clock: ClockWidget(size: size, tiles: tiles)
            case .analogClock: AnalogClockWidget(size: size, accent: accent, seconds: item.config?["seconds"] != "0")
            case .worldClock: WorldClockWidget(size: size, tiles: tiles, tz: item.config?["tz"] ?? "America/New_York",
                                               city: item.config?["city"] ?? "New York")
            case .date: DateWidget(size: size)
            case .nextEvent: NextEventWidget(size: size, tiles: tiles, accent: accent, interactive: interactive)
            case .weather: WeatherWidget(size: size, tiles: tiles, city: item.config?["city"] ?? "Oslo", interactive: interactive)
            case .battery: BatteryWidget(size: size, tiles: tiles)
            case .stats: StatsWidget(size: size, tiles: tiles, accent: accent)
            case .pomodoro: PomodoroWidget(size: size, tiles: tiles, accent: accent)
            case .stopwatch: StopwatchWidget(size: size, tiles: tiles, accent: accent)
            case .water: WaterWidget(size: size, tiles: tiles)
            case .volume: VolumeWidget(size: size, tiles: tiles, accent: accent, interactive: interactive)
            case .darkMode: DarkModeWidget(size: size, tiles: tiles)
            case .screenshot: SymbolWidget(size: size, tiles: tiles, symbol: "camera.viewfinder") {
                openApp("/System/Applications/Utilities/Screenshot.app")
            }
            case .clipboard: ClipboardTile(size: size, tiles: tiles, interactive: interactive, action: openPopover)
            case .nowPlaying: NowPlayingWidget(size: size, tiles: tiles, accent: accent, interactive: interactive)
            case .trash:
                TrashWidget(size: size * scale, theme: theme, style: item.iconStyle)
                    .iconReflection(theme.iconReflection && reflection != nil, side: reflection?.side ?? .bottom,
                                    length: reflection?.length ?? 0)
            default:
                WidgetRegistry.view(item.widget?.rawValue ?? "", ctx: WidgetContext(
                    item: item, size: size, tiles: tiles, accent: accent, interactive: interactive,
                    openPopover: openPopover, closePopover: closePopover))
            }
        }
        .allowsHitTesting(interactive)
        .widgetOptions(item)
        .modifier(WidgetAccessibilityFallback(kind: item.widget ?? .clock, label: item.customLabel))
        .environment(\.wmInteractive, interactive)
    }
}

/// Widgets that describe themselves (label and value) say so here; every other widget becomes a group named after
/// its title, whose texts VoiceOver can step into ("To-Do List" › "3 open").
private struct WidgetAccessibilityFallback: ViewModifier {
    let kind: WidgetKind
    let label: String?
    static let selfDescribing: Set<WidgetKind> = [.clock, .analogClock, .worldClock, .date, .nextEvent, .weather, .battery, .stats,
                                                  .pomodoro, .stopwatch, .water, .volume, .darkMode, .trash, .nowPlaying]
    func body(content: Content) -> some View {
        if Self.selfDescribing.contains(kind) {
            content
        } else {
            content.accessibilityElement(children: .contain).accessibilityLabel(label ?? kind.title)
        }
    }
}

// MARK: - Simple symbol button

struct SymbolWidget: View {
    let size: CGFloat
    let tiles: Bool
    let symbol: String
    let action: () -> Void
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .medium))
            .tile(width: size, height: size, enabled: tiles)
            .onTapGesture(perform: action)
    }
}

// MARK: Clock

struct ClockWidget: View {
    let size: CGFloat
    let tiles: Bool
    var body: some View {
        // Shows hours and minutes only, so it redraws once a minute, not once a second.
        VisibleTimeline(.everyMinute) { ctx in
            VStack(spacing: 0) {
                // The digits roll when the minute changes (WidgetMotion.swift).
                let hm = ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(appLocale))
                Text(hm)
                    .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .wmRoll(hm)
                Text(ctx.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: size * 0.17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clock")
            .accessibilityValue(WidgetSpeech.time(ctx.date) + ", " + WidgetSpeech.date(ctx.date))
        }
        .tile(width: size * 1.6, height: size, enabled: tiles)
        .onTapGesture { openApp("/System/Applications/Clock.app") }
    }
}

struct AnalogClockWidget: View {
    let size: CGFloat
    let accent: Color
    /// The second hand needs a redraw every second; without it the clock redraws once a minute.
    var seconds = true
    var body: some View {
        Group {
            if seconds {
                VisibleTimeline(.periodic(from: Date(timeIntervalSinceReferenceDate: floor(Date.timeIntervalSinceReferenceDate)), by: 1)) { dial($0.date) }
            } else {
                VisibleTimeline(.everyMinute) { dial($0.date) }
            }
        }
        .padding(size * 0.05)
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { openApp("/System/Applications/Clock.app") }
    }

    private func dial(_ date: Date) -> some View {
        ZStack {
        Canvas { c, sz in
                let r = min(sz.width, sz.height) / 2
                let ctr = CGPoint(x: sz.width / 2, y: sz.height / 2)
                c.fill(Path(ellipseIn: CGRect(x: ctr.x - r, y: ctr.y - r, width: r * 2, height: r * 2)), with: .color(.white))
                func pt(_ a: Double, _ len: CGFloat) -> CGPoint {
                    CGPoint(x: ctr.x + sin(a) * len, y: ctr.y - cos(a) * len)
                }
                for i in 0..<12 {
                    let a = Double(i) / 12 * 2 * .pi
                    var p = Path(); p.move(to: pt(a, r * 0.78)); p.addLine(to: pt(a, r * 0.9))
                    c.stroke(p, with: .color(.black.opacity(0.55)), lineWidth: i % 3 == 0 ? 1.6 : 0.8)
                }
                let comps = appCalendar.dateComponents([.hour, .minute, .second], from: date)
                let h = Double((comps.hour ?? 0) % 12), m = Double(comps.minute ?? 0), s = Double(comps.second ?? 0)
                func hand(_ a: Double, _ len: CGFloat, _ w: CGFloat, _ col: Color) {
                    var p = Path(); p.move(to: pt(a + .pi, r * 0.12)); p.addLine(to: pt(a, len))
                    c.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round))
                }
                hand((h + m / 60) / 12 * 2 * .pi, r * 0.5, 2.4, .black)
                hand((m + s / 60) / 60 * 2 * .pi, r * 0.74, 1.8, .black)
            }
            // The second hand ticks with a little spring instead of jumping (WidgetMotion.swift).
            if seconds { WMSecondHand(date: date, length: size * 0.45 * 0.8, width: 0.9, color: accent, springs: true) }
            Circle().fill(accent).frame(width: 4, height: 4)
            }
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Analog clock")
            .accessibilityValue(WidgetSpeech.time(date))
    }
}

struct WorldClockWidget: View {
    let size: CGFloat
    let tiles: Bool
    let tz: String
    let city: String

    static let cities: [(String, String)] = [
        ("Oslo", "Europe/Oslo"), ("London", "Europe/London"), ("New York", "America/New_York"),
        ("Los Angeles", "America/Los_Angeles"), ("São Paulo", "America/Sao_Paulo"), ("Dubai", "Asia/Dubai"),
        ("Singapore", "Asia/Singapore"), ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"),
    ]

    var body: some View {
        VisibleTimeline(.everyMinute) { ctx in
            VStack(spacing: 0) {
                Text(time(ctx.date))
                    .font(.system(size: size * 0.34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(city)
                    .font(.system(size: size * 0.17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clock, \(city)")
            .accessibilityValue(time(ctx.date))
        }
        .tile(width: size * 1.6, height: size, enabled: tiles)
    }

    private func time(_ d: Date) -> String {
        mwFormatter("HH:mm", tz: TimeZone(identifier: tz) ?? .autoupdatingCurrent).string(from: d)
    }
}

// MARK: Date

struct DateWidget: View {
    let size: CGFloat
    var body: some View {
        VisibleTimeline(.everyMinute) { ctx in
            VStack(spacing: 0) {
                Text(ctx.date, format: .dateTime.weekday(.abbreviated))
                    .textCase(.uppercase)
                    .font(.system(size: size * 0.17, weight: .bold))
                    .foregroundStyle(Color.red)
                    .padding(.top, size * 0.07)
                Text(ctx.date, format: .dateTime.day())
                    .font(.system(size: size * 0.5, weight: .regular))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .offset(y: -size * 0.03)
                Spacer(minLength: 0)
            }
            .frame(width: size * 0.9, height: size * 0.9)
            .background(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).fill(Color.white))
            .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Date")
            .accessibilityValue(WidgetSpeech.longDate(ctx.date))
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { openApp("/System/Applications/Calendar.app") }
    }
}

// MARK: Next event (EventKit)

/// Meetings the organiser cancelled. Outlook and Exchange keep them in the calendar until you remove them, often
/// marked only by a "Canceled:" title, so EventKit's status alone doesn't catch them.
enum CanceledMeeting {
    private static let prefixes = ["canceled:", "cancelled:", "avlyst:", "abgesagt:"]

    static func check(_ e: EKEvent) -> Bool {
        e.status == .canceled || prefixEnd(in: (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// Where the title continues after a "Canceled:" prefix, or nil when it has none.
    static func prefixEnd(in title: String) -> String.Index? {
        let lower = title.lowercased()
        guard let p = prefixes.first(where: { lower.hasPrefix($0) }) else { return nil }
        return title.index(title.startIndex, offsetBy: p.count)
    }
}

final class CalendarModel: ObservableObject {
    static let shared = CalendarModel()
    private let store = EKEventStore()
    @Published var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    /// The user said no (or a profile forbids it): clicking can't show the prompt again, only System Settings can help.
    @Published var denied: Bool = {
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .denied || s == .restricted || s == .writeOnly
    }()
    @Published var next: EKEvent?
    /// The Teams / Zoom / Meet link in the next meeting, if it has one.
    @Published var nextLink: URL?
    private var timer: PresenceTimer?

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        // The "next" meeting moves on with the clock: re-read once a minute, but only while a dock is showing
        // (it also reads once the moment a hidden dock appears).
        timer = PresenceTimer(interval: 60, tolerance: 5) { [weak self] in self?.reload() }
        reload()
    }

    func requestAccess() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .denied || status == .restricted || status == .writeOnly {
            openPrivacySettings()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.authorized = granted
                self.reload()
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func reload() {
        let status = EKEventStore.authorizationStatus(for: .event)
        let ok = status == .fullAccess
        if ok != authorized { authorized = ok }
        let no = status == .denied || status == .restricted || status == .writeOnly
        if no != denied { denied = no }
        guard authorized else { if next != nil { next = nil }; if nextLink != nil { nextLink = nil }; return }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 60), end: now.addingTimeInterval(36 * 3600), calendars: nil)
        let found = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now && !CanceledMeeting.check($0) }
            .min { $0.startDate < $1.startDate }
        // Publish only a real change: this runs every minute, and an unchanged meeting needs no redraw.
        let same = found?.eventIdentifier == next?.eventIdentifier && found?.startDate == next?.startDate
            && found?.endDate == next?.endDate && found?.title == next?.title && found?.location == next?.location
        guard !same || (found == nil) != (next == nil) else { return }
        next = found
        nextLink = found.flatMap(MeetingLink.url(for:))
    }
}

struct NextEventWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    let interactive: Bool
    @ObservedObject var cal = CalendarModel.shared

    var body: some View {
        if interactive {
            live
        } else {
            // Gallery previews never touch Calendar: a made-up meeting.
            HStack(spacing: size * 0.12) {
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3, height: size * 0.6)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Design review").font(.system(size: size * 0.2, weight: .semibold))
                    Text("In 25 min").font(.system(size: size * 0.16, weight: .medium)).foregroundStyle(accent)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, size * 0.16)
            .tile(width: size * 2.6, height: size, enabled: tiles)
        }
    }

    @ViewBuilder private var live: some View {
        VisibleTimeline(.everyMinute) { ctx in
            HStack(spacing: size * 0.12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(cal.next.map { Color(nsColor: $0.calendar.color) } ?? accent)
                    .frame(width: 3, height: size * 0.6)
                VStack(alignment: .leading, spacing: 1) {
                    if !cal.authorized {
                        Text("Next Meeting").font(.system(size: size * 0.2, weight: .semibold))
                        Text(cal.denied ? "Allow in Settings…" : "Allow access…")
                            .font(.system(size: size * 0.16)).foregroundStyle(.secondary)
                    } else if let e = cal.next {
                        Text(e.title ?? "Untitled").font(.system(size: size * 0.2, weight: .semibold))
                        Text(when(e, now: ctx.date)).font(.system(size: size * 0.16, weight: .medium))
                            .foregroundStyle(e.startDate.timeIntervalSince(ctx.date) < 15 * 60 ? accent : .secondary)
                    } else {
                        Text("No meetings").font(.system(size: size * 0.2, weight: .semibold))
                        Text("The rest of the day is free").font(.system(size: size * 0.16)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let e = cal.next, let url = cal.nextLink, e.startDate.timeIntervalSince(ctx.date) < 10 * 60 {
                    joinButton(url)
                }
            }
            .padding(.horizontal, size * 0.16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next meeting")
            .accessibilityValue(spoken(ctx.date))
        }
        .tile(width: size * 2.6, height: size, enabled: tiles)
        .onTapGesture {
            if cal.authorized { openApp("/System/Applications/Calendar.app") } else { cal.requestAccess() }
        }
    }

    private static let timeStyle = Date.FormatStyle(date: .omitted, time: .shortened, locale: appLocale, calendar: appCalendar)

    private func spoken(_ now: Date) -> String {
        if !cal.authorized { return cal.denied ? "Calendar access is off. Open System Settings to allow it." : "Calendar access needed. Activate to allow." }
        guard let e = cal.next else { return "No meetings in the next day" }
        return "\(e.title ?? "Untitled"), \(when(e, now: now))"
    }

    /// Shown from 10 minutes before a meeting with a video link until it ends.
    private func joinButton(_ url: URL) -> some View {
        HStack(spacing: size * 0.05) {
            Image(systemName: "video.fill").font(.system(size: size * 0.14, weight: .semibold))
            Text("Join").font(.system(size: size * 0.18, weight: .bold, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, size * 0.14)
        .frame(height: size * 0.4)
        .background(Capsule().fill(Color.green.gradient))
        .contentShape(Capsule())
        .onTapGesture { if interactive { MeetingLink.open(url) } }
        .help("Join the meeting in \(MeetingLink.service(url) ?? "the browser")")
    }

    private func when(_ e: EKEvent, now: Date) -> String {
        let mins = Int(e.startDate.timeIntervalSince(now) / 60)
        if e.startDate <= now { return "In progress – ends \(e.endDate.formatted(Self.timeStyle))" }
        if mins < 60 { return "In \(max(1, mins)) min" }
        // The look-ahead is 36 h, so a meeting can also fall on the day after tomorrow.
        let day = appCalendar.isDateInToday(e.startDate) ? ""
            : (appCalendar.isDateInTomorrow(e.startDate) ? "Tomorrow " : mwFormatter("EEE ").string(from: e.startDate))
        return day + e.startDate.formatted(Self.timeStyle)
    }
}

// MARK: Weather (Open-Meteo, no key needed)

final class WeatherModel: ObservableObject {
    static let shared = WeatherModel()
    struct Reading: Codable, Equatable {
        var temp: Double; var code: Int; var fetched: Date
        /// From the same request: day or night, wind, feels-like, the next hours and days (WeatherForecast.swift).
        var isDay = true
        var wind: Double?
        var windDirection: Double?
        var feelsLike: Double?
        var hourly: [WMHour] = []
        var daily: [WMDay] = []
    }
    enum Problem { case offline, notFound }

    @Published var readings: [String: Reading] = [:]
    /// Why a city has no fresh reading (shown instead of an endless "–").
    @Published private(set) var problems: [String: Problem] = [:]
    private var retryAfter: [String: Date] = [:]
    private var inFlight: Set<String> = []
    private static let defaultsKey = "weather.readings.v2"
    /// Readings are good for 15 minutes; after a failed request nothing is asked again for 5 (offline) or 30 (unknown
    /// city) minutes, so a missing network doesn't turn every redraw into a request.
    static let freshFor: TimeInterval = 15 * 60
    static let retryOffline: TimeInterval = 5 * 60
    static let retryNotFound: TimeInterval = 30 * 60

    private init() {
        // The last readings survive a relaunch, so the tile has something to show before (or without) the network.
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Reading].self, from: data) { readings = saved.mapValues { $0.clamped() } }
    }

    func reading(for city: String) -> Reading? {
        refresh(city: city)
        return readings[city]
    }

    /// Whether a request for this city is due (pure: the rule behind the cache and the back-off).
    static func isDue(reading: Reading?, retryAfter: Date?, now: Date, force: Bool) -> Bool {
        if force { return true }
        if let r = reading, now.timeIntervalSince(r.fetched) < freshFor { return false }
        if let t = retryAfter, t > now { return false }
        return true
    }

    func refresh(city: String, force: Bool = false) {
        guard Self.isDue(reading: readings[city], retryAfter: retryAfter[city], now: Date(), force: force),
              !inFlight.contains(city) else { return }
        inFlight.insert(city)
        Task { @MainActor in
            defer { self.inFlight.remove(city) }
            do {
                let place = try await GeoCache.locate(city)
                var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
                var items: [URLQueryItem] = [.init(name: "latitude", value: String(place.lat)), .init(name: "longitude", value: String(place.lon)),
                                             .init(name: "current", value: WMWeatherFeed.currentFields)]
                items += WMWeatherFeed.extraQuery   // one request: now, the next hours and the week
                c.queryItems = items
                let (data, resp) = try await WidgetNet.session.data(from: c.url!)
                guard (resp as? HTTPURLResponse)?.statusCode == 200, let r = WMWeatherFeed.decode(data, fetched: Date()) else { throw WidgetNet.Failure.offline }
                self.readings[city] = r
                self.problems[city] = nil
                self.retryAfter[city] = nil
                self.persist()
            } catch let f as WidgetNet.Failure {
                self.problems[city] = f == .notFound ? .notFound : .offline
                self.retryAfter[city] = Date().addingTimeInterval(f == .notFound ? Self.retryNotFound : Self.retryOffline)
            } catch {
                self.problems[city] = .offline
                self.retryAfter[city] = Date().addingTimeInterval(Self.retryOffline)
            }
        }
    }

    private func persist() {
        if readings.count > 8 { readings = Dictionary(uniqueKeysWithValues: readings.sorted { $0.value.fetched > $1.value.fetched }.prefix(8).map { ($0.key, $0.value) }) }
        if let data = try? JSONEncoder().encode(readings) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
    }

    /// Reads Open-Meteo's `current` block (°C, WMO code).
    static func parse(_ data: Data) -> (temp: Double, code: Int)? {
        struct R: Decodable { struct C: Decodable { let temperature_2m: Double; let weather_code: Int }; let current: C }
        guard let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        return (r.current.temperature_2m, r.current.weather_code)
    }

    static func symbol(_ code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func summary(_ code: Int) -> String {
        switch code {
        case 0: return "clear"
        case 1, 2: return "partly cloudy"
        case 3: return "overcast"
        case 45, 48: return "fog"
        case 51...57: return "drizzle"
        case 61...67: return "rain"
        case 71...77, 85, 86: return "snow"
        case 80...82: return "showers"
        case 95...99: return "thunderstorm"
        default: return "cloudy"
        }
    }

    /// "11°", "-3°", "0°" (never "-0°").
    static func degrees(_ t: Double) -> String { "\(Int(t.rounded()))°" }
}

struct WeatherWidget: View {
    let size: CGFloat
    let tiles: Bool
    let city: String
    /// false in gallery previews: a sample reading, no network.
    var interactive = true
    @ObservedObject var weather = WeatherModel.shared

    var body: some View {
        if interactive {
            // Re-checked every 5 minutes while a dock shows, so a reading never goes hours stale on an idle dock.
            VisibleTimeline(.periodic(from: Date(timeIntervalSinceReferenceDate: floor(Date.timeIntervalSinceReferenceDate)), by: 300)) { _ in
                face(weather.reading(for: city), problem: weather.problems[city])
            }
        } else {
            face(WeatherModel.Reading(temp: 11, code: 2, fetched: Date()), problem: nil)
        }
    }

    private func face(_ r: WeatherModel.Reading?, problem: WeatherModel.Problem?) -> some View {
        let icon = r.map { WeatherModel.symbol($0.code) } ?? (problem == .notFound ? "questionmark.circle" : (problem == .offline ? "icloud.slash" : "cloud"))
        let temp = r.map { WeatherModel.degrees($0.temp) } ?? "–"
        return VStack(spacing: size * 0.02) {
            HStack(spacing: size * 0.06) {
                if let r {
                    // Rays turn, clouds drift, rain falls: while the pointer is over the tile and for a few seconds
                    // after the dock comes out (WidgetMotion.swift).
                    WMLive(interactive: interactive, fps: 12, ambient: true) { f in
                        WMWeatherIcon(kind: WMWeatherKind.from(code: r.code), isDay: r.isDay, t: f.t, animating: f.animating)
                    }
                    .frame(width: size * 0.36, height: size * 0.36)
                } else {
                    Image(systemName: icon)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: size * 0.3))
                }
                Text(temp)
                    .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .wmRoll(temp)
            }
            Text(problem == .notFound ? "City not found" : city)
                .font(.system(size: size * 0.16, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, size * 0.06)
        // A reading we couldn't refresh stays visible but dimmed.
        .opacity(r != nil && problem != nil ? 0.6 : 1)
        .tile(width: size * 1.4, height: size, enabled: tiles)
        .onTapGesture { openApp("/System/Applications/Weather.app") }
        .help(helpText(r, problem: problem))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weather, \(city)")
        .accessibilityValue(r.map { "\(WeatherModel.degrees($0.temp)) Celsius, \(WeatherModel.summary($0.code))" + (problem == nil ? "" : ", may be out of date") }
                            ?? (problem == .notFound ? "City not found" : (problem == .offline ? "Offline" : "Loading")))
    }

    private func helpText(_ r: WeatherModel.Reading?, problem: WeatherModel.Problem?) -> String {
        switch problem {
        case .notFound?: return "Couldn't find “\(city)”. Use Change City… in the context menu."
        case .offline?: return r == nil ? "No weather yet: the weather service can't be reached. Trying again in a few minutes."
                                        : "Last reading \(NW.ago(Date().timeIntervalSince(r!.fetched))): the weather service can't be reached."
        case nil: return r.map { "\(city): \(WeatherModel.degrees($0.temp)), \(WeatherModel.summary($0.code))" } ?? "Loading weather for \(city)…"
        }
    }
}

// MARK: Battery

struct BatteryWidget: View {
    let size: CGFloat
    let tiles: Bool
    @ObservedObject var mon = SystemMonitor.shared

    var symbol: String {
        guard let l = mon.batteryLevel else { return "powerplug.fill" }
        if mon.charging { return "battery.100percent.bolt" }
        switch l {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    var body: some View {
        let low = (mon.batteryLevel ?? 100) <= 15 && !mon.charging
        VStack(spacing: size * 0.04) {
            if let level = mon.batteryLevel {
                // A drawn battery: the fill glides to the new level, a soft shimmer runs along it while charging
                // (while hovered and a few seconds after the dock comes out).
                WMLive(fps: 20, ambient: true, active: mon.charging) { f in
                    WMBatteryGlyph(level: level, charging: mon.charging, low: low, shimmer: mon.charging ? (f.t / 1.8).truncatingRemainder(dividingBy: 1) : nil)
                }
                .frame(width: size * 0.5, height: size * 0.26)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.32, weight: .regular))
            }
            Text(mon.batteryLevel.map { "\($0)%" } ?? "Power")
                .font(.system(size: size * 0.2, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .wmRoll(mon.batteryLevel.map { "\($0)%" } ?? "Power")
        }
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue(mon.batteryLevel.map { "\($0) percent" + (mon.charging ? ", charging" : (mon.onAC ? ", on power adapter" : "")) } ?? "No battery, running on mains power")
    }
}

// MARK: Stats

struct StatsWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    @ObservedObject var mon = SystemMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.1) {
            row("CPU", mon.cpu, accent)
            row("RAM", mon.memory, accent.opacity(0.65))
        }
        .padding(.horizontal, size * 0.12)
        .tile(width: size * 1.3, height: size, enabled: tiles)
        .onTapGesture { openApp("/System/Applications/Utilities/Activity Monitor.app") }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU and memory")
        .accessibilityValue("CPU \(Int((mon.cpu * 100).rounded())) percent, memory \(Int((mon.memory * 100).rounded())) percent")
    }

    private func row(_ label: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text("\(Int((v * 100).rounded()))%").monospacedDigit()
            }
            .font(.system(size: size * 0.16, weight: .semibold, design: .rounded))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(v > 0.85 ? Color.red : color)
                        .frame(width: max(3, geo.size.width * v))
                }
            }
            .frame(height: max(3, size * 0.07))
            // Animates only when the bar moves by a visible step (5 %): a smaller change just redraws it. Animating every
            // 1 % sample kept the dock redrawing at 60 fps for half of every 2 s sample.
            .animation(.easeOut(duration: 0.35), value: Int((v * 20).rounded()))
        }
    }
}

// MARK: Pomodoro

struct PomodoroWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    @ObservedObject var p = Pomodoro.shared

    var body: some View {
        let mins = Int(p.remaining) / 60, secs = Int(p.remaining) % 60
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: size * 0.07)
            Circle()
                .trim(from: 0, to: max(0.001, p.progress))
                .stroke(p.finishedFlash ? Color.green : accent,
                        style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.5), value: p.progress)
            VStack(spacing: 0) {
                Text(String(format: "%d:%02d", mins, secs))
                    .font(.system(size: size * 0.2, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Image(systemName: p.running ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(size * 0.12)
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture { p.toggle() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pomodoro")
        .accessibilityValue("\(mins) minutes \(secs) seconds left, " + (p.running ? "running" : "paused"))
    }
}

// MARK: Stopwatch

final class StopwatchModel: ObservableObject {
    static let shared = StopwatchModel()
    @Published var startedAt: Date?
    @Published var accumulated: TimeInterval = 0
    var running: Bool { startedAt != nil }
    func elapsed(at d: Date) -> TimeInterval { accumulated + (startedAt.map { d.timeIntervalSince($0) } ?? 0) }
    func toggle() {
        if let s = startedAt { accumulated += Date().timeIntervalSince(s); startedAt = nil } else { startedAt = Date() }
    }
    func reset() { startedAt = nil; accumulated = 0 }
}

struct StopwatchWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    @ObservedObject var sw = StopwatchModel.shared

    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: sw.running ? 0.1 : 60)) { ctx in
            let t = sw.elapsed(at: ctx.date)
            VStack(spacing: 1) {
                Image(systemName: sw.running ? "stopwatch.fill" : "stopwatch")
                    .font(.system(size: size * 0.22))
                    .foregroundStyle(sw.running ? accent : .secondary)
                Text(t >= 3600 ? String(format: "%d:%02d", Int(t) / 3600, Int(t) % 3600 / 60)
                               : String(format: "%d:%02d.%d", Int(t) / 60, Int(t) % 60, Int(t * 10) % 10))
                    .font(.system(size: size * 0.18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stopwatch")
            .accessibilityValue("\(Int(t) / 60) minutes \(Int(t) % 60) seconds, " + (sw.running ? "running" : "stopped"))
        }
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture { sw.toggle() }
    }
}

// MARK: Water

final class WaterModel: ObservableObject {
    static let shared = WaterModel()
    @Published var count: Int = 0
    @Published var goal: Int = min(30, max(1, UserDefaults.standard.object(forKey: "water.goal") as? Int ?? 8)) {
        didSet {
            if !(1...30).contains(goal) { goal = min(30, max(1, goal)) }   // (setting it here doesn't re-enter didSet)
            UserDefaults.standard.set(goal, forKey: "water.goal")
        }
    }
    private var today: String { mwFormatter("yyyy-MM-dd").string(from: Date()) }

    private init() {
        load()
        // A new day starts at zero even if nobody clicked since yesterday (midnight, wake from sleep, clock change).
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.load() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.load() }
    }

    private func load() {
        let d = UserDefaults.standard
        let n = d.string(forKey: "water.date") == today ? d.integer(forKey: "water.count") : 0
        if n != count { count = n }
    }

    func add(_ n: Int = 1) {
        load()
        count = max(0, count + n)
        UserDefaults.standard.set(count, forKey: "water.count")
        UserDefaults.standard.set(today, forKey: "water.date")
        if n > 0 && count == goal { NSSound(named: "Glass")?.play() }
    }

    func reset() { count = 0; add(0) }
}

struct WaterWidget: View {
    let size: CGFloat
    let tiles: Bool
    @ObservedObject var w = WaterModel.shared

    var body: some View {
        let p = min(1, Double(w.count) / Double(max(1, w.goal)))
        ZStack {
            Circle().stroke(Color.cyan.opacity(0.18), lineWidth: size * 0.07)
            Circle().trim(from: 0, to: max(0.001, p))
                .stroke(Color.cyan, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.4), value: p)
            VStack(spacing: 0) {
                Image(systemName: "drop.fill").font(.system(size: size * 0.2)).foregroundStyle(.cyan)
                Text("\(w.count)/\(w.goal)").font(.system(size: size * 0.17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .padding(size * 0.12)
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture { w.add() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drink Water")
        .accessibilityValue("\(w.count) of \(w.goal) glasses. Activate when you have drunk one.")
    }
}

// MARK: Volume

final class VolumeModel: ObservableObject {
    static let shared = VolumeModel()
    @Published var volume: Double = 0.5
    @Published var muted = false
    private var timer: PresenceTimer?   // an AppleScript call every 2 s: only while a dock is showing

    private init() {
        read()
        timer = PresenceTimer(interval: 2) { [weak self] in self?.read() }
    }

    /// Compiled once: this runs every 2 s while a dock shows.
    private static let readScript = NSAppleScript(source: "get volume settings")

    func read() {
        var err: NSDictionary?
        guard let r = Self.readScript?.executeAndReturnError(&err), err == nil else { return }
        // Assign only changes: each assignment of a @Published value redraws the tile.
        if let v = r.forKeyword(AEKeyword(0x6F75_766F))?.int32Value, Double(v) / 100 != volume { volume = Double(v) / 100 } // 'ouvo'
        if let m = r.forKeyword(AEKeyword(0x6D75_7465))?.booleanValue, m != muted { muted = m }                          // 'mute'
    }

    func set(_ v: Double) {
        volume = min(1, max(0, v))
        runAppleScript("set volume output volume \(Int(volume * 100))")
        if muted { runAppleScript("set volume without output muted"); muted = false }
    }

    func nudge(by d: CGFloat) { set(volume + Double(d)) }

    func toggleMute() {
        muted.toggle()
        runAppleScript(muted ? "set volume with output muted" : "set volume without output muted")
    }
}

struct VolumeWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    /// false in gallery previews: a sample level, and the model (an AppleScript read every 2 s) isn't even created.
    var interactive = true

    var body: some View {
        if interactive { Live(size: size, tiles: tiles, accent: accent) } else { VolumeFace(size: size, tiles: tiles, accent: accent, volume: 0.6, muted: false) }
    }

    private struct Live: View {
        let size: CGFloat
        let tiles: Bool
        let accent: Color
        @ObservedObject var v = VolumeModel.shared
        var body: some View {
            VolumeFace(size: size, tiles: tiles, accent: accent, volume: v.volume, muted: v.muted)
                .onTapGesture { v.toggleMute() }
        }
    }
}

struct VolumeFace: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    let volume: Double
    let muted: Bool

    var symbol: String {
        if muted || volume == 0 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        VStack(spacing: size * 0.08) {
            Image(systemName: symbol).font(.system(size: size * 0.26)).frame(height: size * 0.3)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(muted ? Color.secondary : accent).frame(width: max(3, g.size.width * volume))
                }
            }
            .frame(width: size * 0.62, height: max(3, size * 0.07))
        }
        .tile(width: size, height: size, enabled: tiles)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue(muted ? "Muted" : "\(Int((volume * 100).rounded())) percent")
    }
}

// MARK: Dark mode

final class DarkModeModel: ObservableObject {
    static let shared = DarkModeModel()
    @Published var dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"

    private init() {
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self?.dark = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
            }
        }
    }

    func toggle() {
        let r = runAppleScriptChecked("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        // -1743: the user said no to "DockDock wants to control System Events" (the prompt itself shows on the first click).
        if r.error == -1743 { offerAutomationSettings(app: "System Events", for: "Switching between light and dark appearance") }
    }
}

struct DarkModeWidget: View {
    let size: CGFloat
    let tiles: Bool
    @ObservedObject var m = DarkModeModel.shared
    var body: some View {
        Image(systemName: m.dark ? "moon.fill" : "sun.max.fill")
            .font(.system(size: size * 0.36))
            .foregroundStyle(m.dark ? Color.indigo : Color.orange)
            .contentTransition(.symbolEffect(.replace))
            .tile(width: size, height: size, enabled: tiles)
            .onTapGesture { m.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dark Mode")
            .accessibilityValue(m.dark ? "On" : "Off")
    }
}

// MARK: Clipboard history

final class ClipboardModel: ObservableObject {
    static let shared = ClipboardModel()
    @Published var items: [String] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: AdaptiveTimer?
    private var users = 0
    /// Longest text kept in the history (about 100 pages); bigger copies are left to the pasteboard alone.
    static let maxItemBytes = 200_000

    private init() {}

    /// The history is collected while at least one Clipboard widget is on a dock (even a hidden one: that is the whole
    /// point of a history) and not at all otherwise. There is no change notification for the pasteboard, so it is a
    /// light poll with a loose tolerance that the system can coalesce with other wake-ups.
    func acquire() {
        users += 1
        guard timer == nil else { return }
        lastChange = NSPasteboard.general.changeCount
        // 1 s while the user is about, 6 s while they are away, not at all while the screen is locked or asleep.
        timer = AdaptiveTimer("Clipboard", every: 1, idleFactor: 6) { [weak self] in self?.poll() }
    }

    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        timer?.stop()
        timer = nil
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        // Skip content marked as secret (password managers) or transient.
        let types = pb.types ?? []
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) ||
           types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) { return }
        guard let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              s.utf8.count <= Self.maxItemBytes else { return }   // 25 copies of a huge log must not eat the Mac's memory
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > 25 { items.removeLast(items.count - 25) }
    }

    func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }
}

/// The Clipboard widget's tile: starts and stops the history with the widget (never in gallery previews).
struct ClipboardTile: View {
    let size: CGFloat
    let tiles: Bool
    let interactive: Bool
    let action: () -> Void
    var body: some View {
        SymbolWidget(size: size, tiles: tiles, symbol: "doc.on.clipboard", action: action)
            .onAppear { if interactive { ClipboardModel.shared.acquire() } }
            .onDisappear { if interactive { ClipboardModel.shared.release() } }
    }
}

struct ClipboardPopover: View {
    let close: () -> Void
    @ObservedObject var m = ClipboardModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Clipboard").font(.headline)
                Spacer()
                if !m.items.isEmpty { Button("Clear") { m.items.removeAll() } }
            }
            if m.items.isEmpty {
                Text("Nothing copied yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(m.items, id: \.self) { s in
                            Button {
                                m.copy(s)
                                close()
                            } label: {
                                Text(s).lineLimit(2).font(.system(size: 12))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 360)
                Text("Click to copy again").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

// MARK: Trash

struct TrashWidget: View {
    let size: CGFloat
    let theme: Theme
    var style = IconStyle()
    @ObservedObject var mon = SystemMonitor.shared

    var body: some View {
        Image(nsImage: IconCache.trashIcon(full: mon.trashFull))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .themedIcon(theme, style: style)
            .contentShape(Rectangle())
            .onTapGesture { TrashWidget.openTrash() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Trash")
            .accessibilityValue(mon.trashFull ? "Contains items" : "Empty")
    }

    static func openTrash() {
        if runAppleScript("tell application \"Finder\"\nactivate\nopen trash\nend tell") == nil {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        }
    }

    static func confirmEmpty() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Empty the Trash?"
        a.informativeText = "All items in the Trash will be permanently deleted. This can't be undone."
        a.addButton(withTitle: "Empty Trash")
        a.addButton(withTitle: "Cancel")
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn { SystemDock.emptyTrash() }
    }
}
