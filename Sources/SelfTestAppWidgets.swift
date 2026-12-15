import AppKit
import SwiftUI

/// Self-test checks for the app widgets (Sources/Widgets/AppWidgets*.swift): pure logic and registration, no Accessibility,
/// no network, no permission prompts. Called from `SelfTest.run`.
enum SelfTestAppWidgets {
    static func run(_ check: (Bool, String) -> Void) {
        badges(check)
        hub(check)
        workday(check)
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
