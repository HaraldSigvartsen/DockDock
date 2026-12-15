import AppKit
import SwiftUI

/// Self-test checks for the motion kit (Sources/Widgets/WidgetMotion.swift) and the widgets in NewWidgets5-7.swift.
/// Called from `SelfTest.run`; `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestMotion {
    static func run(_ check: (Bool, String) -> Void) {
        rules(check)
        weather(check)
        series(check)
        clocks(check)
        wellness(check)
        data(check)
        registration(check)
        rendering(check)
    }

    // MARK: The rule that keeps idle idle

    private static func rules(_ check: (Bool, String) -> Void) {
        func a(_ interactive: Bool, _ visible: Bool, _ hovered: Bool, reduce: Bool = false, ambient: Bool = false, burst: Bool = false) -> Bool {
            WMMotion.animating(interactive: interactive, dockVisible: visible, hovered: hovered, reduceMotion: reduce, ambient: ambient, burst: burst)
        }
        check(a(true, true, false) && !a(true, false, false) && !a(true, false, true),
              "motion runs on a dock that is showing and never on a hidden one")
        check(!a(true, true, true, reduce: true) && !a(false, true, true, reduce: true) && !a(true, true, false, reduce: true, burst: true),
              "Reduce Motion stops every animation")
        check(!a(false, true, false) && !a(false, false, false) && a(false, false, true) && a(false, true, true),
              "a gallery or editor preview only moves while the pointer is over it")
        check(!a(true, true, false, ambient: true) && a(true, true, true, ambient: true) && a(true, true, false, ambient: true, burst: true)
              && !a(true, false, true, ambient: true, burst: true),
              "ambient motion (weather, shimmer) plays on hover and for a few seconds after the dock comes out, then rests")
    }

    // MARK: Weather

    private static func weather(_ check: (Bool, String) -> Void) {
        check(WMWeatherKind.from(code: 0) == .clear && WMWeatherKind.from(code: 2) == .partly && WMWeatherKind.from(code: 3) == .cloudy
              && WMWeatherKind.from(code: 45) == .fog && WMWeatherKind.from(code: 53) == .drizzle && WMWeatherKind.from(code: 63) == .rain
              && WMWeatherKind.from(code: 82) == .heavyRain && WMWeatherKind.from(code: 73) == .snow && WMWeatherKind.from(code: 96) == .thunder
              && WMWeatherKind.from(code: 1234) == .cloudy, "weather codes map to the animated pictures")
        let json = """
        {"utc_offset_seconds":3600,
         "current":{"temperature_2m":4.5,"weather_code":61,"is_day":0,"wind_speed_10m":12.4,"wind_direction_10m":225,"apparent_temperature":1.2},
         "hourly":{"time":["2026-12-10T14:00","2026-12-10T15:00","2026-12-10T16:00"],"temperature_2m":[4.5,4.0,null],"weather_code":[61,3,3],"precipitation_probability":[80,40,10]},
         "daily":{"time":["2026-12-10","2026-12-11"],"weather_code":[61,3],"temperature_2m_max":[5.5,3],"temperature_2m_min":[1,-2],
                  "precipitation_probability_max":[80,20],"sunrise":["2026-12-10T08:44","2026-12-11T08:46"],"sunset":["2026-12-10T15:20","2026-12-11T15:19"],"uv_index_max":[0.4,0.5]}}
        """
        let r = WMWeatherFeed.decode(Data(json.utf8), fetched: Date())
        check(r?.temp == 4.5 && r?.code == 61 && r?.isDay == false && r?.wind == 12.4 && r?.feelsLike == 1.2,
              "the weather reading carries day or night, wind and feels-like from the same request")
        check(r?.hourly.count == 2 && r?.hourly.first?.precip == 80 && r?.daily.count == 2 && r?.daily.first?.high == 5.5
              && r?.daily.first?.sunrise != nil && r?.daily.last?.low == -2,
              "the hourly and daily forecast are read (an hour without a value is skipped)")
        let t = WMWeatherFeed.parseTime("2026-12-10T14:00", offset: 3600)
        check(t.map { $0.timeIntervalSince1970 } == 1_796_907_600, "forecast times are read in the city's own time zone")
        check(WMWeatherFeed.decode(Data("{}".utf8), fetched: Date()) == nil && WMWeatherFeed.decode(Data("nope".utf8), fetched: Date()) == nil,
              "a broken weather answer gives no reading instead of a crash")
        check(WMWeatherFeed.compass(0) == "N" && WMWeatherFeed.compass(225) == "SW" && WMWeatherFeed.compass(359) == "N" && WMWeatherFeed.compass(-90) == "W",
              "wind directions read as compass words")
        let q = WMWeatherFeed.extraQuery.map(\.name)
        check(q.contains("hourly") && q.contains("daily") && q.contains("timezone") && WMWeatherFeed.currentFields.contains("is_day"),
              "the forecast rides on the one Open-Meteo request the Weather tile already makes")
        let s = WMWeatherFeed.sample()
        check(s.hourly.count == 8 && s.daily.count == 7, "the gallery's sample forecast is complete")
    }

    // MARK: Series, hands

    private static func series(_ check: (Bool, String) -> Void) {
        let s = WMSeries(capacity: 3, interval: 2)
        let t0 = Date()
        [0.2, 0.4, 0.6, 0.8].forEach { s.push($0, at: t0) }
        check(s.values == [0.4, 0.6, 0.8] && s.progress(at: t0) == 0 && s.progress(at: t0.addingTimeInterval(1)) == 0.5 && s.progress(at: t0.addingTimeInterval(9)) == 1,
              "a graph's history keeps its last samples and knows how far the next one is")
        let n = WMSeries(capacity: 4, seed: [10, 20, 40]).normalized(floor: 100)
        check(n == [0.1, 0.2, 0.4] && WMSeries(capacity: 4).normalized().isEmpty && WMSeries(capacity: 2, seed: [0, 0]).normalized() == [0, 0],
              "samples scale against a floor so a quiet line stays low")
        check(WMSeries.sample(count: 40).count == 40 && WMSeries.sample().allSatisfy { $0 >= 0 && $0 <= 1 }, "sample data for previews stays inside the graph")
        let a = WMSecondHand.angle(at: Date(timeIntervalSince1970: 86_400 * 5 + 61))
        check(a == 366 && WMSecondHand.angle(at: Date(timeIntervalSince1970: 86_400 * 5)) == 0
              && WMSecondHand.angle(at: Date(timeIntervalSince1970: 86_400 * 5 + 86_399)) == 86_399 * 6,
              "the second hand's angle grows with the seconds of the day, so its spring always turns forwards")
        check(NW5Graph.stats([0.2, 0.4, 0.6])?.peak == 0.6 && abs((NW5Graph.stats([0.2, 0.4, 0.6])?.avg ?? 0) - 0.4) < 1e-9 && NW5Graph.stats([]) == nil
              && NW5Graph.label(.cpu, latest: 0.456) == "46 %" && NW5Graph.label(.network, latest: 1_500_000) == "1.5 MB/s" && NW5Graph.label(.cpu, latest: nil) == "–",
              "graph figures and labels")
    }

    // MARK: Clocks

    private static func clocks(_ check: (Bool, String) -> Void) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let d = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 15, minute: 7, second: 42))!
        let p24 = NW5Clock.parts(d, h24: true, calendar: cal), p12 = NW5Clock.parts(d, h24: false, calendar: cal)
        check(p24 == NW5Clock.Parts(hour: 15, minute: 7, second: 42, pm: true) && p12.hour == 3 && p12.pm, "clock parts in 24 and 12-hour time")
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 5))!
        check(NW5Clock.parts(midnight, h24: false, calendar: cal).hour == 12 && NW5Clock.parts(midnight, h24: true, calendar: cal).hour == 0
              && NW5Clock.two(5) == "05" && NW5Clock.use24h([:]) && !NW5Clock.use24h(["hours": "12"]),
              "midnight is 12 in 12-hour time; the hours setting is read")
        let y = NW5Clock.yearProgress(d, calendar: cal)
        check(y.day == 344 && y.total == 365 && abs(y.fraction - 344.0 / 365) < 1e-9, "day of the year")
        let rows = NW5Clock.monthRows(d, calendar: cal)
        check(rows.count == 12 && rows.map(\.days).reduce(0, +) == 365 && rows.map(\.done).reduce(0, +) == 344 && rows[11].done == 10 && rows[0].done == 31,
              "the year grid has 12 months whose done days add up to today's number")
        let leap = cal.date(from: DateComponents(year: 2028, month: 3, day: 1))!
        check(NW5Clock.monthRows(leap, calendar: cal).map(\.days).reduce(0, +) == 366 && NW5Clock.monthRows(leap, calendar: cal)[1].days == 29, "leap years have 366 dots")
        var lit = 0
        for r in 0..<7 { for c in 0..<5 where NW5Pixel.lit(8, col: c, row: r) { lit += 1 } }
        check(lit == 17 && NW5Pixel.lit(1, col: 2, row: 0) && !NW5Pixel.lit(1, col: 0, row: 0) && !NW5Pixel.lit(nil, col: 2, row: 3) && !NW5Pixel.lit(12, col: 0, row: 0)
              && NW5Pixel.glyphs.count == 10 && NW5Pixel.glyphs.allSatisfy { $0.count == 7 && $0.allSatisfy { $0 < 32 } },
              "pixel digits have 5 x 7 dots and a blank lights nothing")
    }

    // MARK: Wellness

    private static func wellness(_ check: (Bool, String) -> Void) {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var p = NW5Posture()
        p.begin(now: t0)
        check(p.phase == .running && p.slouch(now: t0) == 0 && abs(p.slouch(now: t0.addingTimeInterval(15 * 60)) - 0.425) < 1e-9 && p.slouch(now: t0.addingTimeInterval(99 * 60)) == 0.85
              && p.caption(now: t0.addingTimeInterval(20 * 60)) == "in 10 min", "posture slouches slowly towards the reminder")
        p.markDue()
        check(p.phase == .due && p.slouch(now: t0) == 1 && p.caption(now: t0) == "Sit up!", "the reminder waits for a tap")
        p.acknowledge(now: t0.addingTimeInterval(1900))
        check(p.phase == .running && p.start == t0.addingTimeInterval(1900), "a tap straightens up and starts the next round")
        var off = NW5Posture(); off.markDue(); off.acknowledge(now: t0)
        check(off.phase == .stopped && off.slouch(now: t0) == 0, "a stopped posture reminder stays stopped")

        let box = NW5BreathPattern.box
        let inhale = box.state(at: 2), hold = box.state(at: 6), exhale = box.state(at: 10), wrapped = box.state(at: 16.5)
        check(box.cycle == 16 && inhale.label == "Breathe in" && abs(inhale.size - 0.71) < 0.01 && inhale.left == 2 && hold.label == "Hold" && hold.size == 1
              && exhale.label == "Breathe out" && abs(exhale.size - 0.71) < 0.01 && wrapped.label == "Breathe in" && box.state(at: 0).size == NW5BreathPattern.lo,
              "the breathing circle grows on the way in, rests, shrinks and starts again")
        check(NW5BreathPattern.relax.cycle == 19 && NW5BreathPattern.calm.cycle == 10 && NW5BreathPattern.named("nope").id == "box"
              && NW5BreathPattern.all.allSatisfy { $0.steps.allSatisfy { $0.seconds > 0 && (0...1).contains($0.from) && (0...1).contains($0.to) } },
              "breathing patterns are well formed")

        let cal = Calendar(identifier: .gregorian)
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!
        func key(_ back: Int) -> String { NW5Habits.key(cal.date(byAdding: .day, value: -back, to: today)!, calendar: cal) }
        let days: Set<String> = [key(0), key(1), key(2), key(4), key(5), key(6), key(7)]
        check(NW5Habits.streak(days, today: today, calendar: cal) == 3 && NW5Habits.streak(days.subtracting([key(0)]), today: today, calendar: cal) == 2
              && NW5Habits.streak([key(2)], today: today, calendar: cal) == 0 && NW5Habits.best(days, calendar: cal) == 4 && NW5Habits.best([]) == 0,
              "habit streaks count back from today (or yesterday) and the best run is found")
        check(NW5Habits.key(today, calendar: cal) == "2026-12-10" && NW5Habits.toggled([], day: "x") == ["x"] && NW5Habits.toggled(["x"], day: "x").isEmpty
              && NW5Habits.days(["days": "a,b,b"]) == ["a", "b"] && NW5Habits.encode(Set((0..<200).map { String(format: "%04d", $0) })).split(separator: ",").count == 120
              && NW5Habits.recent(days, today: today, count: 7, calendar: cal).filter(\.done).count == 6 && NW5Habits.recent(days, today: today, count: 3, calendar: cal).last?.done == true,
              "habit days are stored as a short list and toggle")

        check(NW5Metronome.clamp(5) == 30 && NW5Metronome.clamp(999) == 240 && abs(NW5Metronome.interval(120) - 0.5) < 1e-9
              && NW5Metronome.tempoName(40) == "Largo" && NW5Metronome.tempoName(100) == "Andante" && NW5Metronome.tempoName(128) == "Allegro" && NW5Metronome.tempoName(200) == "Presto",
              "metronome tempo limits, beat length and names")
        let taps = (0..<5).map { t0.addingTimeInterval(Double($0) * 0.5) }
        check(NW5Metronome.bpm(fromTaps: taps) == 120 && NW5Metronome.bpm(fromTaps: [t0]) == nil && NW5Metronome.bpm(fromTaps: []) == nil
              && NW5Metronome.bpm(fromTaps: [t0, t0.addingTimeInterval(10), t0.addingTimeInterval(10.6)]) == 100,
              "tap tempo averages the last taps and starts over after a pause")

        // Sound made from nothing: every kind stays inside -1…1, is not silent and not constant.
        var bad: [String] = []
        for k in NW5SoundKind.allCases {
            let g = NW5NoiseGen()
            g.kind = k
            var lo: Float = 9, hi: Float = -9, energy: Float = 0
            for _ in 0..<60_000 { let v = g.next(); lo = min(lo, v); hi = max(hi, v); energy += v * v }
            if lo < -1 || hi > 1 || energy / 60_000 < 1e-5 || hi - lo < 0.05 || lo.isNaN || hi.isNaN { bad.append(k.rawValue) }
        }
        check(bad.isEmpty, "every soundscape makes sound within range \(bad)")
        let g1 = NW5NoiseGen(), g2 = NW5NoiseGen()
        check((0..<100).allSatisfy { _ in g1.next() == g2.next() }, "the noise generator is repeatable (so tests can rely on it)")
    }

    // MARK: Data helpers

    private static func data(_ check: (Bool, String) -> Void) {
        func hit(_ p: String, app: Bool = false, _ m: Double = 0) -> NW5SearchHit { NW5SearchHit(path: p, isApp: app, modified: Date(timeIntervalSince1970: m)) }
        let ranked = NW5Search.rank([hit("/Users/a/old photo.txt", 1), hit("/Users/a/Photo.txt", 1), hit("/Applications/Photos.app", app: true), hit("/Users/a/photoshop notes.txt", 9)], query: "photo")
        check(ranked.map(\.name) == ["Photos", "Photo.txt", "photoshop notes.txt", "old photo.txt"], "search puts apps first, then names that start with the query, then shorter ones \(ranked.map(\.name))")
        check(NW5Search.isNoise("/Users/a/.hidden/x") && NW5Search.isNoise("/Applications/Foo.app/Contents/x") && NW5Search.isNoise("/Users/a/Library/Caches/x")
              && !NW5Search.isNoise("/Applications/Foo.app") && !NW5Search.isNoise("/Users/a/Documents/x.txt") && !NW5Search.isNoise("/System/Applications/Notes.app"),
              "search skips hidden files, app guts and library folders")
        check(NW5Search.abbreviate("/Applications/Foo.app") == "/Applications", "search shows the folder of a hit")

        let now = Date()
        func m(_ min: Int, _ len: Int, allDay: Bool = false, canceled: Bool = false) -> OutlookWidgetMeeting {
            OutlookWidgetMeeting(id: "\(min)", title: "m\(min)", start: now.addingTimeInterval(Double(min) * 60), end: now.addingTimeInterval(Double(min + len) * 60),
                                 color: .blue, location: nil, joinURL: nil, isAllDay: allDay, canceled: canceled)
        }
        let r1 = NW5Agenda.ring(m(25, 30), now: now), r2 = NW5Agenda.ring(m(-15, 30), now: now), r3 = NW5Agenda.ring(m(190, 30), now: now)
        check(r1.text == "25" && r1.unit == "min" && abs(r1.fraction - 25.0 / 60) < 0.02 && r2.text == "now" && abs(r2.fraction - 0.5) < 0.01
              && r3.text == "3" && r3.unit == "h" && r3.fraction == 1 && NW5Agenda.ring(nil, now: now).text == "✓",
              "the agenda ring counts down to the next meeting and fills while one is on")
        let list = [m(300, 30), m(-90, 30), m(-10, 20), m(20, 30, canceled: true), m(40, 30, allDay: true), m(10, 30)]
        let today = NW5Agenda.today(list, now: now)
        check(today.map(\.id) == ["-10", "10", "300"] || today.map(\.id) == ["-10", "10"], "the agenda lists meetings that are on or still to come, not cancelled or all-day ones \(today.map(\.id))")
        let w = NW5Agenda.window([], calendar: .current)
        check(w == 8...20 && NW5Agenda.window([m(0, 30)]).contains(Calendar.current.component(.hour, from: now)), "the agenda timeline covers 8 to 20, wider when a meeting is outside")
        check(NW5Agenda.position(Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: now)!, window: 8...20) == 0.5, "a time maps to its place on the timeline")

        check(NW5Binary.bits(5) == [false, true, false, true] && NW5Binary.bits(2, rows: 2) == [true, false]
              && NW5Binary.digits(NW5Clock.Parts(hour: 14, minute: 59, second: 7, pm: true)) == [1, 4, 5, 9, 0, 7], "binary clock digits")
        let wk = NW5Week.days([m(30, 30), m(60 * 25, 30), m(60 * 25 + 10, 30, canceled: true), m(60 * 49, 30)], start: now)
        check(wk.count == 7 && (3...4).contains(wk.map(\.meetings).reduce(0, +)), "the week strip counts meetings per day and skips cancelled ones")
        let h = (0..<6).map { WMHour(time: now.addingTimeInterval(Double($0 - 1) * 3600 + 60), temp: Double($0), code: 0, precip: 0) }
        check(NW5Forecast.upcoming(h, now: now, count: 3).map(\.temp) == [0, 1, 2] && NW5Forecast.upcoming([], now: now).isEmpty && NW5Forecast.temp(-0.4) == "0°" && NW5Forecast.temp(11.6) == "12°",
              "the forecast strip starts at the current hour")
    }

    // MARK: Registration and rendering

    private static func registration(_ check: (Bool, String) -> Void) {
        let raws = NewWidgets5.specs.map(\.raw)
        check(raws.count == 18 && Set(raws).count == 18 && raws.allSatisfy { WidgetKind(rawValue: $0)?.spec != nil }, "18 new widgets are registered with unique ids")
        check(raws.allSatisfy { NewWidgets5.gallery[$0].map { !$0.blurb.isEmpty && $0.blurb.count <= 105 && !$0.keywords.isEmpty } == true }, "each new widget has a blurb and search words")
        check(Set(NewWidgets5.gallery.keys) == Set(raws), "the gallery table lists exactly the new widgets")
        check(WidgetKind.allCases.dropLast(AppWidgets.specs.count).suffix(raws.count).map(\.rawValue) == raws, "the 3.0 widgets are the next newest cases, in registry order (the app widgets come after them)")
        let needsInternet = NewWidgets5.gallery.filter { $0.value.need?.kind == .internet }.map(\.key)
        check(Set(needsInternet) == ["forecast", "wind"] && NewWidgets5.gallery["agenda"]?.need?.name == "Calendars" && NewWidgets5.gallery["weekStrip"]?.need?.name == "Calendars", "only the forecast and wind talk to the internet (the Weather request), and the calendar widgets say they need Calendars")
        check(NewWidgets5.noMenu.isSubset(of: Set(raws)) && raws.filter { !NewWidgets5.noMenu.contains($0) }.allSatisfy { WidgetRegistry.hasMenu($0) }, "widgets with a menu are known to the registry")
    }

    /// Every new tile and popover also draws while animating (hovered), at two sizes, light and dark, without crashing.
    private static func rendering(_ check: (Bool, String) -> Void) {
        MainActor.assumeIsolated {
            var bad: [String] = []
            for spec in NewWidgets5.specs {
                for size in [44.0, 72.0] {
                    for dark in [false, true] {
                        var item = DockItem(kind: .widget)
                        item.widget = WidgetKind(rawValue: spec.raw)
                        let ctx = WidgetContext(item: item, size: size, tiles: true, accent: .blue, interactive: false, openPopover: {}, closePopover: {})
                        let tile = WidgetRegistry.view(spec.raw, ctx: ctx).environment(\.wmHovered, true).environment(\.colorScheme, dark ? .dark : .light)
                        let img = ImageRenderer(content: tile).nsImage
                        if (img?.size.width ?? 0) < 20 || (img?.size.height ?? 0) < 20 { bad.append("\(spec.raw)@\(Int(size))") }
                    }
                }
            }
            check(bad.isEmpty, "the new tiles draw at two sizes, light and dark, also while animating \(bad)")
        }
    }
}
