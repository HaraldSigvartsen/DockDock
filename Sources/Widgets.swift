import AppKit
import EventKit
import SwiftUI

extension View {
    func tile(width: CGFloat, height: CGFloat, enabled: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: height * 0.24, style: .continuous)
        return frame(width: width, height: height)
            .background {
                if enabled {
                    shape.fill(Color.primary.opacity(0.07))
                        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                }
            }
            .contentShape(shape)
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
    var err: NSDictionary?
    return NSAppleScript(source: source)?.executeAndReturnError(&err)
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
        WidgetContent(item: item, size: size, scale: scale, theme: settings.theme, interactive: true,
                      openPopover: { state.togglePopover(pid) }, closePopover: close,
                      reflection: (settings.edge.side, state.geo.pad))
            .offset(settings.edge.awayOffset(lift))
            // A custom label (set in the visual editor) shows for every widget, even ones that display text.
            .hoverLabel(item.customLabel ?? label(kind), show: hovered && settings.showLabels && state.draggingID == nil && state.openPopover != pid
                        && (item.customLabel != nil || kind == .trash || kind == .screenshot || kind == .darkMode || kind == .clipboard
                            || kind == .volume || kind == .water || kind.spec?.hoverLabel == true),
                        edge: settings.edge, lift: lift)
            .livePopover(isPresented: state.popoverBinding(pid), arrowEdge: settings.edge.away) {
                if kind == .clipboard {
                    ClipboardPopover(close: { state.openPopover = nil })
                } else if kind.spec?.hasPopover == true {
                    WidgetRegistry.popover(kind.rawValue, ctx: ctx(close: close))
                }
            }
            .liveContextMenu {
                Text(kind.title)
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
            case .analogClock: AnalogClockWidget(size: size, accent: accent)
            case .worldClock: WorldClockWidget(size: size, tiles: tiles, tz: item.config?["tz"] ?? "America/New_York",
                                               city: item.config?["city"] ?? "New York")
            case .date: DateWidget(size: size)
            case .nextEvent: NextEventWidget(size: size, tiles: tiles, accent: accent, interactive: interactive)
            case .weather: WeatherWidget(size: size, tiles: tiles, city: item.config?["city"] ?? "Oslo")
            case .battery: BatteryWidget(size: size, tiles: tiles)
            case .stats: StatsWidget(size: size, tiles: tiles, accent: accent)
            case .pomodoro: PomodoroWidget(size: size, tiles: tiles, accent: accent)
            case .stopwatch: StopwatchWidget(size: size, tiles: tiles, accent: accent)
            case .water: WaterWidget(size: size, tiles: tiles)
            case .volume: VolumeWidget(size: size, tiles: tiles, accent: accent)
            case .darkMode: DarkModeWidget(size: size, tiles: tiles)
            case .screenshot: SymbolWidget(size: size, tiles: tiles, symbol: "camera.viewfinder") {
                openApp("/System/Applications/Utilities/Screenshot.app")
            }
            case .clipboard: SymbolWidget(size: size, tiles: tiles, symbol: "doc.on.clipboard", action: openPopover)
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
    }
}

// MARK: - Gallery

struct WidgetGallery: View {
    var compact = false
    /// The dock widgets are added to; nil = the dock selected in settings.
    var dockID: UUID? = nil
    var onAdd: () -> Void = {}
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    private var target: UUID { dockID ?? nav.dock }

    var body: some View {
        if compact {
            ScrollView { grid }.frame(height: 400)
        } else {
            grid
        }
    }

    private var grid: some View {
        let theme = store.dock(target).theme
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(WidgetKind.categories, id: \.self) { cat in
                VStack(alignment: .leading, spacing: 8) {
                    Text(cat.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 118 : 132), spacing: 10)], spacing: 10) {
                        ForEach(WidgetKind.allCases.filter { $0.category == cat }) { w in
                            card(w, theme: theme)
                        }
                    }
                }
            }
        }
        .padding(2)
    }

    private func card(_ w: WidgetKind, theme: Theme) -> some View {
        let count = store.profile(forDock: target).items.filter { $0.widget == w }.count
        return Button {
            withAnimation(.spring(duration: 0.3)) { store.add(.widget(w), toDock: target) }
            onAdd()
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    ThemedBackground(theme: theme.background == .transparent ? Theme.presets[3] : theme, radius: 14)
                    WidgetContent(item: .widget(w), size: 40, theme: theme, interactive: false)
                }
                .frame(height: 62)
                .themeScheme(theme)
                HStack(spacing: 4) {
                    Text(w.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: count > 0 ? "checkmark.circle.fill" : "plus.circle.fill")
                        .foregroundStyle(count > 0 ? Color.green : theme.accent.color)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Add \(w.title)")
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
        VisibleTimeline(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 0) {
                Text(ctx.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(ctx.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: size * 0.17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .tile(width: size * 1.6, height: size, enabled: tiles)
        .onTapGesture { openApp("/System/Applications/Clock.app") }
    }
}

struct AnalogClockWidget: View {
    let size: CGFloat
    let accent: Color
    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1)) { ctx in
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
                let comps = appCalendar.dateComponents([.hour, .minute, .second], from: ctx.date)
                let h = Double((comps.hour ?? 0) % 12), m = Double(comps.minute ?? 0), s = Double(comps.second ?? 0)
                func hand(_ a: Double, _ len: CGFloat, _ w: CGFloat, _ col: Color) {
                    var p = Path(); p.move(to: pt(a + .pi, r * 0.12)); p.addLine(to: pt(a, len))
                    c.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round))
                }
                hand((h + m / 60) / 12 * 2 * .pi, r * 0.5, 2.4, .black)
                hand((m + s / 60) / 60 * 2 * .pi, r * 0.74, 1.8, .black)
                hand(s / 60 * 2 * .pi, r * 0.8, 0.9, accent)
                c.fill(Path(ellipseIn: CGRect(x: ctr.x - 2, y: ctr.y - 2, width: 4, height: 4)), with: .color(accent))
            }
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
        }
        .padding(size * 0.05)
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { openApp("/System/Applications/Clock.app") }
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
        VisibleTimeline(.periodic(from: .now, by: 1)) { ctx in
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
        }
        .tile(width: size * 1.6, height: size, enabled: tiles)
    }

    private func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: tz)
        return f.string(from: d)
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
    @Published var next: EKEvent?
    /// The Teams / Zoom / Meet link in the next meeting, if it has one.
    @Published var nextLink: URL?
    private var timer: Timer?

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.reload() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload()
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.authorized = granted
                self.reload()
            }
        }
    }

    func reload() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else { next = nil; nextLink = nil; return }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 60), end: now.addingTimeInterval(36 * 3600), calendars: nil)
        next = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now && !CanceledMeeting.check($0) }
            .sorted { $0.startDate < $1.startDate }
            .first
        nextLink = next.flatMap(MeetingLink.url(for:))
    }
}

struct NextEventWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    let interactive: Bool
    @ObservedObject var cal = CalendarModel.shared

    var body: some View {
        VisibleTimeline(.everyMinute) { ctx in
            HStack(spacing: size * 0.12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(cal.next.map { Color(nsColor: $0.calendar.color) } ?? accent)
                    .frame(width: 3, height: size * 0.6)
                VStack(alignment: .leading, spacing: 1) {
                    if !cal.authorized {
                        Text("Next Meeting").font(.system(size: size * 0.2, weight: .semibold))
                        Text("Click to grant access").font(.system(size: size * 0.16)).foregroundStyle(.secondary)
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
        }
        .tile(width: size * 2.6, height: size, enabled: tiles)
        .onTapGesture {
            if cal.authorized { openApp("/System/Applications/Calendar.app") } else { cal.requestAccess() }
        }
    }

    private static let timeStyle = Date.FormatStyle(date: .omitted, time: .shortened, locale: appLocale, calendar: appCalendar)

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
        let day = appCalendar.isDateInToday(e.startDate) ? "" : "Tomorrow "
        return day + e.startDate.formatted(Self.timeStyle)
    }
}

// MARK: Weather (Open-Meteo, no key needed)

final class WeatherModel: ObservableObject {
    static let shared = WeatherModel()
    struct Reading { var temp: Double; var code: Int; var fetched: Date }
    @Published var readings: [String: Reading] = [:]
    private var coords: [String: (Double, Double)] = [:]
    private var inFlight: Set<String> = []

    func reading(for city: String) -> Reading? {
        refresh(city: city)
        return readings[city]
    }

    func refresh(city: String, force: Bool = false) {
        if !force, let r = readings[city], Date().timeIntervalSince(r.fetched) < 15 * 60 { return }
        guard !inFlight.contains(city) else { return }
        inFlight.insert(city)
        Task {
            defer { DispatchQueue.main.async { self.inFlight.remove(city) } }
            do {
                let (lat, lon) = try await self.locate(city)
                var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
                c.queryItems = [.init(name: "latitude", value: String(lat)), .init(name: "longitude", value: String(lon)),
                                .init(name: "current", value: "temperature_2m,weather_code")]
                let (data, _) = try await URLSession.shared.data(from: c.url!)
                struct R: Decodable { struct C: Decodable { let temperature_2m: Double; let weather_code: Int }; let current: C }
                let r = try JSONDecoder().decode(R.self, from: data)
                await MainActor.run {
                    self.readings[city] = Reading(temp: r.current.temperature_2m, code: r.current.weather_code, fetched: Date())
                }
            } catch {}
        }
    }

    private func locate(_ city: String) async throws -> (Double, Double) {
        if let c = coords[city] { return c }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"), .init(name: "language", value: "en")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        struct G: Decodable { struct P: Decodable { let latitude: Double; let longitude: Double }; let results: [P]? }
        guard let p = try JSONDecoder().decode(G.self, from: data).results?.first else { throw URLError(.badServerResponse) }
        await MainActor.run { self.coords[city] = (p.latitude, p.longitude) }
        return (p.latitude, p.longitude)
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
}

struct WeatherWidget: View {
    let size: CGFloat
    let tiles: Bool
    let city: String
    @ObservedObject var weather = WeatherModel.shared

    var body: some View {
        let r = weather.reading(for: city)
        VStack(spacing: size * 0.02) {
            HStack(spacing: size * 0.06) {
                Image(systemName: r.map { WeatherModel.symbol($0.code) } ?? "cloud")
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: size * 0.3))
                Text(r.map { "\(Int($0.temp.rounded()))°" } ?? "–")
                    .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
            }
            Text(city).font(.system(size: size * 0.16, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
        }
        .tile(width: size * 1.4, height: size, enabled: tiles)
        .onTapGesture { openApp("/System/Applications/Weather.app") }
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
        VStack(spacing: size * 0.04) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.32, weight: .regular))
                .foregroundStyle((mon.batteryLevel ?? 100) <= 15 && !mon.charging ? Color.red : Color.primary,
                                 mon.charging ? Color.green : Color.primary)
                .symbolRenderingMode(.palette)
            Text(mon.batteryLevel.map { "\($0)%" } ?? "Power")
                .font(.system(size: size * 0.2, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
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
            .animation(.easeOut(duration: 0.5), value: v)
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
        }
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture { sw.toggle() }
    }
}

// MARK: Water

final class WaterModel: ObservableObject {
    static let shared = WaterModel()
    @Published var count: Int = 0
    @Published var goal: Int = UserDefaults.standard.object(forKey: "water.goal") as? Int ?? 8 {
        didSet { UserDefaults.standard.set(goal, forKey: "water.goal") }
    }
    private var today: String { Date().formatted(.iso8601.year().month().day()) }

    private init() { load() }

    private func load() {
        let d = UserDefaults.standard
        count = d.string(forKey: "water.date") == today ? d.integer(forKey: "water.count") : 0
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

    func read() {
        guard let r = runAppleScript("get volume settings") else { return }
        if let v = r.forKeyword(AEKeyword(0x6F75_766F))?.int32Value { volume = Double(v) / 100 } // 'ouvo'
        if let m = r.forKeyword(AEKeyword(0x6D75_7465))?.booleanValue { muted = m }            // 'mute'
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
    @ObservedObject var v = VolumeModel.shared

    var symbol: String {
        if v.muted || v.volume == 0 { return "speaker.slash.fill" }
        if v.volume < 0.34 { return "speaker.wave.1.fill" }
        if v.volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        VStack(spacing: size * 0.08) {
            Image(systemName: symbol).font(.system(size: size * 0.26)).frame(height: size * 0.3)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(v.muted ? Color.secondary : accent).frame(width: max(3, g.size.width * v.volume))
                }
            }
            .frame(width: size * 0.62, height: max(3, size * 0.07))
        }
        .tile(width: size, height: size, enabled: tiles)
        .onTapGesture { v.toggleMute() }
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
        runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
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
    }
}

// MARK: Clipboard history

final class ClipboardModel: ObservableObject {
    static let shared = ClipboardModel()
    @Published var items: [String] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?

    private init() {
        let t = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        // Skip content marked as secret (password managers) or transient.
        let types = pb.types ?? []
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) ||
           types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) { return }
        guard let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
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
