import AppKit
import EventKit
import SwiftUI

// New widgets, part 8: Wind (a compass), Binary Clock and Week Strip (the next seven days with meeting dots).
// Registered in NewWidgets5.swift.

// MARK: - Wind

struct WindWidget: View {
    let ctx: WidgetContext
    @ObservedObject var weather = WeatherModel.shared
    private var city: String { ctx.config["city"] ?? "Oslo" }

    var body: some View {
        let r = ctx.interactive ? weather.reading(for: city) : WMWeatherFeed.sample()
        let s = ctx.size
        let dir = r?.windDirection ?? 0
        let speed = r?.wind.map { NW.number($0, decimals: 0) } ?? "–"
        WMLive(interactive: ctx.interactive, fps: 15, ambient: true) { f in
            // The needle shows where the wind comes from and sways a little while the tile is awake.
            let sway = f.animating ? sin(f.t * 1.7) * 4 + sin(f.t * 0.9) * 2 : 0
            ZStack {
                Circle().stroke(Color.primary.opacity(0.18), lineWidth: 1).padding(s * 0.1)
                ForEach(0..<8, id: \.self) { i in
                    Capsule().fill(Color.primary.opacity(i % 2 == 0 ? 0.45 : 0.2)).frame(width: 1, height: s * (i % 2 == 0 ? 0.07 : 0.04))
                        .offset(y: -s * 0.4).rotationEffect(.degrees(Double(i) * 45))
                }
                Text("N").font(.system(size: s * 0.11, weight: .bold)).foregroundStyle(.secondary).offset(y: -s * 0.27)
                Image(systemName: "location.north.fill")
                    .font(.system(size: s * 0.2))
                    .foregroundStyle(ctx.accent)
                    .offset(y: -s * 0.1)
                    .rotationEffect(.degrees(dir + 180 + sway))
                    .animation(WMMotion.reduceMotion ? nil : .smooth(duration: 0.8), value: dir)
                VStack(spacing: 0) {
                    Text(speed).font(.system(size: s * 0.19, weight: .semibold, design: .rounded)).monospacedDigit().wmRoll(speed)
                    Text("km/h").font(.system(size: s * 0.1)).foregroundStyle(.secondary)
                }
                .offset(y: s * 0.12)
            }
        }
        .nwTileSquare(ctx)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(r?.wind.map { "Wind in \(city): \(NW.number($0, decimals: 0)) kilometres per hour from \(WMWeatherFeed.compass(dir))" } ?? "Wind in \(city), loading")
    }
}

struct WindWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Change City…") {
            if let c = promptText("Which city?", message: "Wind is fetched from Open-Meteo.", value: ctx.config["city"] ?? "Oslo") { ctx.setConfig("city", c) }
        }
        Button("Refresh") { WeatherModel.shared.refresh(city: ctx.config["city"] ?? "Oslo", force: true) }
    }
}

struct WindWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var weather = WeatherModel.shared
    var body: some View {
        let city = ctx.config["city"] ?? "Oslo"
        let r = ctx.interactive ? weather.reading(for: city) : WMWeatherFeed.sample()
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Wind in \(city)", symbol: "wind", refresh: ctx.interactive ? { weather.refresh(city: city, force: true) } : nil)
            if let r, let w = r.wind {
                nwRow("Speed", "\(NW.number(w, decimals: 0)) km/h (\(NW.number(w / 3.6, decimals: 0)) m/s)")
                if let d = r.windDirection { nwRow("From", "\(WMWeatherFeed.compass(d)), \(Int(d.rounded()))°") }
                if let f = r.feelsLike { nwRow("Feels like", NW5Forecast.temp(f)) }
                nwRow("Now", WMWeatherKind.from(code: r.code).words)
            } else {
                Text("Loading…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .nwPopover(width: 240)
    }
}

// MARK: - Binary Clock

enum NW5Binary {
    /// Bits (top = 8) of one decimal digit, `rows` tall.
    static func bits(_ digit: Int, rows: Int = 4) -> [Bool] { (0..<rows).reversed().map { digit & (1 << $0) != 0 } }
    /// The six digits of HHMMSS.
    static func digits(_ p: NW5Clock.Parts) -> [Int] { [p.hour / 10, p.hour % 10, p.minute / 10, p.minute % 10, p.second / 10, p.second % 10] }
}

struct BinaryClockWidget: View {
    let ctx: WidgetContext

    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1)) { tl in
            let p = NW5Clock.parts(tl.date, h24: NW5Clock.use24h(ctx.config))
            let d = NW5Binary.digits(p)
            let s = ctx.size
            let dot = s * 0.115
            HStack(spacing: s * 0.07) {
                ForEach(0..<6, id: \.self) { c in
                    VStack(spacing: s * 0.045) {
                        ForEach(Array(NW5Binary.bits(d[c], rows: c % 2 == 0 ? (c == 0 ? 2 : (c == 2 || c == 4 ? 3 : 4)) : 4).enumerated()), id: \.offset) { _, on in
                            Circle().fill(on ? ctx.accent : Color.primary.opacity(0.12)).frame(width: dot, height: dot)
                                .shadow(color: on ? ctx.accent.opacity(0.6) : .clear, radius: dot * 0.4)
                                .animation(.easeInOut(duration: 0.25), value: on)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    if c == 1 || c == 3 { Spacer().frame(width: s * 0.01) }
                }
            }
            .padding(.vertical, s * 0.14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Binary clock, \(NW5Clock.two(p.hour)):\(NW5Clock.two(p.minute)):\(NW5Clock.two(p.second))")
        }
        .nwTile(ctx, width: 1.4)
    }
}

// MARK: - Week Strip

enum NW5Week {
    /// Days from `start`, with how many (non-cancelled, timed or all-day) meetings fall on each.
    static func days(_ ms: [OutlookWidgetMeeting], start: Date, count: Int = 7, calendar: Calendar = appCalendar) -> [(date: Date, meetings: Int)] {
        let first = calendar.startOfDay(for: start)
        return (0..<count).compactMap { i in
            guard let d = calendar.date(byAdding: .day, value: i, to: first), let next = calendar.date(byAdding: .day, value: 1, to: d) else { return nil }
            let n = ms.filter { !$0.canceled && $0.start < next && $0.end > d }.count
            return (d, n)
        }
    }

    static func sample(now: Date) -> [OutlookWidgetMeeting] {
        let day = Calendar.current.startOfDay(for: now)
        func m(_ d: Int, _ h: Int) -> OutlookWidgetMeeting {
            let s = day.addingTimeInterval(Double(d) * 86400 + Double(h) * 3600)
            return OutlookWidgetMeeting(id: "\(d)-\(h)", title: "m", start: s, end: s.addingTimeInterval(1800), color: .blue, location: nil, joinURL: nil)
        }
        return [m(0, 14), m(0, 16), m(1, 9), m(2, 10), m(2, 11), m(2, 15), m(2, 16), m(4, 13), m(5, 12)]
    }
}

struct WeekStripWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = NW5AgendaModel.shared
    @ObservedObject var agenda = OutlookWidgetAgenda.shared

    var body: some View {
        let _ = model.tick
        let now = Date()
        let authorized = ctx.interactive ? EKEventStore.authorizationStatus(for: .event) == .fullAccess : true
        let all = ctx.interactive ? agenda.upcoming : NW5Week.sample(now: now)
        let days = NW5Week.days(all, start: now)
        let s = ctx.size
        Group {
            if !authorized {
                HStack(spacing: s * 0.1) {
                    Image(systemName: "calendar").font(.system(size: s * 0.3)).foregroundStyle(ctx.accent)
                    Text("Click to allow Calendars").font(.system(size: s * 0.16)).foregroundStyle(.secondary).lineLimit(2)
                }
            } else {
                HStack(spacing: s * 0.05) {
                    ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                        let today = i == 0
                        VStack(spacing: s * 0.03) {
                            Text(NW5Week.letter(d.date)).font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary)
                            Text(String(appCalendar.component(.day, from: d.date)))
                                .font(.system(size: s * 0.17, weight: .semibold, design: .rounded)).monospacedDigit()
                                .frame(width: s * 0.27, height: s * 0.27)
                                .background(Circle().fill(today ? ctx.accent : Color.clear))
                                .foregroundStyle(today ? Color.white : Color.primary)
                            HStack(spacing: 1.5) {
                                ForEach(0..<min(3, d.meetings), id: \.self) { _ in Circle().fill(ctx.accent).frame(width: s * 0.05, height: s * 0.05) }
                            }
                            .frame(height: s * 0.05)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, s * 0.1)
        .tile(width: s * 2.4, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture {
            guard ctx.interactive else { return }
            if authorized { ctx.openPopover() } else if NW5Agenda.calendarDenied { NW.openURL(NW5Agenda.privacyURL) } else { CalendarModel.shared.requestAccess() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Week strip: " + days.map { "\(NW5Week.letter($0.date)) \(appCalendar.component(.day, from: $0.date)), \($0.meetings) meetings" }.joined(separator: "; "))
    }
}

extension NW5Week {
    static func letter(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = appLocale
        f.dateFormat = "EEEEE"
        return f.string(from: d)
    }
}

struct WeekStripWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Calendar") { NW.openApp("/System/Applications/Calendar.app") }
        Button("Refresh") { NW5AgendaModel.shared.reload() }
    }
}

struct WeekStripWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var agenda = OutlookWidgetAgenda.shared
    var body: some View {
        let now = Date()
        let all = ctx.interactive ? agenda.upcoming : NW5Week.sample(now: now)
        let days = NW5Week.days(all, start: now)
        let peak = max(1, days.map(\.meetings).max() ?? 1)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Next 7 days", symbol: "calendar")
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                HStack(spacing: 8) {
                    Text(i == 0 ? "Today" : NW5Forecast.weekday(d.date, now: now)).font(.system(size: 12, weight: i == 0 ? .semibold : .regular)).frame(width: 44, alignment: .leading)
                    nwBar(Double(d.meetings) / Double(peak), color: ctx.accent)
                    Text("\(d.meetings)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing).font(.system(size: 12))
                }
            }
            nwAction("Open Calendar", symbol: "calendar") { NW.openApp("/System/Applications/Calendar.app") }
        }
        .nwPopover(width: 260)
    }
}
