import AppKit
import SwiftUI

// New widgets, part 5 (the "CoolDock gap" set, docs/research/cooldock-widgets.md). This file registers all of parts
// 5 to 7 and holds the clocks: Ring Clock, Pixel Clock, Overlap Clock and Year Dots. NewWidgets6.swift has the
// graphs, Forecast and Agenda; NewWidgets7.swift the wellness widgets, Soundscape and Quick Search.
// Motion comes from WidgetMotion.swift (rolling digits, smooth rings); none of it runs in gallery previews until hovered.

enum NewWidgets5 {
    static let specs: [WidgetSpec] = [
        // Clocks and time
        WidgetSpec(raw: "ringClock", title: "Ring Clock", symbol: "circle.circle", category: "Time & Calendar", hasPopover: true),
        WidgetSpec(raw: "pixelClock", title: "Pixel Clock", symbol: "circle.grid.3x3.fill", category: "Time & Calendar", widthFactor: 1.8),
        WidgetSpec(raw: "overlapClock", title: "Overlap Clock", symbol: "textformat.123", category: "Time & Calendar", widthFactor: 1.5),
        WidgetSpec(raw: "yearDots", title: "Year Dots", symbol: "circle.grid.cross", category: "Time & Calendar", widthFactor: 1.8, hasPopover: true),
        WidgetSpec(raw: "forecast", title: "Forecast", symbol: "cloud.sun.rain", category: "Time & Calendar", widthFactor: 2.6, hasPopover: true),
        WidgetSpec(raw: "binaryClock", title: "Binary Clock", symbol: "01.square", category: "Time & Calendar", widthFactor: 1.4),
        WidgetSpec(raw: "weekStrip", title: "Week Strip", symbol: "calendar", category: "Time & Calendar", widthFactor: 2.4, hasPopover: true),
        WidgetSpec(raw: "wind", title: "Wind", symbol: "wind", category: "Time & Calendar", hasPopover: true),
        WidgetSpec(raw: "agenda", title: "Agenda", symbol: "calendar.day.timeline.left", category: "Time & Calendar", widthFactor: 2.4, hasPopover: true),
        // Mac: graphs
        WidgetSpec(raw: "cpuGraph", title: "CPU Graph", symbol: "chart.xyaxis.line", category: "Mac", widthFactor: 1.6, hasPopover: true),
        WidgetSpec(raw: "memGraph", title: "Memory Graph", symbol: "memorychip.fill", category: "Mac", widthFactor: 1.6, hasPopover: true),
        WidgetSpec(raw: "netGraph", title: "Network Graph", symbol: "wave.3.right", category: "Mac", widthFactor: 1.6, hasPopover: true),
        // Wellness and focus
        WidgetSpec(raw: "posture", title: "Posture", symbol: "figure.stand", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "breathe", title: "Breathe", symbol: "wind", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "habits", title: "Habit Tracker", symbol: "flame", category: "Productivity", widthFactor: 1.5, hasPopover: true),
        WidgetSpec(raw: "metronome", title: "Metronome", symbol: "metronome", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "soundscape", title: "Soundscape", symbol: "waveform", category: "Productivity", widthFactor: 1.4, hasPopover: true),
        // Files
        WidgetSpec(raw: "quickSearch", title: "Quick Search", symbol: "magnifyingglass", category: "Files & Content", hasPopover: true, hoverLabel: true),
    ]

    @ViewBuilder static func view(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "ringClock": RingClockWidget(ctx: ctx)
        case "pixelClock": PixelClockWidget(ctx: ctx)
        case "overlapClock": OverlapClockWidget(ctx: ctx)
        case "yearDots": YearDotsWidget(ctx: ctx)
        case "forecast": ForecastWidget(ctx: ctx)
        case "agenda": AgendaWidget(ctx: ctx)
        case "binaryClock": BinaryClockWidget(ctx: ctx)
        case "weekStrip": WeekStripWidget(ctx: ctx)
        case "wind": WindWidget(ctx: ctx)
        case "cpuGraph": GraphWidget(ctx: ctx, kind: .cpu)
        case "memGraph": GraphWidget(ctx: ctx, kind: .memory)
        case "netGraph": GraphWidget(ctx: ctx, kind: .network)
        case "posture": PostureWidget(ctx: ctx)
        case "breathe": BreatheWidget(ctx: ctx)
        case "habits": HabitsWidget(ctx: ctx)
        case "metronome": MetronomeWidget(ctx: ctx)
        case "soundscape": SoundscapeWidget(ctx: ctx)
        case "quickSearch": QuickSearchWidget(ctx: ctx)
        default: AppWidgets.view(raw, ctx: ctx)
        }
    }

    @ViewBuilder static func menu(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "pixelClock", "overlapClock", "ringClock": ClockHoursMenu(ctx: ctx)
        case "forecast": ForecastWidgetMenu(ctx: ctx)
        case "agenda": AgendaWidgetMenu(ctx: ctx)
        case "weekStrip": WeekStripWidgetMenu(ctx: ctx)
        case "wind": WindWidgetMenu(ctx: ctx)
        case "cpuGraph", "memGraph", "netGraph": GraphWidgetMenu(ctx: ctx)
        case "posture": PostureWidgetMenu(ctx: ctx)
        case "breathe": BreatheWidgetMenu(ctx: ctx)
        case "habits": HabitsWidgetMenu(ctx: ctx)
        case "metronome": MetronomeWidgetMenu(ctx: ctx)
        case "soundscape": SoundscapeWidgetMenu(ctx: ctx)
        default: AppWidgets.menu(raw, ctx: ctx)
        }
    }

    @ViewBuilder static func popover(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "ringClock": RingClockWidgetPopover(ctx: ctx)
        case "yearDots": YearDotsWidgetPopover(ctx: ctx)
        case "forecast": ForecastWidgetPopover(ctx: ctx)
        case "agenda": AgendaWidgetPopover(ctx: ctx)
        case "weekStrip": WeekStripWidgetPopover(ctx: ctx)
        case "wind": WindWidgetPopover(ctx: ctx)
        case "cpuGraph": GraphWidgetPopover(ctx: ctx, kind: .cpu)
        case "memGraph": GraphWidgetPopover(ctx: ctx, kind: .memory)
        case "netGraph": GraphWidgetPopover(ctx: ctx, kind: .network)
        case "posture": PostureWidgetPopover(ctx: ctx)
        case "breathe": BreatheWidgetPopover(ctx: ctx)
        case "habits": HabitsWidgetPopover(ctx: ctx)
        case "metronome": MetronomeWidgetPopover(ctx: ctx)
        case "soundscape": SoundscapeWidgetPopover(ctx: ctx)
        case "quickSearch": QuickSearchWidgetPopover(ctx: ctx)
        default: AppWidgets.popover(raw, ctx: ctx)
        }
    }

    /// Widgets without a context menu of their own.
    static let noMenu: Set<String> = Set(["yearDots", "quickSearch", "binaryClock"]).union(AppWidgets.noMenu)

    static func didRemove(_ raw: String, id: UUID) {
        switch raw {
        case "posture": NW5PostureModel.shared.forget(id)
        case "breathe": NW5BreatheModel.shared.forget(id)
        case "metronome": NW5MetronomeModel.shared.forget(id)
        case "soundscape": NW5SoundscapeModel.shared.forget(id)
        case "quickSearch": NW5SearchModel.shared.forget(id)
        default: AppWidgets.didRemove(raw, id: id)
        }
    }

    /// Gallery blurbs and what each needs (merged into WidgetGalleryCatalog.entries).
    static let gallery: [String: WidgetGalleryEntry] = [
        "ringClock": .init(blurb: "Hours, minutes and seconds as three rings that sweep around.", keywords: ["clock", "time", "rings", "activity", "analog"]),
        "pixelClock": .init(blurb: "The time in glowing dot-matrix digits.", keywords: ["clock", "time", "retro", "led", "digital", "dots"]),
        "overlapClock": .init(blurb: "Big hour and minute digits that overlap, in your accent colour.", keywords: ["clock", "time", "bold", "typography", "digital"]),
        "yearDots": .init(blurb: "The year as a grid of dots, one per day, filled up to today.", keywords: ["year", "progress", "days", "calendar", "dots", "time left"]),
        "forecast": .init(blurb: "The next hours of weather, and the coming days in the popover.", keywords: ["weather", "hourly", "rain", "temperature", "7 days", "week"],
                          need: .init(kind: .internet, name: "Internet",
                                      detail: "Not a macOS permission: it uses the same Open-Meteo request as the Weather tile, once every 15 minutes while it is on a dock.")),
        "agenda": .init(blurb: "Today's meetings on a timeline, with a ring counting down to the next one.", keywords: ["calendar", "meetings", "events", "schedule", "countdown", "day"],
                        need: .init(kind: .permission, name: "Calendars",
                                    detail: "macOS asks to read your calendars the first time you use it. Until you allow it, the tile says so.")),
        "binaryClock": .init(blurb: "The time in binary: rows of dots that light up.", keywords: ["clock", "time", "geek", "bcd", "dots"]),
        "weekStrip": .init(blurb: "The next seven days with a dot for each meeting.", keywords: ["calendar", "week", "days", "meetings", "busy"],
                           need: .init(kind: .permission, name: "Calendars",
                                       detail: "macOS asks to read your calendars the first time you use it. Until you allow it, the tile says so.")),
        "wind": .init(blurb: "Wind speed and direction as a compass needle.", keywords: ["weather", "compass", "breeze", "storm", "direction"],
                      need: .init(kind: .internet, name: "Internet",
                                  detail: "Not a macOS permission: it uses the same Open-Meteo request as the Weather tile, once every 15 minutes while it is on a dock.")),
        "cpuGraph": .init(blurb: "CPU load as a live line that scrolls.", keywords: ["cpu", "processor", "chart", "graph", "performance", "activity"]),
        "memGraph": .init(blurb: "Memory use as a live line that scrolls.", keywords: ["ram", "memory", "chart", "graph", "performance"]),
        "netGraph": .init(blurb: "Download and upload speed as a live line that scrolls.", keywords: ["network", "bandwidth", "chart", "graph", "traffic", "speed"]),
        "posture": .init(blurb: "Reminds you to sit up straight every half hour; tap to say you did.", keywords: ["sit", "back", "health", "ergonomics", "break", "reminder"]),
        "breathe": .init(blurb: "A circle that grows and shrinks to pace slow breathing.", keywords: ["breathing", "calm", "relax", "meditation", "box", "focus", "stress"]),
        "habits": .init(blurb: "Tick off a habit each day and watch the streak grow.", keywords: ["streak", "routine", "daily", "check", "goal", "track"]),
        "metronome": .init(blurb: "A steady beat with a swinging pendulum.", keywords: ["tempo", "bpm", "music", "practice", "beat", "click"]),
        "soundscape": .init(blurb: "Background sound for focus: rain, ocean, white, pink or brown noise.", keywords: ["noise", "focus", "rain", "ocean", "sleep", "ambient", "white noise", "background"]),
        "quickSearch": .init(blurb: "Type a name to find apps, files and folders with Spotlight.", keywords: ["spotlight", "find", "files", "apps", "launch", "search"]),
    ]
}

// MARK: - Shared clock helpers

enum NW5Clock {
    /// 24-hour unless the widget's menu says 12 (the app's locale is en_GB, which is 24-hour).
    static func use24h(_ cfg: [String: String]) -> Bool { cfg["hours"] != "12" }

    struct Parts: Equatable {
        var hour: Int      // as displayed (1-12 or 0-23)
        var minute: Int
        var second: Int
        var pm: Bool
    }

    static func parts(_ d: Date, h24: Bool, calendar: Calendar = appCalendar) -> Parts {
        let c = calendar.dateComponents([.hour, .minute, .second], from: d)
        let h = c.hour ?? 0
        let shown = h24 ? h : (h % 12 == 0 ? 12 : h % 12)
        return Parts(hour: shown, minute: c.minute ?? 0, second: c.second ?? 0, pm: h >= 12)
    }

    static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// Day of the year (1-based), days in that year, and the share elapsed (today counts as done at midnight).
    static func yearProgress(_ d: Date, calendar: Calendar = appCalendar) -> (day: Int, total: Int, fraction: Double) {
        let day = calendar.ordinality(of: .day, in: .year, for: d) ?? 1
        let total = calendar.range(of: .day, in: .year, for: d)?.count ?? 365
        return (day, total, Double(day) / Double(total))
    }

    /// Month rows for the Year Dots grid: (days in month, how many are done) for each month of `d`'s year.
    static func monthRows(_ d: Date, calendar: Calendar = appCalendar) -> [(days: Int, done: Int)] {
        let year = calendar.component(.year, from: d)
        let today = calendar.ordinality(of: .day, in: .year, for: d) ?? 1
        var out: [(Int, Int)] = []
        var before = 0
        for m in 1...12 {
            let first = calendar.date(from: DateComponents(year: year, month: m, day: 1)) ?? d
            let n = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
            out.append((n, min(n, max(0, today - before))))
            before += n
        }
        return out
    }
}

struct ClockHoursMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let h24 = NW5Clock.use24h(ctx.config)
        Button(h24 ? "Use 12-Hour Time" : "Use 24-Hour Time") { ctx.setConfig("hours", h24 ? "12" : nil) }
        Button("Open Clock") { NW.openApp("/System/Applications/Clock.app") }
    }
}

// MARK: - Ring Clock

struct RingClockWidget: View {
    let ctx: WidgetContext

    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1)) { tl in face(tl.date, size: ctx.size, interactive: ctx.interactive) }
            .nwTileSquare(ctx)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }

    private func face(_ d: Date, size s: CGFloat, interactive: Bool) -> some View {
        RingClockFace(date: d, size: s, accent: ctx.accent, h24: NW5Clock.use24h(ctx.config), showTime: true)
    }
}

/// Three concentric rings: seconds outside, minutes, hours inside. The seconds ring sweeps one step a second and
/// jumps back to empty without a reverse sweep at the minute.
struct RingClockFace: View {
    let date: Date
    let size: CGFloat
    let accent: Color
    let h24: Bool
    let showTime: Bool

    var body: some View {
        let p = NW5Clock.parts(date, h24: true)
        let s = size
        let lw = s * 0.05
        let hourFraction = (Double(p.hour % 12) + Double(p.minute) / 60) / 12
        let minuteFraction = (Double(p.minute) + Double(p.second) / 60) / 60
        let shown = NW5Clock.parts(date, h24: h24)
        let text = "\(h24 ? NW5Clock.two(shown.hour) : String(shown.hour)):\(NW5Clock.two(shown.minute))"
        ZStack {
            WMRing(fraction: Double(p.second + 1) / 60, color: accent, lineWidth: lw, glow: false, animates: p.second != 0)
                .padding(s * 0.07)
            WMRing(fraction: minuteFraction, color: accent.opacity(0.75), lineWidth: lw, glow: false)
                .padding(s * 0.07 + lw * 1.5)
            WMRing(fraction: hourFraction, color: accent.opacity(0.5), lineWidth: lw, glow: false)
                .padding(s * 0.07 + lw * 3)
            if showTime {
                Text(text)
                    .font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .wmRoll(text)
            }
        }
        .frame(width: s, height: s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ring clock, \(text)")
    }
}

struct RingClockWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1)) { tl in
            let y = NW5Clock.yearProgress(tl.date)
            VStack(spacing: 10) {
                RingClockFace(date: tl.date, size: 150, accent: ctx.accent, h24: NW5Clock.use24h(ctx.config), showTime: true)
                Text(tl.date, format: .dateTime.weekday(.wide).day().month(.wide).locale(appLocale)).font(.system(size: 13, weight: .semibold))
                nwRow("Week", String(appCalendar.component(.weekOfYear, from: tl.date)))
                nwRow("Day of the year", "\(y.day) of \(y.total)")
            }
        }
        .nwPopover(width: 230)
    }
}

extension View {
    /// Square tile.
    func nwTileSquare(_ ctx: WidgetContext) -> some View { tile(width: ctx.size, height: ctx.size, enabled: ctx.tiles) }
}

// MARK: - Pixel Clock

enum NW5Pixel {
    /// 5 x 7 dot-matrix digits, one row per entry, high bit on the left.
    static let glyphs: [[UInt8]] = [
        [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111],
        [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
        [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
    ]

    /// Is the dot at (column, row) lit for this digit? nil digit (a blank) lights nothing.
    static func lit(_ digit: Int?, col: Int, row: Int) -> Bool {
        guard let d = digit, (0...9).contains(d), (0..<5).contains(col), (0..<7).contains(row) else { return false }
        return glyphs[d][row] & (1 << UInt8(4 - col)) != 0
    }
}

struct PixelClockWidget: View {
    let ctx: WidgetContext

    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1)) { tl in
            let h24 = NW5Clock.use24h(ctx.config)
            let p = NW5Clock.parts(tl.date, h24: h24)
            let s = ctx.size
            HStack(spacing: s * 0.045) {
                PixelDigit(digit: !h24 && p.hour < 10 ? nil : p.hour / 10, pitch: pitch, color: ctx.accent)
                PixelDigit(digit: p.hour % 10, pitch: pitch, color: ctx.accent)
                VStack(spacing: pitch * 2) {
                    Circle().fill(ctx.accent).frame(width: pitch * 0.8, height: pitch * 0.8)
                    Circle().fill(ctx.accent).frame(width: pitch * 0.8, height: pitch * 0.8)
                }
                .opacity(p.second % 2 == 0 ? 1 : 0.25)
                .animation(.easeInOut(duration: 0.4), value: p.second % 2)
                PixelDigit(digit: p.minute / 10, pitch: pitch, color: ctx.accent)
                PixelDigit(digit: p.minute % 10, pitch: pitch, color: ctx.accent)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pixel clock, \(NW5Clock.two(p.hour)):\(NW5Clock.two(p.minute))")
        }
        .nwTile(ctx, width: 1.8)
    }

    private var pitch: CGFloat { ctx.size * 1.8 * 0.84 / 26 }
}

private struct PixelDigit: View {
    let digit: Int?
    let pitch: CGFloat
    let color: Color

    var body: some View {
        VStack(spacing: pitch * 0.25) {
            ForEach(0..<7, id: \.self) { row in
                HStack(spacing: pitch * 0.25) {
                    ForEach(0..<5, id: \.self) { col in
                        let on = NW5Pixel.lit(digit, col: col, row: row)
                        RoundedRectangle(cornerRadius: pitch * 0.2, style: .continuous)
                            .fill(on ? color : Color.primary.opacity(0.09))
                            .frame(width: pitch * 0.75, height: pitch * 0.75)
                            .animation(.easeInOut(duration: 0.3), value: on)
                    }
                }
            }
        }
    }
}

// MARK: - Overlap Clock

struct OverlapClockWidget: View {
    let ctx: WidgetContext

    var body: some View {
        VisibleTimeline(.everyMinute) { tl in
            let h24 = NW5Clock.use24h(ctx.config)
            let p = NW5Clock.parts(tl.date, h24: h24)
            let hh = h24 ? NW5Clock.two(p.hour) : String(p.hour), mm = NW5Clock.two(p.minute)
            let s = ctx.size
            VStack(spacing: 0) {
                HStack(spacing: -s * 0.1) {
                    Text(hh)
                        .foregroundStyle(ctx.accent.gradient)
                        .wmRoll(hh)
                    Text(mm)
                        .foregroundStyle(Color.primary.opacity(0.88))
                        .shadow(color: .black.opacity(0.18), radius: s * 0.03)
                        .wmRoll(mm)
                }
                .font(.system(size: s * 0.6, weight: .black, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(tl.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(appLocale))
                    .font(.system(size: s * 0.14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .offset(y: -s * 0.03)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clock, \(hh):\(mm)")
        }
        .nwTile(ctx, width: 1.5)
    }
}

// MARK: - Year Dots

struct YearDotsWidget: View {
    let ctx: WidgetContext

    var body: some View {
        VisibleTimeline(.periodic(from: .now, by: 1800)) { tl in
            let y = NW5Clock.yearProgress(tl.date)
            let s = ctx.size
            VStack(spacing: s * 0.05) {
                YearDotsGrid(date: tl.date, accent: ctx.accent, interactive: ctx.interactive)
                    .frame(height: s * 0.6)
                HStack {
                    Text(String(appCalendar.component(.year, from: tl.date))).foregroundStyle(.secondary)
                    Spacer()
                    Text(NW.percent(y.fraction)).monospacedDigit()
                }
                .font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, s * 0.12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Year progress: day \(y.day) of \(y.total), \(NW.percent(y.fraction))")
        }
        .nwTile(ctx, width: 1.8)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }
}

/// One row per month, one dot per day: done days in the accent colour, today breathing, the rest faint.
struct YearDotsGrid: View {
    let date: Date
    let accent: Color
    var interactive = true

    var body: some View {
        let rows = NW5Clock.monthRows(date)
        let today = appCalendar.ordinality(of: .day, in: .year, for: date) ?? 1
        WMLive(interactive: interactive, fps: 12, ambient: true) { f in
            Canvas { c, size in
                let cols = 31
                let pitch = min(size.width / CGFloat(cols), size.height / 12)
                let d = pitch * 0.62
                let x0 = (size.width - pitch * CGFloat(cols)) / 2, y0 = (size.height - pitch * 12) / 2
                var done = 0
                for (r, row) in rows.enumerated() {
                    for k in 0..<row.days {
                        done += 1
                        let isToday = done == today
                        let pulse = isToday && f.animating ? 1 + 0.45 * (0.5 + 0.5 * sin(f.t * 3)) : 1
                        let dd = d * CGFloat(pulse)
                        let rect = CGRect(x: x0 + pitch * (CGFloat(k) + 0.5) - dd / 2, y: y0 + pitch * (CGFloat(r) + 0.5) - dd / 2, width: dd, height: dd)
                        let color: Color = isToday ? .primary : (k < row.done ? accent : Color.primary.opacity(0.16))
                        c.fill(Path(ellipseIn: rect), with: .color(color))
                    }
                }
            }
        }
    }
}

struct YearDotsWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        let now = Date()
        let y = NW5Clock.yearProgress(now)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("\(appCalendar.component(.year, from: now))", symbol: "circle.grid.cross")
            YearDotsGrid(date: now, accent: ctx.accent, interactive: ctx.interactive).frame(height: 150)
            nwRow("Today", "day \(y.day) of \(y.total)")
            nwRow("Done", NW.percent(y.fraction))
            nwRow("Days left", String(y.total - y.day))
            nwRow("Weeks left", NW.number(Double(y.total - y.day) / 7, decimals: 1))
        }
        .nwPopover(width: 300)
    }
}
