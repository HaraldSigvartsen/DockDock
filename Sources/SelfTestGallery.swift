import AppKit
import SwiftUI

// Self-test checks for the widget gallery (WidgetGalleryModel.swift, WidgetGalleryWindow.swift). Called from
// `SelfTest.run`; add checks here, not in SelfTest.swift. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestGallery {
    static func run(_ check: (Bool, String) -> Void) {
        catalog(check)
        sections(check)
        search(check)
        selectionAndKeys(check)
        addFlow(check)
        MainActor.assumeIsolated { idle(check) }
    }

    /// Every widget has a plain one-line blurb and search words, and nothing in the table is left over.
    private static func catalog(_ check: (Bool, String) -> Void) {
        let kinds = WidgetKind.allCases
        let missing = kinds.filter { WidgetGalleryCatalog.entry($0)?.blurb.isEmpty != false }.map(\.rawValue)
        check(missing.isEmpty, "every widget has a blurb in the gallery \(missing)")
        let long = kinds.filter { WidgetGalleryCatalog.blurb($0).count > 105 || WidgetGalleryCatalog.blurb($0).contains("!") }.map(\.rawValue)
        check(long.isEmpty, "gallery blurbs are one short plain line \(long)")
        check(kinds.allSatisfy { !(WidgetGalleryCatalog.entry($0)?.keywords.isEmpty ?? true) }, "every widget has search keywords")
        let known = Set(kinds.map(\.rawValue))
        let stray = WidgetGalleryCatalog.entries.keys.filter { !known.contains($0) }
        check(stray.isEmpty, "the gallery table has no entries for widgets that don't exist \(stray)")
        check(kinds.allSatisfy { WidgetGalleryCatalog.need($0)?.detail.isEmpty != true }, "a widget that needs something says what")
    }

    private static func sections(_ check: (Bool, String) -> Void) {
        let all = WidgetKind.allCases
        let none = Set<WidgetKind>()
        let cats = DEModel.categories
        let perCat = cats.map { WidgetGalleryCatalog.count(.category($0), added: none) }
        check(perCat.reduce(0, +) == all.count && WidgetGalleryCatalog.count(.all, added: none) == all.count,
              "the category counts add up to all \(all.count) widgets (\(perCat))")
        let new = WidgetGalleryCatalog.newest
        let n = WidgetGalleryCatalog.newCount
        check(new.count == n && new.first == all.last && Set(new) == Set(all.suffix(n)) && WidgetGalleryCatalog.count(.new, added: none) == n,
              "New lists the \(n) newest widgets, newest first")
        check(WidgetGalleryCatalog.widgets(in: .added, added: [.clock, .trash]) == all.filter { $0 == .clock || $0 == .trash },
              "Added to this dock lists exactly the widgets on the dock")
        check(WidgetGalleryCatalog.sections.first == .all && WidgetGalleryCatalog.sections.count == 3 + cats.count, "the sidebar lists All, Added, New and every category")
        // The "All" grid groups by category in the sidebar's order and shows each widget once.
        let model = WidgetGalleryModel()
        model.section = .all
        let flat = model.groups.flatMap(\.items)
        check(flat.count == all.count && Set(flat).count == all.count && model.groups.map(\.title) == cats.map { Optional($0) },
              "the All grid shows every widget once, grouped by category")
    }

    private static func search(_ check: (Bool, String) -> Void) {
        let s = WidgetGalleryCatalog.search
        let clock = s("clock")
        check(clock.first == .clock && clock.contains(.analogClock) && clock.contains(.flipClock) && clock.contains(.worldClock),
              "search \"clock\" finds the clocks, the plain Clock first")
        check(s("BATTERY").contains(.battery) && s("battery").contains(.batteryHealth) && s("battery").contains(.btBatteries),
              "search ignores case and finds name and keyword matches")
        check(s("backup") == [.timeMachine], "search finds a widget by keyword (backup: Time Machine)")
        check(s("dark mode").contains(.darkMode) && s("mode dark").contains(.darkMode), "search takes several words in any order")
        check(s("controls").contains(.volume) && s("controls").allSatisfy { $0.category == "Controls" || WidgetGalleryCatalog.matches($0, query: "controls") },
              "search matches the category name")
        check(s("zzzz").isEmpty && s("   ").count == WidgetKind.allCases.count, "no match gives nothing; a blank query gives everything")
    }

    private static func selectionAndKeys(_ check: (Bool, String) -> Void) {
        let m = WidgetGalleryModel()
        m.choose(.category("Controls"))
        let list = m.visible
        check(m.selected == list.first && list == WidgetKind.allCases.filter { $0.category == "Controls" }, "choosing a section selects its first widget")
        m.move(.right, columns: 2)
        check(m.selected == list[1], "→ moves to the next card")
        m.move(.down, columns: 2)
        check(m.selected == list[3], "↓ moves a row down")
        m.move(.up, columns: 2); m.move(.left, columns: 2)
        check(m.selected == list[0], "↑ and ← go back")
        m.move(.up, columns: 2); m.move(.left, columns: 2)
        check(m.selected == list[0], "arrows stop at the first card")
        for _ in 0..<30 { m.move(.down, columns: 2) }
        check(m.selected.flatMap { list.firstIndex(of: $0) }.map { $0 >= list.count - 2 } == true, "↓ ends in the last row")
        m.selected = list[list.count - 3]
        m.move(.down, columns: 3)   // three columns: the last row is short, ↓ from above its gap lands on its last card
        check(m.selected == list.last, "↓ onto a shorter last row lands on its last card")
        m.query = "battery"
        m.fixSelection()
        check(m.selected.map { m.visible.contains($0) } == true && m.searching && m.heading.contains("battery"),
              "typing a search keeps the selection on a result")
        // "All" has one block per category: down from the last row of one block lands in the next.
        m.query = ""
        m.choose(.all)
        let first = m.groups[0].items
        m.selected = first.last
        m.move(.down, columns: 2)
        check(m.selected.map { m.groups[1].items.contains($0) } == true, "↓ from the end of one category continues in the next")
    }

    /// The add flow adds exactly one item, to the dock asked for and no other, like the Content page does.
    private static func addFlow(_ check: (Bool, String) -> Void) {
        let store = Store.shared
        let saved = store.config
        defer { store.config = saved; AppDelegate.shared?.syncDocks() }
        let a = store.config.docks[0].id
        let b = store.addDock()
        func widgets(_ d: UUID) -> [DockItem] { store.profile(forDock: d).items.filter { $0.kind == .widget } }
        check(store.profile(forDock: a).id != store.profile(forDock: b).id, "the gallery test has two docks with their own profiles")
        let model = WidgetGalleryModel(store: store)
        model.dockID = b
        let (na, nb, totalA, totalB) = (widgets(a).count, widgets(b).count, store.profile(forDock: a).items.count, store.profile(forDock: b).items.count)
        let id = model.add(.moonPhase)
        check(store.profile(forDock: b).items.count == totalB + 1 && widgets(b).count == nb + 1
              && store.profile(forDock: b).items.contains { $0.id == id && $0.widget == .moonPhase }
              && store.profile(forDock: a).items.count == totalA && widgets(a).count == na,
              "Add puts exactly one widget on the chosen dock and none on the other")
        check(model.counts[.moonPhase] == 1 && model.addedKinds.contains(.moonPhase) && model.count(.added) == Set(widgets(b).compactMap(\.widget)).count
              && model.justAdded[.moonPhase] != nil, "the card shows it as added once")
        model.add(.moonPhase)
        check(model.counts[.moonPhase] == 2 && store.profile(forDock: b).items.count == totalB + 2, "adding again adds a second one (the card shows the count)")
        // An explicit dock wins over the model's own, and Return adds the selected card.
        let ida = model.add(.counter, toDock: a)
        check(store.profile(forDock: a).items.contains { $0.id == ida } && !store.profile(forDock: b).items.contains { $0.id == ida },
              "Add to another dock goes there")
        model.selected = .dice
        let before = store.profile(forDock: b).items.count
        model.addSelected()
        check(store.profile(forDock: b).items.count == before + 1 && store.profile(forDock: b).items.contains { $0.widget == .dice },
              "Return adds the selected widget")
        // A deleted target dock falls back to the first one instead of crashing.
        store.deleteDock(b)
        check(model.targetDock == store.config.docks[0].id, "if the target dock is deleted the gallery adds to the first dock")
    }

    /// Opening the gallery doesn't start anything that keeps running: with it open, the main thread wakes up and the CPU
    /// works no more than without it (the window is see-through and doesn't take focus).
    @MainActor private static func idle(_ check: (Bool, String) -> Void) {
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        if locked || CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            print("skip  gallery idle (screen locked or display asleep)")
            return
        }
        let gallery = WidgetGalleryWindow.shared
        let model = WidgetGalleryModel.shared
        model.choose(.all)
        func measure(_ seconds: TimeInterval) -> (wakeups: Double, cpu: Double) {
            let counter = Wakeups()
            let cpu0 = cpuSeconds(), t0 = CACurrentMediaTime()
            spin(seconds)
            let secs = CACurrentMediaTime() - t0
            return (Double(counter.stop()) / secs, (cpuSeconds() - cpu0) / secs * 100)
        }
        spin(1)
        let base = measure(3)
        gallery.show(quietly: true)
        spin(1.5)   // draws its first cards
        check(gallery.window?.isVisible == true, "the gallery window opens")
        let open = measure(3)
        // Walking through every kind's preview and detail pane starts nothing either.
        for k in WidgetKind.allCases { model.selected = k; spin(0.02) }
        spin(1)
        let after = measure(3)
        gallery.window?.close()
        print(String(format: "      gallery idle: closed %.1f wakeups/s %.2f%% CPU, open %.1f/s %.2f%%, after browsing %.1f/s %.2f%%",
                     base.wakeups, base.cpu, open.wakeups, open.cpu, after.wakeups, after.cpu))
        check(open.wakeups <= base.wakeups + 3 && after.wakeups <= base.wakeups + 3,
              "the open gallery adds no timers: main-thread wakeups stay within 3/s of the closed baseline")
        check(open.cpu <= base.cpu + 1.5 && after.cpu <= base.cpu + 1.5, "the open gallery adds under 1.5 % of a core while idle")
    }

    private static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }

    private static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(u.ru_utime) + s(u.ru_stime)
    }

    /// Counts how often the main run loop wakes up (timers, display links, dispatches, events: any source).
    private final class Wakeups {
        private var observer: CFRunLoopObserver?
        fileprivate var count = 0
        init() {
            var ctx = CFRunLoopObserverContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                               retain: nil, release: nil, copyDescription: nil)
            observer = CFRunLoopObserverCreate(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0, { _, _, info in
                Unmanaged<Wakeups>.fromOpaque(info!).takeUnretainedValue().count += 1
            }, &ctx)
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        func stop() -> Int {
            if let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes) }
            observer = nil
            return count
        }
    }
}
