import AppKit
import SwiftUI

/// Self-test checks from the widget audit (Dec 2026): pure logic only (formatters, parsers, date maths, back-off rules,
/// process time-outs). No network, no permission prompts. Called from `SelfTestWidgets.run`.
enum SelfTestWidgetAudit {
    static func run(_ check: (Bool, String) -> Void) {
        processes(check)
        weather(check)
        timers(check)
        dates(check)
        sun(check)
        misc(check)
    }

    private static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, tz: TimeZone? = nil) -> Date {
        var c = appCalendar
        if let tz { c.timeZone = tz }
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: Processes

    private static func processes(_ check: (Bool, String) -> Void) {
        let echo = mwRunProcess("/bin/echo", ["hello"])
        check(echo.status == 0 && echo.out == "hello\n", "a tool's output and exit status come back")
        check(mwRunProcess("/usr/bin/false", []).status == 1 && mwRunProcess("/nonexistent/tool", []).status == -1,
              "a failing tool reports its status and a missing one reports -1")
        let t0 = Date()
        let hung = mwRunProcess("/bin/sleep", ["30"], timeout: 1)
        check(hung.status == -2 && Date().timeIntervalSince(t0) < 5, "a tool that hangs is stopped after its time-out instead of blocking forever")
        // The same, for a tool that ignores SIGTERM: it is killed a second later.
        let t1 = Date()
        let stubborn = mwRunProcess("/bin/sh", ["-c", "trap '' TERM; sleep 30"], timeout: 1)
        check(stubborn.status == -2 && Date().timeIntervalSince(t1) < 8, "a tool that ignores the polite stop is killed")
    }

    // MARK: Weather and geocoding

    private static func weather(_ check: (Bool, String) -> Void) {
        let now = Date()
        let fresh = WeatherModel.Reading(temp: 5, code: 3, fetched: now.addingTimeInterval(-60))
        let stale = WeatherModel.Reading(temp: 5, code: 3, fetched: now.addingTimeInterval(-WeatherModel.freshFor - 1))
        check(!WeatherModel.isDue(reading: fresh, retryAfter: nil, now: now, force: false)
              && WeatherModel.isDue(reading: stale, retryAfter: nil, now: now, force: false)
              && WeatherModel.isDue(reading: nil, retryAfter: nil, now: now, force: false),
              "weather is requested when there is no reading or it is older than 15 minutes, not before")
        check(!WeatherModel.isDue(reading: nil, retryAfter: now.addingTimeInterval(120), now: now, force: false)
              && !WeatherModel.isDue(reading: stale, retryAfter: now.addingTimeInterval(120), now: now, force: false)
              && WeatherModel.isDue(reading: stale, retryAfter: now.addingTimeInterval(-1), now: now, force: false)
              && WeatherModel.isDue(reading: fresh, retryAfter: now.addingTimeInterval(120), now: now, force: true),
              "after a failed request weather waits for the back-off (unless refreshed by hand), so no network means no request storm")
        let body = Data(#"{"latitude":59.9,"current":{"time":"2026-12-10T21:00","temperature_2m":-3.4,"weather_code":71}}"#.utf8)
        let r = WeatherModel.parse(body)
        check(r?.temp == -3.4 && r?.code == 71 && WeatherModel.parse(Data("{}".utf8)) == nil && WeatherModel.parse(Data("<html>".utf8)) == nil,
              "Open-Meteo's answer is read, and an error page or empty answer is rejected")
        check(WeatherModel.degrees(-0.4) == "0°" && WeatherModel.degrees(11.5) == "12°" && WeatherModel.degrees(-3.6) == "-4°",
              "temperatures are whole degrees Celsius, never \"-0°\"")
        check(WeatherModel.symbol(0) == "sun.max.fill" && WeatherModel.symbol(73) == "cloud.snow.fill" && WeatherModel.symbol(999) == "cloud.fill"
              && WeatherModel.summary(95) == "thunderstorm" && WeatherModel.summary(999) == "cloudy",
              "weather codes map to a symbol and a spoken summary, unknown codes to a cloud")
        let geo = GeoCache.parse(Data(#"{"results":[{"name":"Tromsø","latitude":69.65,"longitude":18.96,"timezone":"Europe/Oslo"}]}"#.utf8))
        check(geo == GeoPlace(name: "Tromsø", lat: 69.65, lon: 18.96, timezone: "Europe/Oslo")
              && GeoCache.parse(Data(#"{"generationtime_ms":0.5}"#.utf8)) == nil
              && GeoCache.parse(Data(#"{"results":[{"name":"X","latitude":123,"longitude":0}]}"#.utf8)) == nil,
              "a geocoding answer gives a place; no result or impossible coordinates give none")
        check(GeoCache.normalise("  Oslo ") == "oslo" && GeoCache.normalise("OSLO") == GeoCache.normalise("oslo"), "city names are cached case-insensitively")
    }

    // MARK: Timers

    private static func timers(_ check: (Bool, String) -> Void) {
        let s = TimerWidgetSupport.self
        check(s.parse("10") == 10 && s.parse("2,5") == 2.5 && s.parse("1:30") == 1.5 && s.parse("1:30:00") == 90 && s.parse(" 20 min ") == 20,
              "timer durations are read as minutes, m:ss or h:mm:ss (decimal comma too)")
        check(s.parse("0") == nil && s.parse("abc") == nil && s.parse("-5") == nil && s.parse("1:2:3:4") == nil && s.parse("") == nil
              && s.parse("99999") == 24 * 60, "nonsense timer durations are refused and huge ones capped at 24 hours")
        check(s.format(0) == "0:00" && s.format(59.2) == "1:00" && s.format(3599.2) == "1:00:00" && s.format(61) == "1:01" && s.format(3725) == "1:02:05",
              "timer text counts up to the next whole second and switches to hours")
        check(s.durationLabel(5) == "5 min" && s.durationLabel(60) == "1 h" && s.durationLabel(0.5) == "30 s" && s.durationLabel(1.5) == "1:30 min",
              "timer duration labels read naturally")
        // A running timer finishes exactly once and reports no time left afterwards.
        let end = Date().addingTimeInterval(60)
        var e = TimerWidgetModel.Entry(duration: 60, remaining: 60, endDate: end)
        check(e.running && e.remaining(at: end.addingTimeInterval(-30)) == 30 && e.remaining(at: end.addingTimeInterval(5)) == 0, "a running timer counts down against the wall clock (sleep-proof)")
        e.endDate = nil; e.finishedAt = end
        check(e.finished && e.flashing(at: end.addingTimeInterval(2)) && !e.flashing(at: end.addingTimeInterval(TimerWidgetModel.flashDuration + 1)),
              "the alarm flash stops after its few seconds")
        // The ticker with nothing to wait for must not schedule anything or crash.
        let t = DeadlineTicker(interval: 1, deadline: { nil }, tick: {})
        t.reschedule(); t.stop()
        check(true, "a deadline ticker with no deadline stays idle")
    }

    // MARK: Dates (DST, month boundaries, leap years, midnight)

    private static func dates(_ check: (Bool, String) -> Void) {
        let c = CountdownSupport.self
        // Days are counted between calendar days, so a 23- or 25-hour day (DST) never shifts the count.
        let oslo = TimeZone(identifier: "Europe/Oslo")!
        var cal = appCalendar
        cal.timeZone = oslo
        let before = cal.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 23, minute: 30))!
        let after = cal.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 0, minute: 10))!
        check(cal.dateComponents([.day], from: cal.startOfDay(for: before), to: cal.startOfDay(for: after)).day == 2,
              "(sanity) Oslo's spring-forward weekend spans two calendar days")
        check(c.days(until: date(2026, 12, 24), from: date(2026, 12, 10, 23, 59)) == 14 && c.days(until: date(2026, 12, 24), from: date(2026, 12, 24, 0, 1)) == 0
              && c.days(until: date(2026, 12, 24), from: date(2026, 12, 26)) == -2 && c.days(until: date(2027, 1, 1), from: date(2026, 12, 31, 23, 59)) == 1,
              "countdown days change at midnight, across month and year ends, and count past dates as negative")
        check(c.parseUser("24/12/2026") == date(2026, 12, 24, 0) && c.parseUser("24.12.26") == date(2026, 12, 24, 0)
              && c.parseUser("2026-12-24") == date(2026, 12, 24, 0) && c.parseUser(" 24 Dec 2026 ") == date(2026, 12, 24, 0),
              "countdown dates are read in day/month/year, ISO and English month-name forms")
        check(c.parseUser("31/04/2026") == nil && c.parseUser("29/02/2027") == nil && c.parseUser("32 Dec") == nil && c.parseUser("") == nil
              && c.parseUser("tomorrow") == nil && c.parseUser("29/02/2028") == date(2028, 2, 29, 0),
              "impossible dates (31 April, 29 Feb in a common year) are refused and real leap days accepted")
        check(c.parseISO("2026-12-24") == date(2026, 12, 24, 0) && c.parseISO("2026-13-01") == nil && c.parseISO("nonsense") == nil && c.iso(date(2026, 1, 5)) == "2026-01-05",
              "the stored countdown date round-trips and corrupt values are ignored")
        let leapDay = c.upcoming(2, 29)
        check(leapDay.map { appCalendar.component(.day, from: $0) == 29 && appCalendar.component(.month, from: $0) == 2 } == true,
              "a 29 February countdown waits for the next leap year")

        let p = ProgressPeriod.self
        let feb = p.month.progress(date(2027, 2, 15, 0), appCalendar)   // 28-day month, exactly half way (14 days gone)
        check(abs(feb.fraction - 0.5) < 0.001 && abs(feb.left - 14 * 86400) < 3700, "month progress knows February has 28 days (\(feb.fraction))")
        let leapFeb = p.month.progress(date(2028, 2, 15, 12), appCalendar)
        check(abs(leapFeb.fraction - 14.5 / 29) < 0.001, "and 29 in a leap year")
        let yr = p.year.progress(date(2026, 7, 2, 12), appCalendar)
        check(abs(yr.fraction - 0.5) < 0.01, "year progress is about half in early July (\(yr.fraction))")
        let dayStart = p.day.progress(date(2026, 12, 10, 0, 0), appCalendar)
        check(dayStart.fraction == 0 && p.day.progress(date(2026, 12, 10, 23, 59), appCalendar).fraction > 0.99, "day progress runs from 0 at midnight to nearly 1 before the next")
        let monday = p.week.progress(date(2026, 12, 7, 0, 0), appCalendar)   // 7 Dec 2026 is a Monday
        check(monday.fraction == 0 && p.week.label(date(2026, 12, 10), appCalendar) == "Week 50", "weeks start on Monday and use ISO numbers (\(p.week.label(date(2026, 12, 10), appCalendar)))")
        check(p.day.next == .week && p.year.next == .day, "tapping the progress tile cycles day, week, month, year")

        // Calendar grid for the month widget: Monday first.
        let feb26 = MWMonth.grid(for: date(2026, 2, 10))   // 1 Feb 2026 is a Sunday
        check(feb26.count == 5 && feb26[0].prefix(6).allSatisfy { $0 == nil } && feb26[0][6] != nil && feb26.flatMap { $0 }.compactMap { $0 }.count == 28,
              "February 2026 starts on a Sunday, the last column of a Monday-first grid")
        let feb27 = MWMonth.grid(for: date(2027, 2, 10))   // 1 Feb 2027 is a Monday: exactly four weeks
        check(feb27.count == 4 && feb27.allSatisfy { $0.allSatisfy { $0 != nil } }, "February 2027 fills exactly four weeks")
        check(MWMonth.grid(for: date(2026, 8, 10)).count == 6 && MWMonth.grid(for: date(2026, 8, 10)).flatMap { $0 }.compactMap { $0 }.count == 31,
              "a month that spills into a sixth week gets six rows (August 2026)")
        check(MWMonth.title(date(2026, 12, 10)) == "December 2026" && MWMonth.title(date(2026, 3, 1), short: true) == "Mar 2026", "month titles use the app locale")

        // Quote of the day: the day number follows local midnight, not UTC.
        check(mwDayNumber(date(2026, 12, 10, 0, 5)) == mwDayNumber(date(2026, 12, 10, 23, 55)) && mwDayNumber(date(2026, 12, 11, 0, 1)) == mwDayNumber(date(2026, 12, 10, 12)) + 1,
              "the daily quote changes at local midnight")
        check(MWUptime.text(42 * 60) == "42 min" && MWUptime.text(5 * 3600 + 12 * 60) == "5 h 12 m" && MWUptime.text(3 * 86400 + 4 * 3600) == "3 d 4 h" && MWUptime.text(-5) == "0 min",
              "uptime reads as minutes, hours or days")
        check(WidgetSpeech.time(date(2026, 12, 10, 9, 5)) == "09:05" && WidgetSpeech.date(date(2026, 12, 10)) == "Thursday 10 December",
              "spoken times and dates use the 24-hour clock and day-month order")
        check(mwFormatter("HH:mm", tz: TimeZone(identifier: "Asia/Tokyo")!).string(from: date(2026, 12, 10, 12, 0, tz: TimeZone(identifier: "UTC")!)) == "21:00"
              && mwFormatter("HH:mm", tz: TimeZone(identifier: "Asia/Tokyo")!) === mwFormatter("HH:mm", tz: TimeZone(identifier: "Asia/Tokyo")!),
              "zone clocks format in their own zone, and the formatter is reused")
    }

    // MARK: Sun times

    private static func sun(_ check: (Bool, String) -> Void) {
        let tromso = (lat: 69.65, lon: 18.96)
        check(MWSun.times(lat: tromso.lat, lon: tromso.lon, year: 2026, month: 12, day: 21) == .polarNight
              && MWSun.times(lat: tromso.lat, lon: tromso.lon, year: 2026, month: 6, day: 21) == .polarDay,
              "Tromsø has polar night at midwinter and midnight sun at midsummer")
        if case .normal(let rise, let set) = MWSun.times(lat: 59.91, lon: 10.75, year: 2026, month: 12, day: 10) {
            let hours = set.timeIntervalSince(rise) / 3600
            check(hours > 6.0 && hours < 6.6, "Oslo has about 6 h 20 min of daylight on 10 December (\(hours))")
        } else { check(false, "Oslo has a sunrise and sunset on 10 December") }
        if case .normal(let rise, let set) = MWSun.times(lat: 59.91, lon: 10.75, year: 2026, month: 3, day: 20) {
            let hours = set.timeIntervalSince(rise) / 3600
            check(hours > 11.9 && hours < 12.5, "day and night are about equal at the equinox (\(hours))")
        } else { check(false, "Oslo has a sunrise and sunset at the equinox") }
        if case .normal(let rise, let set) = MWSun.times(lat: -33.87, lon: 151.21, year: 2026, month: 12, day: 10) {
            let hours = set.timeIntervalSince(rise) / 3600
            check(hours > 14 && hours < 14.8, "Sydney has a long summer day in December (\(hours))")
        } else { check(false, "Sydney has a sunrise and sunset in December") }
    }

    // MARK: Smaller formatters and parsers

    private static func misc(_ check: (Bool, String) -> Void) {
        check(CanceledMeeting.prefixEnd(in: "Avlyst: Ukesmøte") != nil && CanceledMeeting.prefixEnd(in: "Canceled: Sync") != nil
              && CanceledMeeting.prefixEnd(in: "Cancelled: Sync") != nil && CanceledMeeting.prefixEnd(in: "Abgesagt: Sync") != nil
              && CanceledMeeting.prefixEnd(in: "Cancel culture workshop") == nil && CanceledMeeting.prefixEnd(in: "") == nil,
              "cancelled meetings are recognised in English, Norwegian and German, ordinary titles are not")
        let q = Data(#"{"dl_throughput":312000000,"ul_throughput":48000000,"base_rtt":18.2,"responsiveness":1400}"#.utf8)
        let r = EWSpeedModel.parse(q)
        check(r?.down == 312 && r?.up == 48 && r?.latency == 18.2 && EWSpeedModel.quality(r?.rpm) == "High"
              && EWSpeedModel.parse(Data("{}".utf8)) == nil && EWSpeedModel.parse(Data("not json".utf8)) == nil,
              "the speed test's JSON is read and a failed run gives no result")
        check(EWSpeedModel.mbps(9.87) == "9.9" && EWSpeedModel.mbps(312.4) == "312" && EWSpeedModel.quality(299) == "Low" && EWSpeedModel.quality(300) == "Medium" && EWSpeedModel.quality(nil) == nil,
              "speeds show one decimal under 10 Mbps and responsiveness maps to Low, Medium, High")
        let crypto = Data(#"{"bitcoin":{"usd":97412.5,"usd_24h_change":1.25,"eur":90000},"ethereum":{"usd":3500}}"#.utf8)
        let parsed = MWCrypto.parse(crypto, pairs: [("bitcoin", "usd"), ("bitcoin", "eur"), ("ethereum", "usd"), ("solana", "usd")])
        check(parsed["bitcoin|usd"]?.price == 97412.5 && parsed["bitcoin|usd"]?.change == 1.25 && parsed["bitcoin|eur"]?.change == nil
              && parsed["ethereum|usd"]?.price == 3500 && parsed["solana|usd"] == nil && MWCrypto.parse(Data("rate limited".utf8), pairs: [("bitcoin", "usd")]).isEmpty,
              "CoinGecko prices are read per coin and currency; a missing coin or an error body leaves the tile offline")
        check(MWCrypto.sanitize("Bitcoin Cash") == "bitcoin-cash" && MWCrypto.sanitize("a/../b") == nil && MWCrypto.sanitize("x&ids=y") == nil && MWCrypto.sanitize("") == nil,
              "a custom coin id can't carry anything but letters, digits and dashes into the request or the link")
        check(MWCrypto.formatPrice(97412.4, currency: "usd") == "$97,412" && MWCrypto.formatPrice(0.5, currency: "eur").hasPrefix("€0.5")
              && MWCrypto.formatPrice(1234.5, currency: "nok").hasSuffix(" kr"), "prices are grouped and carry the currency sign")
        let profiler = Data(#"""
        {"SPBluetoothDataType":[{"device_connected":[{"Magic Mouse":{"device_minorType":"Mouse","device_batteryLevelMain":"18%"}},
        {"AirPods Pro":{"device_batteryLevelLeft":"64%","device_batteryLevelRight":"70%","device_batteryLevelCase":"85%"}},
        {"Speaker":{"device_minorType":"Speaker"}}]}]}
        """#.utf8)
        let devices = MWBluetooth.parseProfiler(profiler)
        check(devices.count == 2 && devices.first { $0.name == "AirPods Pro" }?.lowest == 64 && devices.first { $0.name == "Magic Mouse" }?.symbol == "computermouse"
              && MWBluetooth.parseProfiler(Data("{}".utf8)).isEmpty && MWBluetooth.parseProfiler(Data("junk".utf8)).isEmpty,
              "Bluetooth batteries are read from system_profiler (devices without a battery are skipped, junk gives none)")
        let ioreg = "+-o AppleDeviceManagementHIDEventService  <class IOService>\n  | {\n  |   \"Product\" = \"Magic Keyboard\"\n  |   \"BatteryPercent\" = 82\n  | }\n"
        check(MWBluetooth.parseIOReg(ioreg).first.map { $0.name == "Magic Keyboard" && $0.lowest == 82 } == true && MWBluetooth.parseIOReg("").isEmpty,
              "Bluetooth batteries are read from ioreg output")
        check(MWShortcuts.parseList("A\n\n  B  \nC\n") == ["A", "B", "C"], "the Shortcuts list drops blank lines")
        check(BookmarksWidgetModel.normalize("example.com")?.absoluteString == "https://example.com" && BookmarksWidgetModel.normalize("javascript:alert(1)") == nil
              && BookmarksWidgetModel.normalize("two words.com") == nil && BookmarksWidgetModel.normalize("http://nodot") == nil
              && BookmarksWidgetModel.normalize("mailto:a@b.no") != nil, "bookmark addresses get https, and scripts or nonsense are refused")
        check(EWCalc.evaluate(String(repeating: "(", count: 200_000)) == nil && EWCalc.evaluate(String(repeating: "-", count: 200_000) + "1") == nil
              && EWCalc.evaluate("--1") == 1 && EWCalc.evaluate("1,5+1,5") == 3 && EWCalc.evaluate("1/0") == nil,
              "the calculator refuses absurdly long input instead of overflowing the stack, and still reads comma decimals")
        let long = String(repeating: "å ", count: 50_000)
        check((AskAIService.claude.url(for: long)?.absoluteString.count ?? .max) <= AskAIService.maxURLLength + 40
              && AskAIService.chatgpt.url(for: "a&b=c d")?.absoluteString == "https://chatgpt.com/?q=a%26b%3Dc%20d"
              && AskAIService.grok.url(for: "  ")?.absoluteString == "https://grok.com/",
              "Ask AI keeps the address short enough to open, escapes the prompt, and opens the start page for an empty one")
        check(NW.ago(30) == "just now" && NW.ago(300) == "5 min ago" && NW.ago(7200) == "2 h ago" && NW.ago(86400 * 3) == "3 d ago" && NW.ago(-5) == "just now",
              "relative times read naturally and never go negative")
    }
}
