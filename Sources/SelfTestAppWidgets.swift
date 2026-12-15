import AppKit
import SwiftUI

/// Self-test checks for the app widgets (Sources/Widgets/AppWidgets*.swift): pure logic and registration, no Accessibility,
/// no network, no permission prompts. Called from `SelfTest.run`.
enum SelfTestAppWidgets {
    static func run(_ check: (Bool, String) -> Void) {
        badges(check)
        hub(check)
        workday(check)
        appTime(check)
        system(check)
        files(check)
        timesheet(check)
        registration(check)
        rendering(check)
    }

    private static func badges(_ check: (Bool, String) -> Void) {
        let p = AWBadge.parse
        check(p(nil) == nil && p("") == nil && p("  ") == nil && p("0") == nil, "no badge, an empty one and a zero are all \"nothing unread\"")
        check(p("3") == AWBadge.Value(count: 3) && p(" 12 ") == AWBadge.Value(count: 12) && p("1,234") == AWBadge.Value(count: 1234)
              && p("1 234") == AWBadge.Value(count: 1234), "numbers are read, with thousands separators")
        check(p("99+") == AWBadge.Value(count: 99, plus: true) && p("3 new")?.count == 3, "\"99+\" and \"3 new\" give their number")
        check(p("•")?.dot == true && p("!")?.dot == true && p("•")?.count == 0, "a dot or \"!\" is attention without a number")
        check(AWBadge.text(p("7")) == "7" && AWBadge.text(p("250")) == "99+" && AWBadge.text(p("99+")) == "99+" && AWBadge.text(p("5+")) == "5+"
              && AWBadge.text(p("•")) == "•" && AWBadge.text(nil) == "", "badge text is short: 99+ for big counts, a dot for dots")
        let t = AWBadge.total([p("3"), nil, p("12"), p("•")])
        check(t.count == 15 && t.dot && !t.plus && AWBadge.totalText(t) == "15", "totals add the numbers and remember a dot")
        check(AWBadge.totalText(AWBadge.total([nil, nil])) == "0" && AWBadge.totalText(AWBadge.total([p("•")])) == "•"
              && AWBadge.totalText(AWBadge.total([p("99+"), p("5")])) == "104+" && AWBadge.totalText(AWBadge.total([p("800"), p("700")])) == "999+",
              "a clear hub says 0, a dot-only hub a dot, a lower bound keeps its plus, huge totals stop at 999+")
        check(AWBadge.spoken(nil) == "no unread" && AWBadge.spoken(p("1")) == "1 unread" && AWBadge.spoken(p("•")) == "needs attention", "badges are spoken for VoiceOver")
    }

    private static func hub(_ check: (Bool, String) -> Void) {
        func app(_ n: String, _ label: String?, running: Bool = true) -> AWAppState { AWAppState(path: "/Applications/\(n).app", badge: AWBadge.parse(label), running: running) }
        let apps = [app("A", nil), app("B", "2"), app("C", "•"), app("D", "9"), app("E", nil, running: false)]
        check(AWHub.strip(apps, limit: 3).map(\.name) == ["D", "B", "C"], "the hub strip shows the apps with the most waiting first, dots before clear apps")
        check(AWHub.strip(apps, limit: 5).map(\.name) == ["D", "B", "C", "A", "E"], "apps with nothing waiting keep their chosen order")
        check(AWHub.target(apps)?.name == "D" && AWHub.target([]) == nil, "a click opens the app with the most waiting")
        check(AWHub.total(apps).count == 11 && AWHub.total(apps).dot, "the hub total adds every app")
        check(AWApps.list("/a\n/b\n\n/a\n/c") == ["/a", "/b", "/c"] && AWApps.list(nil).isEmpty && AWApps.encode([]) == nil && AWApps.encode(["/a", "/b"]) == "/a\n/b",
              "the app list in a widget's config skips blanks and duplicates")
        check(AWApps.defaults(installed: ["/1", "/2", "/3"], count: 2) == ["/1", "/2"] && AWApps.defaults(installed: [], count: 4).isEmpty, "a fresh widget takes the first installed well-known apps")
        check(AWHub.paths(["apps": (1...9).map { "/\($0)" }.joined(separator: "\n")]).count == AWHub.limit && AWGrid.paths(["apps": "/1\n/2\n/3\n/4\n/5"]).count == AWGrid.slots,
              "the hub holds six apps and the grid four")
        check(AWApps.known.count == Set(AWApps.known.map(\.name)).count && AWApps.known.allSatisfy { !$0.bundleIDs.isEmpty }, "the well-known app list has unique names and bundle ids")
    }

    private static func workday(_ check: (Bool, String) -> Void) {
        let w = AWWorkday.self
        check(w.parse("08:00-16:00") == .init(start: 480, end: 960) && w.parse("8-16") == .init(start: 480, end: 960)
              && w.parse("8.30 – 16.15") == .init(start: 510, end: 975) && w.parse(" 09:00 - 17:30 ") == .init(start: 540, end: 1050),
              "working hours are read as 08:00-16:00, 8-16 or 8.30 – 16.15")
        check(w.parse("16:00-08:00") == nil && w.parse("8-8") == nil && w.parse("abc") == nil && w.parse("8:75-17") == nil && w.parse(nil) == nil && w.parse("8-25") == nil,
              "nonsense working hours are refused")
        check(w.format(.init(start: 510, end: 975)) == "08:30-16:15" && w.hours([:]) == .standard && w.hours(["hours": "junk"]) == .standard, "hours format back, and fall back to 08:00-16:00")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Oslo")!
        cal.firstWeekday = 2
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }   // 14 Dec 2026 is a Monday
        check(w.state(now: at(14, 7, 30), hours: .standard, calendar: cal) == .before(minutesUntil: 30), "before the day: minutes until it starts")
        check(w.state(now: at(14, 12), hours: .standard, calendar: cal) == .working(fraction: 0.5, minutesLeft: 240), "at noon the day is half done with four hours left")
        check(w.state(now: at(14, 8), hours: .standard, calendar: cal) == .working(fraction: 0, minutesLeft: 480) && w.state(now: at(14, 16), hours: .standard, calendar: cal) == .after,
              "the day starts at the start time and is over at the end time")
        check(w.state(now: at(19, 12), hours: .standard, calendar: cal) == .off && w.state(now: at(20, 12), hours: .standard, calendar: cal) == .off
              && w.state(now: at(19, 12), hours: .standard, weekends: true, calendar: cal) == .working(fraction: 0.5, minutesLeft: 240), "weekends are off unless counted")
        check(w.left(200) == ("3:20", "left") && w.left(60) == ("1:00", "left") && w.left(45) == ("45", "min left") && w.left(0) == ("1", "min left"), "time left reads 3:20 or 45 min")
    }

    // MARK: App Time

    private static func appTime(_ check: (Bool, String) -> Void) {
        let t = AWAppTime.self
        check(t.credit(elapsed: 300, idle: 10) == 300 && t.credit(elapsed: 300, idle: 120) == 300 && t.credit(elapsed: 600, idle: 400) == 200 && t.credit(elapsed: 100, idle: 400) == 0
              && t.credit(elapsed: -5, idle: 0) == 0 && t.credit(elapsed: 40 * 3600, idle: 0) == 12 * 3600,
              "time in the front app drops the minutes nobody was at the Mac, and ignores clock jumps")
        check(t.short(0).value == "0" && t.short(59 * 60 + 59) == ("59", "min") && t.short(3600) == ("1:00", "h") && t.short(4 * 3600 + 12 * 60 + 40) == ("4:12", "h")
              && t.long(30) == "under a minute" && t.long(65 * 60) == "1 h 05 min" && t.long(42 * 60) == "42 min", "app time reads as 42 min or 4:12 h")
        var day = AWAppTime.Day(day: "d", seconds: ["b": 100, "a": 100, "c": 500, "z": 0.4])
        check(t.top(day, count: 2).map(\.id) == ["c", "a"] && t.total(day) == 700.4 && t.top(day, count: 9).count == 3, "the top apps are longest first, ties by name, specks left out")
        day.seconds = [:]
        // The model, with its own clock: a morning in Safari, a call in Teams, then the Mac goes idle.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aw-time-\(UUID().uuidString)")
        let file = dir.appendingPathComponent("app-time.json")
        defer { try? FileManager.default.removeItem(at: dir) }
        let m = AWAppTimeModel(file: file)
        let base = appCalendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        m.activate("com.apple.Safari", now: base, idle: 0)
        m.activate("com.microsoft.teams2", now: base.addingTimeInterval(1800), idle: 5)
        m.activate("com.apple.Safari", now: base.addingTimeInterval(2700), idle: 0)
        m.activate(Bundle.main.bundleIdentifier, now: base.addingTimeInterval(3000), idle: 0)   // DockDock itself doesn't count
        m.launched(now: base.addingTimeInterval(3010))
        m.activate("com.apple.Safari", now: base.addingTimeInterval(3300), idle: 0)
        m.pause(now: base.addingTimeInterval(3900), idle: 360)   // locked after 6 idle minutes: those aren't counted
        let d = m.days[AWAppTime.dayKey(base)]
        check(d?.seconds["com.apple.Safari"] == 1800 + 300 + 240 && d?.seconds["com.microsoft.teams2"] == 900 && d?.switches == 4 && d?.launches == 1,
              "front-app time adds up per app, skips DockDock itself and idle time, and counts switches and launches \(String(describing: d))")
        m.activate("com.apple.Notes", now: base.addingTimeInterval(4000), idle: 0)
        check(m.today(now: base.addingTimeInterval(4600)).seconds["com.apple.Notes"] == 600, "today includes the stretch still running")
        m.save()
        let again = AWAppTimeModel(file: file)
        again.load()
        check(again.days[AWAppTime.dayKey(base)]?.seconds["com.apple.Safari"] == 2340, "the time log is kept on disk and read back")
        let old = ["2026-01-01": AWAppTime.Day(day: "2026-01-01"), AWAppTime.dayKey(base): AWAppTime.Day(day: AWAppTime.dayKey(base))]
        check(AWAppTime.prune(old, keep: 7, today: base).keys.sorted() == [AWAppTime.dayKey(base)], "only the last week of app time is kept")
        again.resetToday(now: base)
        check(again.days[AWAppTime.dayKey(base)] == nil, "Reset Today clears today")
    }

    // MARK: Memory, ports, microphone

    private static func system(_ check: (Bool, String) -> Void) {
        let ps = """
          1048576 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
           524288 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper
              2048 /usr/libexec/logd
           204800 /System/Applications/Mail.app/Contents/MacOS/Mail
             1024 Slack Helper
            bad line
        """
        let all = AWMemory.parse(ps)
        check(all.map(\.path) == ["/Applications/Google Chrome.app", "/System/Applications/Mail.app"] && all[0].bytes == (1048576 + 524288) * 1024,
              "app memory sums an app's helper processes into the app, in bytes, and skips daemons and junk \(all.map(\.path))")
        check(AWMemory.parse(ps, include: { $0.contains("Mail") }).count == 1 && AWMemory.bundlePath(inCommand: "/Applications/X.app") == "/Applications/X.app"
              && AWMemory.bundlePath(inCommand: "/bin/zsh") == nil && AWMemory.bundlePath(inCommand: "Slack") == nil, "only the apps asked about are listed")
        let ram: UInt64 = 16_000_000_000
        check(AWMemory.tint(1_000_000_000, of: ram, base: .blue) == .blue && AWMemory.tint(4_500_000_000, of: ram, base: .blue) == .orange && AWMemory.tint(7_000_000_000, of: ram, base: .blue) == .red,
              "a hog turns orange at a quarter of the RAM and red at 40 %")

        let lsof = """
        p501
        cnode
        f20
        n*:3000
        f21
        n[::1]:3000
        p502
        cpython3
        f5
        n127.0.0.1:8000
        p503
        crapportd
        f9
        n*:49152
        p504
        cControlCenter
        f9
        n*:5000
        p505
        cnginx
        f9
        n*:80
        """
        let ports = AWPorts.parse(lsof)
        check(ports.map(\.port) == [80, 3000, 5000, 8000, 49152] && ports.first { $0.port == 3000 }?.localOnly == false && ports.first { $0.port == 8000 }?.localOnly == true,
              "listening ports are read from lsof, IPv4 and IPv6 as one, open to the network if either is \(ports.map(\.port))")
        let shown = AWPorts.relevant(ports, appPIDs: [504])
        check(shown.map(\.port) == [3000, 8000], "dev ports leave out system daemons, apps in the dock and ports below 1024")
        check(AWPorts.parse("").isEmpty && AWPorts.parse("p1\ncx\nnno colon").isEmpty && AWPorts.parse("p1\ncx\nn*:99999").isEmpty && AWPorts.url(ports[1])?.absoluteString == "http://localhost:3000", "bad lsof output gives no ports")

        check(AWOnAir.clock(0) == "0:00" && AWOnAir.clock(247) == "4:07" && AWOnAir.clock(3729) == "1:02:09" && AWOnAir.clock(-4) == "0:00", "the On Air timer reads 4:07 or 1:02:09")
        let air = AWOnAirModel()
        let t0 = Date()
        air.set(true, now: t0)
        air.set(true, now: t0.addingTimeInterval(30))
        check(air.live && air.since == t0, "On Air starts counting when the microphone comes on and keeps the start time")
        air.set(false, now: t0.addingTimeInterval(60))
        check(!air.live && air.since == nil, "On Air stops when the microphone does")
    }

    // MARK: Files

    private static func files(_ check: (Bool, String) -> Void) {
        check(AWShots.isScreenCapture(name: "Screenshot 2026-12-15 at 10.00.00.png") && AWShots.isScreenCapture(name: "Skjermbilde 2026-12-15 kl. 10.00.00.png")
              && AWShots.isScreenCapture(name: "Screen Recording 2026-12-15.mov") && AWShots.isScreenCapture(name: "Bildschirmfoto 2026-12-15.png")
              && !AWShots.isScreenCapture(name: "Holiday.png") && !AWShots.isScreenCapture(name: "Screenshot notes.txt") && !AWShots.isScreenCapture(name: "screenshot.png"),
              "screenshots are recognised by name in macOS's languages, and a note called Screenshot is not one")
        let now = Date()
        func f(_ n: String, _ ago: Double) -> AWShots.File { AWShots.File(url: URL(fileURLWithPath: "/tmp/\(n).png"), date: now.addingTimeInterval(-ago)) }
        check(AWShots.newest([f("a", 300), f("b", 10), f("c", 5000), f("d", 60)], count: 3).map(\.id) == ["/tmp/b.png", "/tmp/d.png", "/tmp/a.png"], "the shelf shows the newest screenshots first")
        check(AWShots.age(10) == "now" && AWShots.age(300) == "5 min" && AWShots.age(7200) == "2 h" && AWShots.age(3 * 86400) == "3 d", "screenshot age reads 5 min, 2 h, 3 d")

        check(AWDownloads.isPartial("a.zip.crdownload") && AWDownloads.isPartial("movie.mp4.download") && AWDownloads.isPartial("x.PART") && !AWDownloads.isPartial("a.zip"), "unfinished browser downloads are recognised by their extension")
        check(AWDownloads.speed(before: ["a": 1000, "b": 5000], now: ["a": 3000, "b": 5000, "c": 99], seconds: 2) == 1000 && AWDownloads.speed(before: ["a": 9000], now: ["a": 100], seconds: 4) == 0
              && AWDownloads.speed(before: [:], now: ["a": 5], seconds: 0) == 0, "download speed counts growth of files seen twice, never a negative rate")
        check(AWDownloads.rate(3_200_000) == "3.2 MB/s" && AWDownloads.rate(840_000) == "840 kB/s", "speed reads 3.2 MB/s")
        let d = URL(fileURLWithPath: "/tmp/dl", isDirectory: true)
        let entries = [AWDownloads.Entry(url: d.appendingPathComponent("a.pdf"), size: 1, date: now), AWDownloads.Entry(url: d.appendingPathComponent("b.zip.part"), size: 1, date: now),
                       AWDownloads.Entry(url: d.appendingPathComponent("c.pdf"), size: 1, date: now.addingTimeInterval(-3 * 86400))]
        check(AWDownloads.finishedToday(entries, now: now) == 1, "today's count leaves out unfinished and older downloads")

        let home = NSHomeDirectory()
        check(AWDocs.keep(home + "/Documents/Budget.xlsx") && AWDocs.keep(home + "/Desktop/x.pdf") && !AWDocs.keep(home + "/Library/Caches/x.pdf") && !AWDocs.keep(home + "/.config/a.md")
              && !AWDocs.keep(home + "/Developer/app/node_modules/x/readme.md") && !AWDocs.keep(home + "/Downloads/setup.dmg") && !AWDocs.keep("/Applications/X.app") && !AWDocs.keep(home + "/Documents/a.log"),
              "recent documents leave out libraries, hidden folders, build folders, apps and disk images")
        let docs = [AWDocs.Doc(url: URL(fileURLWithPath: "/u/a.docx"), used: now.addingTimeInterval(-50)), AWDocs.Doc(url: URL(fileURLWithPath: "/u/b.docx"), used: now.addingTimeInterval(-10)),
                    AWDocs.Doc(url: URL(fileURLWithPath: "/u/a.docx"), used: now.addingTimeInterval(-70))]
        check(AWDocs.sorted(docs, limit: 5).map(\.name) == ["b.docx", "a.docx"] && AWDocs.sorted(docs, limit: 1).count == 1, "recent documents are newest first, each once")
    }

    // MARK: Timesheet

    private static func timesheet(_ check: (Bool, String) -> Void) {
        let w = AWTimesheet.self
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Oslo")!
        cal.firstWeekday = 2
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }   // 14 Dec 2026 is a Monday
        let a = w.split(from: at(14, 22), to: at(15, 2), calendar: cal)
        check(a.map(\.0) == ["2026-12-14", "2026-12-15"] && a.map(\.1) == [7200, 7200], "a stretch over midnight splits between the two days")
        check(w.split(from: at(14, 1), to: at(15, 20), calendar: cal).reduce(0.0) { $0 + $1.1 } == 16 * 3600 && w.split(from: at(14, 9), to: at(14, 8), calendar: cal).isEmpty, "a timer left running is capped at 16 hours; backwards time is nothing")
        var s = w.started(AWTimesheet.Sheet(), at: at(14, 9))
        check(w.seconds(on: at(14, 12), s, now: at(14, 12, 30), calendar: cal) == 3.5 * 3600, "a running timer counts into today")
        s = w.stopped(s, at: at(14, 12), calendar: cal)
        s = w.stopped(w.started(s, at: at(14, 13)), at: at(14, 17), calendar: cal)
        check(s.start == nil && s.days["2026-12-14"] == 7 * 3600, "stopping stores the time, and a second stretch adds to it")
        s = w.stopped(w.started(s, at: at(16, 8)), at: at(16, 16), calendar: cal)
        check(w.weekSeconds(s, now: at(17, 12), calendar: cal) == 15 * 3600 && w.weekSeconds(s, now: at(20, 12), calendar: cal) == 15 * 3600 && w.weekSeconds(s, now: at(21, 12), calendar: cal) == 0,
              "the week runs Monday to Sunday and starts over on Monday")
        let cfg = ["ts": w.encodeDays(s) ?? "", "tsStart": "1800000000"]
        check(w.sheet(cfg).days == s.days && w.sheet(cfg).start == Date(timeIntervalSince1970: 1_800_000_000) && w.sheet(["ts": "junk;2026-12-14=abc;x=5=6"]).days.isEmpty && w.encodeDays(AWTimesheet.Sheet()) == nil,
              "the timesheet round trips through the widget's config and shrugs off junk")
        check(w.adjusted(s, by: -99999, now: at(14, 12), calendar: cal).days["2026-12-14"] == 0 && w.adjusted(s, by: 900, now: at(14, 12), calendar: cal).days["2026-12-14"] == 7 * 3600 + 900, "corrections never take a day below zero")
        check(w.hm(0) == "0:00" && w.hm(27000) == "7:30" && w.hm(135000) == "37:30" && w.target([:]) == 37.5 && w.target(["tsTarget": "40"]) == 40 && w.target(["tsTarget": "999"]) == 37.5, "hours read 7:30, and the target defaults to 37.5")
        let old = AWTimesheet.Sheet(days: ["2026-12-14": 100, "2026-01-01": 100], start: nil).pruned(now: at(15, 12), calendar: cal)
        check(old.days.keys.sorted() == ["2026-12-14"], "five weeks of timesheet days are kept")
    }

    private static func registration(_ check: (Bool, String) -> Void) {
        let specs = AppWidgets.specs
        let raws = specs.map(\.raw)
        check(Set(raws).count == raws.count && raws.allSatisfy { WidgetKind(rawValue: $0)?.spec != nil }, "\(raws.count) app widgets are registered with unique ids")
        check(WidgetKind.allCases.suffix(raws.count).map(\.rawValue) == raws, "the app widgets are the newest cases, in registry order")
        check(Set(AppWidgets.gallery.keys) == Set(raws) && AppWidgets.gallery.values.allSatisfy { !$0.blurb.isEmpty && $0.blurb.count <= 105 && !$0.blurb.contains("!") && !$0.keywords.isEmpty },
              "each app widget has a gallery blurb and search words")
        check(AppWidgets.gallery.values.allSatisfy { $0.need?.kind != .internet }, "no app widget talks to the internet")
        check(AppWidgets.noMenu.isSubset(of: Set(raws)) && AppWidgets.ownsDrag.isSubset(of: Set(raws)) && raws.filter { !AppWidgets.noMenu.contains($0) }.allSatisfy { WidgetRegistry.hasMenu($0) },
              "widgets with a menu are known to the registry")
        check(specs.allSatisfy { WidgetKind.categories.contains($0.category) && $0.widthFactor >= 1 && $0.widthFactor <= 3 }, "app widgets have a known category and a sane width")
    }

    /// Every tile and popover draws as a gallery preview, also while hovered, at three sizes, light and dark.
    private static func rendering(_ check: (Bool, String) -> Void) {
        MainActor.assumeIsolated {
            var bad: [String] = []
            for spec in AppWidgets.specs {
                for size in [24.0, 44.0, 72.0] {
                    for dark in [false, true] {
                        var item = DockItem(kind: .widget)
                        item.widget = WidgetKind(rawValue: spec.raw)
                        let ctx = WidgetContext(item: item, size: size, tiles: true, accent: .blue, interactive: false, openPopover: {}, closePopover: {})
                        let tile = WidgetRegistry.view(spec.raw, ctx: ctx).environment(\.wmHovered, true).environment(\.colorScheme, dark ? .dark : .light)
                        let img = ImageRenderer(content: tile).nsImage
                        if (img?.size.width ?? 0) < 20 || (img?.size.height ?? 0) < 20 { bad.append("\(spec.raw)@\(Int(size))") }
                        if spec.hasPopover {
                            let pop = ImageRenderer(content: WidgetRegistry.popover(spec.raw, ctx: ctx)).nsImage
                            if (pop?.size.width ?? 0) < 20 { bad.append("\(spec.raw) popover") }
                        }
                    }
                }
            }
            check(bad.isEmpty, "the app widgets draw at three sizes, light and dark, tile and popover \(bad)")
        }
    }
}
