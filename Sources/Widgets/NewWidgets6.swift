import AppKit
import EventKit
import SwiftUI

// New widgets, part 6: CPU / Memory / Network Graph (scrolling sparklines), Forecast (hourly strip, week in the popover)
// and Agenda (today's meetings on a timeline with a countdown ring). Registered in NewWidgets5.swift.

// MARK: - Graphs

enum NW5GraphKind: String, CaseIterable {
    case cpu, memory, network

    var title: String { self == .cpu ? "CPU" : (self == .memory ? "Memory" : "Network") }
    /// Short enough for the tile's caption.
    var short: String { self == .cpu ? "CPU" : (self == .memory ? "RAM" : "Net") }
    var symbol: String { self == .cpu ? "cpu" : (self == .memory ? "memorychip" : "arrow.up.arrow.down") }
}

/// Samples every 2 s while a graph widget is on a dock that is showing (NWSampler → PresenceTimer), keeps the last 40
/// samples of each metric and stops when the last graph goes away.
final class NW5GraphModel: ObservableObject {
    static let shared = NW5GraphModel()
    static let capacity = 40
    /// Bumped on every sample so the widgets redraw.
    @Published private(set) var tick = 0
    let cpu = WMSeries(capacity: capacity, interval: 2)
    let memory = WMSeries(capacity: capacity, interval: 2)
    let down = WMSeries(capacity: capacity, interval: 2)
    let up = WMSeries(capacity: capacity, interval: 2)
    private var users: [NW5GraphKind: Int] = [:]
    private lazy var sampler = NWSampler(interval: 2, tick: { [weak self] in self?.sample() }, onStop: { [weak self] in self?.clear() })

    private init() {}

    func acquire(_ k: NW5GraphKind) {
        users[k, default: 0] += 1
        if k == .network, users[k] == 1 { NetworkWidgetModel.shared.acquire() }
        sampler.acquire()
    }

    func release(_ k: NW5GraphKind) {
        guard (users[k] ?? 0) > 0 else { return }
        users[k, default: 0] -= 1
        if k == .network, users[k] == 0 { NetworkWidgetModel.shared.release() }
        sampler.release()
    }

    private func sample() {
        let mon = SystemMonitor.shared
        if (users[.cpu] ?? 0) > 0 { cpu.push(mon.cpu) }
        if (users[.memory] ?? 0) > 0 { memory.push(mon.memory) }
        if (users[.network] ?? 0) > 0, let d = NetworkWidgetModel.shared.down, let u = NetworkWidgetModel.shared.up {
            down.push(d); up.push(u)
        }
        tick += 1
    }

    private func clear() { [cpu, memory, down, up].forEach { $0.clear() } }

    func series(_ k: NW5GraphKind) -> WMSeries { k == .cpu ? cpu : (k == .memory ? memory : down) }
}

enum NW5Graph {
    /// The value shown big on the tile.
    static func label(_ k: NW5GraphKind, latest: Double?) -> String {
        guard let v = latest else { return "–" }
        return k == .network ? NetworkWidgetModel.rate(v) : NW.percent(v)
    }

    /// Network lines share one scale (at least 50 kB/s, so a quiet connection doesn't look busy).
    static let networkFloor: Double = 50_000

    /// Average and peak of a series' values (nil when empty).
    static func stats(_ values: [Double]) -> (avg: Double, peak: Double)? {
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count), values.max() ?? 0)
    }

    static func sample(_ k: NW5GraphKind) -> (main: [Double], second: [Double]) {
        switch k {
        case .cpu: return (WMSeries.sample(base: 0.32, swing: 0.3), [])
        case .memory: return (WMSeries.sample(base: 0.58, swing: 0.08, seed: 3), [])
        case .network: return (WMSeries.sample(base: 0.4, swing: 0.5, seed: 8).map { $0 * 2_400_000 },
                               WMSeries.sample(base: 0.2, swing: 0.3, seed: 1).map { $0 * 500_000 })
        }
    }
}

struct GraphWidget: View {
    let ctx: WidgetContext
    let kind: NW5GraphKind
    @ObservedObject var m = NW5GraphModel.shared

    var body: some View {
        let _ = m.tick
        let s = ctx.size
        let series = m.series(kind)
        let demo = NW5Graph.sample(kind)
        let main = ctx.interactive ? series.values : demo.main
        let second = ctx.interactive ? m.up.values : demo.second
        let latest = main.last
        let top = kind == .network ? max(NW5Graph.networkFloor, (main + second).max() ?? 0) : 1
        let color = kind == .network ? ctx.accent : NW.load(latest ?? 0, base: ctx.accent)
        ZStack(alignment: .topLeading) {
            WMLive(interactive: ctx.interactive, fps: 10) { f in
                let p = ctx.interactive ? series.progress(at: f.date) : 1
                ZStack {
                    WMSparkline(values: main.map { min(1, $0 / top) }, scroll: p, color: color, capacity: NW5GraphModel.capacity)
                    if kind == .network {
                        WMSparkline(values: second.map { min(1, $0 / top) }, scroll: p, color: .secondary, capacity: NW5GraphModel.capacity, line: 1, fill: false)
                    }
                }
            }
            .padding(.top, s * 0.3)
            .padding(.bottom, s * 0.04)
            HStack(spacing: s * 0.05) {
                Image(systemName: kind.symbol).font(.system(size: s * 0.13, weight: .bold)).foregroundStyle(ctx.accent)
                Text(kind.short).font(.system(size: s * 0.14, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                let v = NW5Graph.label(kind, latest: latest)
                Text(v)
                    .font(.system(size: s * 0.18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .wmRoll(v)
            }
            .padding(.horizontal, s * 0.1)
            .padding(.top, s * 0.08)
        }
        .tile(width: s * 1.6, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { m.acquire(kind) }, stop: { m.release(kind) })
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title) graph, now \(NW5Graph.label(kind, latest: latest))")
    }
}

struct GraphWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Activity Monitor") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
    }
}

struct GraphWidgetPopover: View {
    let ctx: WidgetContext
    let kind: NW5GraphKind
    @ObservedObject var m = NW5GraphModel.shared

    var body: some View {
        let _ = m.tick
        let demo = NW5Graph.sample(kind)
        let main = ctx.interactive ? m.series(kind).values : demo.main
        let second = ctx.interactive ? m.up.values : demo.second
        let top = kind == .network ? max(NW5Graph.networkFloor, (main + second).max() ?? 0) : 1
        let st = NW5Graph.stats(main)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader(kind.title, symbol: kind.symbol)
            ZStack {
                WMSparkline(values: main.map { min(1, $0 / top) }, scroll: 1, color: ctx.accent, capacity: NW5GraphModel.capacity, line: 1.8)
                if kind == .network {
                    WMSparkline(values: second.map { min(1, $0 / top) }, scroll: 1, color: .secondary, capacity: NW5GraphModel.capacity, line: 1.2, fill: false)
                }
            }
            .frame(height: 90)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            if let st {
                nwRow("Now", NW5Graph.label(kind, latest: main.last))
                nwRow("Average, last 80 s", NW5Graph.label(kind, latest: st.avg))
                nwRow("Peak", NW5Graph.label(kind, latest: st.peak))
                if kind == .network { nwRow("Upload", NW5Graph.label(kind, latest: second.last)) }
            } else {
                Text("Collecting samples…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            nwAction("Open Activity Monitor", symbol: "waveform.path.ecg") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
        }
        .nwPopover(width: 280)
        .nwLifecycle(ctx, start: { m.acquire(kind) }, stop: { m.release(kind) })
    }
}

// MARK: - Forecast

enum NW5Forecast {
    /// The hours the tile shows: from the current hour on, at most `count`.
    static func upcoming(_ hours: [WMHour], now: Date, count: Int = 4) -> [WMHour] {
        Array(hours.filter { $0.time.addingTimeInterval(3600) > now }.prefix(count))
    }

    /// "14" for 14:00 in the city's local hours of the reading.
    static func hourLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "HH"
        return f.string(from: d)
    }

    static func weekday(_ d: Date, now: Date) -> String {
        if appCalendar.isDate(d, inSameDayAs: now) { return "Today" }
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "EEE"
        return f.string(from: d)
    }

    static func temp(_ v: Double) -> String { "\(Int(v.rounded()))°" }
}

struct ForecastWidget: View {
    let ctx: WidgetContext
    @ObservedObject var weather = WeatherModel.shared
    private var city: String { ctx.config["city"] ?? "Oslo" }

    var body: some View {
        let now = Date()
        let r = ctx.interactive ? weather.reading(for: city) : WMWeatherFeed.sample(now: now)
        let s = ctx.size
        let kind = WMWeatherKind.from(code: r?.code ?? 3)
        let hours = NW5Forecast.upcoming(r?.hourly ?? [], now: now, count: 4)
        let temp = r.map { NW5Forecast.temp($0.temp) } ?? "–"
        HStack(spacing: s * 0.1) {
            VStack(spacing: s * 0.01) {
                WMLive(interactive: ctx.interactive, fps: 12, ambient: true) { f in
                    WMWeatherIcon(kind: kind, isDay: r?.isDay ?? true, t: f.t, animating: f.animating)
                }
                .frame(width: s * 0.46, height: s * 0.46)
                Text(temp).font(.system(size: s * 0.26, weight: .semibold, design: .rounded)).wmRoll(temp)
            }
            .frame(width: s * 0.62)
            Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 1, height: s * 0.6)
            if hours.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(city).font(.system(size: s * 0.2, weight: .semibold))
                    Text(r == nil ? "Loading the forecast…" : kind.words).font(.system(size: s * 0.15)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            } else {
                ForEach(hours, id: \.time) { h in
                    VStack(spacing: s * 0.02) {
                        Text(NW5Forecast.hourLabel(h.time)).font(.system(size: s * 0.14, weight: .medium)).foregroundStyle(.secondary)
                        Image(systemName: WeatherModel.symbol(h.code)).symbolRenderingMode(.multicolor).font(.system(size: s * 0.22))
                        Text(NW5Forecast.temp(h.temp)).font(.system(size: s * 0.16, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, s * 0.1)
        .tile(width: s * 2.6, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(r.map { "Forecast for \(city): \(NW5Forecast.temp($0.temp)), \(kind.words)" } ?? "Forecast for \(city), loading")
    }
}

struct ForecastWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Change City…") {
            if let city = promptText("Which city?", message: "The forecast is fetched from Open-Meteo.", value: ctx.config["city"] ?? "Oslo") {
                ctx.setConfig("city", city)
            }
        }
        Button("Refresh") { WeatherModel.shared.refresh(city: ctx.config["city"] ?? "Oslo", force: true) }
        Button("Open Weather") { NW.openApp("/System/Applications/Weather.app") }
    }
}

struct ForecastWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var weather = WeatherModel.shared

    var body: some View {
        let now = Date()
        let city = ctx.config["city"] ?? "Oslo"
        let r = ctx.interactive ? weather.reading(for: city) : WMWeatherFeed.sample(now: now)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader(city, symbol: "cloud.sun.rain", refresh: ctx.interactive ? { weather.refresh(city: city, force: true) } : nil)
            if let r, !r.daily.isEmpty {
                let lo = r.daily.map(\.low).min() ?? 0, hi = r.daily.map(\.high).max() ?? 1
                VStack(spacing: 5) {
                    ForEach(Array(r.daily.enumerated()), id: \.offset) { _, d in
                        HStack(spacing: 8) {
                            Text(NW5Forecast.weekday(d.date, now: now)).font(.system(size: 12, weight: .medium)).frame(width: 40, alignment: .leading)
                            Image(systemName: WeatherModel.symbol(d.code)).symbolRenderingMode(.multicolor).frame(width: 20)
                            Text(d.precip >= 20 ? "\(Int(d.precip)) %" : "").font(.system(size: 10)).foregroundStyle(.blue).frame(width: 30, alignment: .trailing)
                            Text(NW5Forecast.temp(d.low)).foregroundStyle(.secondary).monospacedDigit().frame(width: 28, alignment: .trailing)
                            WMRangeBar(low: d.low, high: d.high, min: lo, max: hi, color: ctx.accent).frame(height: 5)
                            Text(NW5Forecast.temp(d.high)).monospacedDigit().frame(width: 28, alignment: .leading)
                        }
                        .font(.system(size: 12))
                    }
                }
                Divider()
                if let w = r.wind { nwRow("Wind", "\(NW.number(w, decimals: 0)) km/h" + (r.windDirection.map { " " + WMWeatherFeed.compass($0) } ?? "")) }
                if let f = r.feelsLike { nwRow("Feels like", NW5Forecast.temp(f)) }
                if let t = r.daily.first, let up = t.sunrise, let down = t.sunset {
                    nwRow("Sun", "\(NW5Forecast.hourLabel(up)):\(NW5Forecast.minuteLabel(up)) – \(NW5Forecast.hourLabel(down)):\(NW5Forecast.minuteLabel(down))")
                }
                if let uv = r.daily.first?.uv { nwRow("UV index today", NW.number(uv, decimals: 0)) }
            } else {
                Text("Loading the forecast…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            nwAction("Open Weather", symbol: "cloud.sun") { NW.openApp("/System/Applications/Weather.app") }
        }
        .nwPopover(width: 320)
    }
}

extension NW5Forecast {
    static func minuteLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "mm"
        return f.string(from: d)
    }
}

/// The span from `low` to `high` inside the week's range.
struct WMRangeBar: View {
    let low: Double, high: Double, min: Double, max: Double
    let color: Color

    var body: some View {
        GeometryReader { g in
            let span = Swift.max(0.001, max - min)
            let x0 = CGFloat((low - min) / span) * g.size.width
            let x1 = CGFloat((high - min) / span) * g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: Swift.max(5, x1 - x0))
                    .offset(x: x0)
            }
        }
    }
}

// MARK: - Agenda

enum NW5Agenda {
    /// Today's meetings that still matter: not all-day, not cancelled, not over, in order.
    static func today(_ all: [OutlookWidgetMeeting], now: Date, calendar: Calendar = appCalendar) -> [OutlookWidgetMeeting] {
        all.filter { m in
            guard !m.isAllDay, !m.canceled, m.end > now else { return false }
            return m.start <= now || calendar.isDate(m.start, inSameDayAs: now)
        }
        .sorted { $0.start < $1.start }
    }

    /// The ring's fill and the words inside it. A meeting more than an hour away reads as a full ring; the ring
    /// drains towards the start. A meeting in progress fills up as it goes.
    static func ring(_ m: OutlookWidgetMeeting?, now: Date) -> (fraction: Double, text: String, unit: String) {
        guard let m else { return (0, "✓", "") }
        if m.start <= now {
            let total = max(60, m.end.timeIntervalSince(m.start))
            return (min(1, max(0, now.timeIntervalSince(m.start) / total)), "now", "")
        }
        let mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
        if mins >= 60 {
            let h = mins / 60
            return (1, h >= 10 ? "9+" : "\(h)", "h")
        }
        return (Double(mins) / 60, "\(max(1, mins))", "min")
    }

    /// The hour window a timeline covers: 8–20 by default, wider when meetings fall outside.
    static func window(_ ms: [OutlookWidgetMeeting], calendar: Calendar = appCalendar) -> ClosedRange<Int> {
        var lo = 8, hi = 20
        for m in ms {
            lo = min(lo, calendar.component(.hour, from: m.start))
            let e = calendar.component(.hour, from: m.end) + (calendar.component(.minute, from: m.end) > 0 ? 1 : 0)
            hi = max(hi, calendar.isDate(m.end, inSameDayAs: m.start) ? e : 24)
        }
        return max(0, lo)...min(24, max(hi, lo + 4))
    }

    /// Position of a moment inside the window, 0…1.
    static func position(_ d: Date, window: ClosedRange<Int>, calendar: Calendar = appCalendar) -> Double {
        let h = Double(calendar.component(.hour, from: d)) + Double(calendar.component(.minute, from: d)) / 60
        return min(1, max(0, (h - Double(window.lowerBound)) / Double(window.upperBound - window.lowerBound)))
    }

    static var calendarDenied: Bool {
        let st = EKEventStore.authorizationStatus(for: .event)
        return st == .denied || st == .restricted
    }
    static let privacyURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"

    static func sample(now: Date) -> [OutlookWidgetMeeting] {
        func at(_ m: Int, _ len: Int, _ title: String, _ c: Color) -> OutlookWidgetMeeting {
            let s = now.addingTimeInterval(Double(m) * 60)
            return OutlookWidgetMeeting(id: title, title: title, start: s, end: s.addingTimeInterval(Double(len) * 60), color: c, location: nil, joinURL: nil)
        }
        return [at(-120, 45, "Standup", .green), at(25, 30, "Design review", .blue), at(120, 60, "Customer call", .purple)]
    }
}

final class NW5AgendaModel: ObservableObject {
    static let shared = NW5AgendaModel()
    @Published private(set) var tick = 0
    private lazy var sampler = NWSampler(interval: 60, tick: { [weak self] in self?.reload() })
    private init() {}

    func acquire() { sampler.acquire() }
    func release() { sampler.release() }

    func reload() {
        OutlookWidgetAgenda.shared.reload()
        tick += 1
    }
}

struct AgendaWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = NW5AgendaModel.shared
    @ObservedObject var agenda = OutlookWidgetAgenda.shared

    var body: some View {
        let _ = model.tick
        let authorized = ctx.interactive ? EKEventStore.authorizationStatus(for: .event) == .fullAccess : true
        let s = ctx.size
        Group {
            if !authorized {
                HStack(spacing: s * 0.12) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: s * 0.32)).foregroundStyle(ctx.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Agenda").font(.system(size: s * 0.2, weight: .semibold))
                        Text("Click to allow Calendars").font(.system(size: s * 0.15)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .padding(.horizontal, s * 0.14)
            } else {
                VisibleTimeline(.everyMinute) { tl in content(now: ctx.interactive ? tl.date : Date()) }
            }
        }
        .tile(width: s * 2.4, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture {
            guard ctx.interactive else { return }
            if authorized { ctx.openPopover() } else if NW5Agenda.calendarDenied { NW.openURL(NW5Agenda.privacyURL) } else { CalendarModel.shared.requestAccess() }
        }
    }

    private func content(now: Date) -> some View {
        let s = ctx.size
        let all = ctx.interactive ? agenda.upcoming : NW5Agenda.sample(now: now)
        let todays = NW5Agenda.today(all, now: now)
        let next = todays.first
        let r = NW5Agenda.ring(next, now: now)
        let win = NW5Agenda.window(todays)
        let tint = next?.color ?? ctx.accent
        return HStack(spacing: s * 0.12) {
            ZStack {
                WMRing(fraction: r.fraction, color: tint, lineWidth: s * 0.07)
                VStack(spacing: -1) {
                    Text(r.text).font(.system(size: s * (r.text.count > 2 ? 0.17 : 0.22), weight: .bold, design: .rounded)).monospacedDigit().wmRoll(r.text)
                    if !r.unit.isEmpty { Text(r.unit).font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary) }
                }
            }
            .frame(width: s * 0.66, height: s * 0.66)
            VStack(alignment: .leading, spacing: s * 0.03) {
                Text(next?.title ?? "Nothing more today").font(.system(size: s * 0.2, weight: .semibold)).lineLimit(1)
                Text(next.map { Self.range($0) } ?? "Enjoy the quiet").font(.system(size: s * 0.15)).foregroundStyle(.secondary).lineLimit(1)
                timeline(todays, window: win, now: now, tint: tint)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s * 0.12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(next.map { "Agenda. Next: \($0.title), \(Self.range($0))" } ?? "Agenda. No more meetings today")
    }

    private func timeline(_ ms: [OutlookWidgetMeeting], window: ClosedRange<Int>, now: Date, tint: Color) -> some View {
        let s = ctx.size
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                ForEach(ms) { m in
                    let a = NW5Agenda.position(m.start, window: window), b = NW5Agenda.position(m.end, window: window)
                    Capsule().fill(m.color.opacity(0.9))
                        .frame(width: max(3, (b - a) * g.size.width))
                        .offset(x: a * g.size.width)
                }
                Capsule().fill(Color.primary).frame(width: 2, height: g.size.height * 1.8)
                    .offset(x: NW5Agenda.position(now, window: window) * g.size.width - 1)
            }
        }
        .frame(height: s * 0.07)
        .padding(.top, s * 0.02)
    }

    private static func range(_ m: OutlookWidgetMeeting) -> String {
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "HH:mm"
        return "\(f.string(from: m.start)) – \(f.string(from: m.end))"
    }
}

struct AgendaWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Calendar") { NW.openApp("/System/Applications/Calendar.app") }
        Button("Refresh") { NW5AgendaModel.shared.reload() }
    }
}

struct AgendaWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var agenda = OutlookWidgetAgenda.shared

    var body: some View {
        let now = Date()
        let all = ctx.interactive ? agenda.upcoming : NW5Agenda.sample(now: now)
        let groups = OutlookWidgetAgenda.byDay(all.filter { !$0.canceled }, now: now).prefix(3)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Agenda", symbol: "calendar.day.timeline.left", refresh: ctx.interactive ? { NW5AgendaModel.shared.reload() } : nil)
            if groups.isEmpty {
                Text("No meetings in the next days.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(Array(groups), id: \.day) { g in
                Text(g.day, format: .dateTime.weekday(.wide).day().month(.abbreviated).locale(appLocale))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(g.meetings.prefix(6)) { m in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(m.color).frame(width: 3, height: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(m.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(m.isAllDay ? "All day" : NW5Forecast.hourLabel(m.start) + ":" + NW5Forecast.minuteLabel(m.start) + " – " + NW5Forecast.hourLabel(m.end) + ":" + NW5Forecast.minuteLabel(m.end))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if let url = m.joinURL, ctx.interactive {
                            Button("Join") { MeetingLink.open(url) }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.green)
                        }
                    }
                }
            }
            nwAction("Open Calendar", symbol: "calendar") { NW.openApp("/System/Applications/Calendar.app") }
        }
        .nwPopover(width: 300)
    }
}
