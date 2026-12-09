import AppKit
import SwiftUI

// New widgets, part 4 (time and everyday, no permissions): Week Number, Moon Phase, Mac Tips, Counter, Eye Break, Focus.
// Clock-like tiles update once an hour at most; Eye Break only schedules its next change while it's running.

// MARK: - 18. Week Number

enum NWWeek {
    struct Info: Equatable {
        var week: Int
        var yearOfWeek: Int
        var dayOfYear: Int
        var daysInYear: Int
        var quarter: Int
        var daysLeft: Int
    }

    /// ISO 8601 weeks (Monday first, week 1 holds the year's first Thursday), the numbering most of Europe uses.
    static func info(_ date: Date, timeZone: TimeZone = .current) -> Info {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = timeZone
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = timeZone
        let day = greg.ordinality(of: .day, in: .year, for: date) ?? 1
        let days = greg.range(of: .day, in: .year, for: date)?.count ?? 365
        let month = greg.component(.month, from: date)
        return Info(week: iso.component(.weekOfYear, from: date), yearOfWeek: iso.component(.yearForWeekOfYear, from: date),
                    dayOfYear: day, daysInYear: days, quarter: (month - 1) / 3 + 1, daysLeft: days - day)
    }
}

struct WeekNumberWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 3600)) { tl in content(tl.date) }
            } else {
                content(Date())
            }
        }
        .nwTile(ctx)
        .help("ISO week number, day of the year and quarter")
    }

    private func content(_ date: Date) -> some View {
        let i = NWWeek.info(date)
        return nwValueTile(ctx, symbol: "calendar.badge.clock", caption: "Week", value: "\(i.week)", detail: "Day \(i.dayOfYear) · Q\(i.quarter)")
    }
}

struct WeekNumberWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let i = NWWeek.info(Date())
        Button("\(i.daysLeft) days left in \(i.yearOfWeek)") {}.disabled(true)
        Button("Open Calendar") { NW.openApp("/System/Applications/Calendar.app") }
    }
}

// MARK: - 19. Moon Phase

enum NWMoon {
    static let synodic = 29.530588853
    /// A new moon: 6 Jan 2000, 18:14 UTC, as Julian date.
    private static let epoch = 2_451_550.1

    static func julian(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2_440_587.5 }

    /// 0 = new moon, 0.5 = full moon, back to 1 = new again. The mean cycle is accurate to about a day, plenty for a tile.
    static func cycle(_ date: Date) -> Double {
        let d = (julian(date) - epoch) / synodic
        return d - d.rounded(.down)
    }

    static func illumination(_ f: Double) -> Double { (1 - cos(2 * .pi * f)) / 2 }

    static func phase(_ f: Double) -> (name: String, symbol: String) {
        switch f {
        case ..<0.03, 0.97...: return ("New Moon", "moonphase.new.moon")
        case ..<0.22: return ("Waxing Crescent", "moonphase.waxing.crescent")
        case ..<0.28: return ("First Quarter", "moonphase.first.quarter")
        case ..<0.47: return ("Waxing Gibbous", "moonphase.waxing.gibbous")
        case ..<0.53: return ("Full Moon", "moonphase.full.moon")
        case ..<0.72: return ("Waning Gibbous", "moonphase.waning.gibbous")
        case ..<0.78: return ("Last Quarter", "moonphase.last.quarter")
        default: return ("Waning Crescent", "moonphase.waning.crescent")
        }
    }

    /// The next time the cycle reaches `target` (0 new, 0.5 full).
    static func next(_ target: Double, after date: Date) -> Date {
        var wait = target - cycle(date)
        if wait <= 0.001 { wait += 1 }
        return date.addingTimeInterval(wait * synodic * 86400)
    }
}

struct MoonPhaseWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 3600)) { tl in content(tl.date) }
            } else {
                content(Date(timeIntervalSince1970: 1_782_000_000))
            }
        }
        .nwTile(ctx, width: 1.3)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }

    private func content(_ date: Date) -> some View {
        let s = ctx.size
        let f = NWMoon.cycle(date)
        let p = NWMoon.phase(f)
        return VStack(spacing: s * 0.03) {
            Image(systemName: p.symbol).font(.system(size: s * 0.34)).symbolRenderingMode(.hierarchical).foregroundStyle(ctx.accent)
            Text(p.name).font(.system(size: s * 0.13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(NW.percent(NWMoon.illumination(f)) + " lit").font(.system(size: s * 0.12)).foregroundStyle(.secondary)
        }
        .help("\(p.name), \(NW.percent(NWMoon.illumination(f))) lit")
    }
}

struct MoonPhaseWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        let now = Date()
        let f = NWMoon.cycle(now)
        let p = NWMoon.phase(f)
        let fmt = mwFormatter("EEE d MMM")
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Moon", symbol: p.symbol)
            nwRow("Phase", p.name)
            nwRow("Lit", NW.percent(NWMoon.illumination(f)))
            nwRow("Age", NW.number(f * NWMoon.synodic) + " days")
            Divider()
            nwRow("Next full moon", fmt.string(from: NWMoon.next(0.5, after: now)))
            nwRow("Next new moon", fmt.string(from: NWMoon.next(0, after: now)))
            Text("Worked out on this Mac from the average lunar cycle, so it can be off by a day. The picture is the northern hemisphere's view.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .nwPopover()
    }
}

// MARK: - 20. Mac Tips

enum NWTips {
    struct Tip: Identifiable, Equatable {
        var id: String { keys }
        let keys: String
        let text: String
    }

    static let all: [Tip] = [
        Tip(keys: "⌘⇧4", text: "Screenshot of a selection. Press Space for one window."),
        Tip(keys: "⌘⇧5", text: "Screenshot and screen recording toolbar."),
        Tip(keys: "⌃⌘⇧4", text: "Screenshot of a selection, copied instead of saved."),
        Tip(keys: "⌘⇧3", text: "Screenshot of the whole screen."),
        Tip(keys: "⌘Space", text: "Spotlight: open apps, find files, do sums."),
        Tip(keys: "⌘⇧.", text: "Show or hide hidden files in Finder and in open dialogs."),
        Tip(keys: "⌥⌘Esc", text: "Force Quit an app that has stopped responding."),
        Tip(keys: "⌃⌘Q", text: "Lock the screen at once."),
        Tip(keys: "⌃⌘Space", text: "Emoji and symbols picker in any text field."),
        Tip(keys: "⌘`", text: "Switch between windows of the same app."),
        Tip(keys: "⌥⌘D", text: "Show or hide the Dock."),
        Tip(keys: "⌘⇧G", text: "Go to a folder by typing its path, in Finder or a file dialog."),
        Tip(keys: "Space", text: "Quick Look: preview the selected file in Finder."),
        Tip(keys: "⌥⌘H", text: "Hide every app except the one you're in."),
        Tip(keys: "⌘⇧T", text: "Reopen the tab you just closed in Safari and Chrome."),
        Tip(keys: "⌃⌘F", text: "Full screen for the front window."),
        Tip(keys: "⌥⇧⌘V", text: "Paste and match the style of the surrounding text."),
        Tip(keys: "⌘,", text: "Open the settings of the app you're in."),
        Tip(keys: "⌃↑", text: "Mission Control: all your windows and Spaces."),
        Tip(keys: "⌃← →", text: "Move between full-screen apps and Spaces."),
        Tip(keys: "⌘I", text: "Get Info on the selected file or folder."),
        Tip(keys: "⌘⌫", text: "Move the selected file to the Trash."),
        Tip(keys: "⌘⇧⌫", text: "Empty the Trash."),
        Tip(keys: "⌥⌘V", text: "In Finder, paste copied files by moving them."),
        Tip(keys: "⌘Tab Q", text: "While the app switcher is open, press Q to quit the highlighted app or H to hide it."),
        Tip(keys: "⌃⌘D", text: "Look up the word under the pointer."),
        Tip(keys: "⌘⇧N", text: "New folder in Finder."),
        Tip(keys: "⌘1 2 3 4", text: "Finder views: icons, list, columns, gallery."),
        Tip(keys: "⌥⌘P", text: "Show the path bar at the bottom of Finder windows."),
        Tip(keys: "⌥⌘M", text: "Minimise every window of the app."),
        Tip(keys: "⌥⌘Space", text: "Open a Finder search window."),
        Tip(keys: "⌃A ⌃E", text: "Jump to the start or end of the line, in any text field."),
        Tip(keys: "⌃K", text: "Delete from the cursor to the end of the line."),
        Tip(keys: "⌘← →", text: "Jump to the start or end of the line."),
        Tip(keys: "⌥⌫", text: "Delete the previous word."),
        Tip(keys: "⌥ + green", text: "Option-click the green window button to zoom instead of full screen."),
        Tip(keys: "⌥ + Wi-Fi", text: "Option-click the Wi-Fi menu bar icon for signal strength and more."),
        Tip(keys: "⌘D", text: "Duplicate the selected file in Finder."),
    ]

    /// The tip for a day; `offset` lets a click step to the next one. Same day, same tip.
    static func tip(day: Int, offset: Int = 0) -> Tip {
        let n = all.count
        return all[(((day + offset) % n) + n) % n]
    }
}

final class NWTipsModel: ObservableObject {
    static let shared = NWTipsModel()
    @Published private(set) var offset: [UUID: Int] = [:]
    private init() {}
    func next(_ id: UUID) { offset[id] = (offset[id] ?? 0) + 1 }
    func forget(_ id: UUID) { offset[id] = nil }
}

struct MacTipsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWTipsModel.shared

    var body: some View {
        let s = ctx.size
        let t = NWTips.tip(day: mwDayNumber(), offset: ctx.interactive ? m.offset[ctx.item.id] ?? 0 : 0)
        VStack(spacing: s * 0.05) {
            Text(t.keys).font(.system(size: s * 0.27, weight: .semibold, design: .rounded)).foregroundStyle(ctx.accent)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(t.text).font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .nwTile(ctx, width: 2)
        .onTapGesture { if ctx.interactive { m.next(ctx.item.id) } }
        .help(t.keys + ": " + t.text + " (click for another tip)")
    }
}

struct MacTipsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Another Tip") { NWTipsModel.shared.next(ctx.item.id) }
        Button("All Tips…") { ctx.openPopover() }
    }
}

struct MacTipsWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            nwPopoverHeader("Mac Tips", symbol: "lightbulb")
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(NWTips.all) { t in
                        HStack(alignment: .top, spacing: 10) {
                            Text(t.keys).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(ctx.accent)
                                .frame(width: 78, alignment: .leading)
                            Text(t.text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(height: 320)
        }
        .nwPopover(width: 360)
    }
}

// MARK: - 21. Counter

enum NWCounter {
    static func dayKey(_ date: Date = Date()) -> String { mwFormatter("yyyy-MM-dd").string(from: date) }

    /// The count to show: a daily counter starts again at 0 on a new day.
    static func value(count: String?, day: String?, today: String, daily: Bool) -> Int {
        guard let n = Int(count ?? "") else { return 0 }
        if daily && day != today { return 0 }
        return max(0, n)
    }
}

struct CounterWidget: View {
    let ctx: WidgetContext

    static func current(_ ctx: WidgetContext) -> Int {
        NWCounter.value(count: ctx.config["count"], day: ctx.config["day"], today: NWCounter.dayKey(), daily: ctx.config["daily"] != "0")
    }

    var body: some View {
        let s = ctx.size
        let n = ctx.interactive ? Self.current(ctx) : 7
        VStack(spacing: s * 0.03) {
            Text("\(n)").font(.system(size: s * (n >= 1000 ? 0.28 : 0.4), weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(ctx.config["daily"] == "0" ? "total" : "today").font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary)
        }
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { Self.add(ctx, 1) } }
        .help("Click to count one more. Right-click for undo and reset.")
    }

    static func add(_ ctx: WidgetContext, _ delta: Int) {
        let n = max(0, current(ctx) + delta)
        ctx.setConfig("count", String(n))
        ctx.setConfig("day", NWCounter.dayKey())
    }
}

struct CounterWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Count One Less") { CounterWidget.add(ctx, -1) }
        Button("Reset to 0") { ctx.setConfig("count", "0") }
        Button(ctx.config["daily"] == "0" ? "Start Again Every Day" : "Keep Counting Across Days") {
            ctx.setConfig("daily", ctx.config["daily"] == "0" ? nil : "0")
            ctx.setConfig("count", String(CounterWidget.current(ctx)))
            ctx.setConfig("day", NWCounter.dayKey())
        }
    }
}

// MARK: - 22. Eye Break (20-20-20)

/// Every 20 minutes, look at something 20 feet (6 m) away for 20 seconds. The timer only exists while it's running.
struct NWEyeBreak: Equatable {
    enum Phase: Equatable { case stopped, working, resting }
    var phase = Phase.stopped
    var end = Date.distantFuture
    var workSeconds: TimeInterval = 20 * 60
    var restSeconds: TimeInterval = 20

    mutating func start(now: Date) { phase = .working; end = now.addingTimeInterval(workSeconds) }
    mutating func stop() { phase = .stopped; end = .distantFuture }

    /// Moves to the next phase when the current one is over; returns true when it changed.
    @discardableResult
    mutating func advance(now: Date) -> Bool {
        guard phase != .stopped, now >= end else { return false }
        if phase == .working { phase = .resting; end = now.addingTimeInterval(restSeconds) } else { phase = .working; end = now.addingTimeInterval(workSeconds) }
        return true
    }

    func remaining(now: Date) -> TimeInterval { max(0, end.timeIntervalSince(now)) }

    static func text(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 60 ? "\(s / 60) min" : "\(s) s"
    }
}

final class NWEyeBreakModel: ObservableObject {
    static let shared = NWEyeBreakModel()
    @Published private(set) var state = NWEyeBreak()
    private var timer: Timer?
    private init() {}

    func toggle() {
        if state.phase == .stopped { start() } else { stop() }
    }

    func setWork(minutes: Int) {
        state.workSeconds = TimeInterval(minutes * 60)
        if state.phase == .working { start() }
    }

    private func start() {
        state.start(now: Date())
        schedule()
    }

    private func stop() {
        state.stop()
        timer?.invalidate()
        timer = nil
    }

    /// One timer for the end of the current phase, not a ticking one.
    private func schedule() {
        timer?.invalidate()
        guard state.phase != .stopped else { return }
        let t = Timer(fire: state.end, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.state.advance(now: Date()) { NSSound(named: "Glass")?.play() }
            self.schedule()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

struct EyeBreakWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWEyeBreakModel.shared

    var body: some View {
        let st = ctx.interactive ? m.state : NWEyeBreak(phase: .working, end: Date().addingTimeInterval(14 * 60))
        Group {
            if ctx.interactive && st.phase != .stopped {
                // Once a second while resting (the countdown is short), every 15 s while working.
                VisibleTimeline(.periodic(from: .now, by: st.phase == .resting ? 1 : 15)) { tl in content(st, now: tl.date) }
            } else {
                content(st, now: Date())
            }
        }
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { m.toggle() } }
        .help("Eye break: every 20 minutes, look 20 feet away for 20 seconds. Click to start or stop.")
    }

    private func content(_ st: NWEyeBreak, now: Date) -> some View {
        let s = ctx.size
        let resting = st.phase == .resting
        return VStack(spacing: s * 0.04) {
            Image(systemName: st.phase == .stopped ? "eye" : (resting ? "eye.trianglebadge.exclamationmark" : "eye.fill"))
                .font(.system(size: s * 0.3, weight: .medium)).foregroundStyle(resting ? Color.orange : ctx.accent)
            Text(st.phase == .stopped ? "Eye Break" : (resting ? "Look away \(NWEyeBreak.text(st.remaining(now: now)))" : "in " + NWEyeBreak.text(st.remaining(now: now))))
                .font(.system(size: s * 0.13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

struct EyeBreakWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWEyeBreakModel.shared
    var body: some View {
        Button(m.state.phase == .stopped ? "Start" : "Stop") { m.toggle() }
        Menu("Work for") {
            ForEach([20, 30, 45], id: \.self) { mins in Button("\(mins) minutes") { m.setWork(minutes: mins) } }
        }
    }
}

// MARK: - 23. Focus

enum NWFocus {
    /// Mode identifiers of the Focus modes that are on, from `Assertions.json` in the Do Not Disturb database.
    /// Searches the whole document so a changed nesting doesn't break it.
    static func activeModes(_ json: Any) -> [String] {
        var out: [String] = []
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                for (k, x) in d {
                    if k == "assertionDetailsModeIdentifier", let s = x as? String { out.append(s) } else { walk(x) }
                }
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(json)
        return Array(Set(out)).sorted()
    }

    /// Names from `ModeConfigurations.json` (modeIdentifier -> name).
    static func names(_ json: Any) -> [String: String] {
        var out: [String: String] = [:]
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                if let id = d["modeIdentifier"] as? String, let name = d["name"] as? String { out[id] = name }
                d.values.forEach(walk)
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(json)
        return out
    }

    /// Built-in modes have well-known identifiers; custom ones come from the configuration file.
    static func name(_ id: String, names: [String: String]) -> String {
        if let n = names[id] { return n }
        let known = ["com.apple.donotdisturb.mode.default": "Do Not Disturb", "com.apple.sleep.sleep-mode": "Sleep",
                     "com.apple.focus.work": "Work", "com.apple.focus.personal-time": "Personal", "com.apple.focus.reading": "Reading",
                     "com.apple.focus.gaming": "Gaming", "com.apple.focus.fitness": "Fitness", "com.apple.focus.mindfulness": "Mindfulness",
                     "com.apple.focus.driving": "Driving", "com.apple.focus.reduce-interruptions": "Reduce Interruptions"]
        if let n = known[id] { return n }
        return id.split(separator: ".").last.map { $0.replacingOccurrences(of: "-", with: " ").capitalized } ?? "Focus"
    }

    enum Reading: Equatable {
        case needsAccess
        case off
        case on(String)
    }

    static let directory = NSHomeDirectory() + "/Library/DoNotDisturb/DB"

    static func read() -> Reading {
        let fm = FileManager.default
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: directory + "/Assertions.json"))
        } catch let e as NSError {
            // "Not permitted" means macOS is protecting the folder (Full Disk Access); a missing file means no Focus was ever set up.
            let denied = e.code == NSFileReadNoPermissionError || (e.userInfo[NSUnderlyingErrorKey] as? NSError).map { $0.code == Int(EPERM) || $0.code == Int(EACCES) } == true
            return denied ? .needsAccess : .off
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return .off }
        guard let first = activeModes(json).first else { return .off }
        let cfg = fm.contents(atPath: directory + "/ModeConfigurations.json").flatMap { try? JSONSerialization.jsonObject(with: $0) }
        return .on(name(first, names: cfg.map(names) ?? [:]))
    }
}

final class NWFocusModel: ObservableObject {
    static let shared = NWFocusModel()
    @Published private(set) var reading: NWFocus.Reading?
    private lazy var sampler = NWSampler(interval: 15, tick: { [weak self] in self?.refresh() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let r = NWFocus.read()
            DispatchQueue.main.async { self.reading = r }
        }
    }
}

struct FocusWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWFocusModel.shared

    var body: some View {
        let s = ctx.size
        let r = ctx.interactive ? m.reading : NWFocus.Reading.on("Work")
        VStack(spacing: s * 0.04) {
            switch r {
            case .on(let name):
                Image(systemName: "moon.fill").font(.system(size: s * 0.3)).foregroundStyle(Color.purple)
                Text(name).font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
            case .off:
                Image(systemName: "moon").font(.system(size: s * 0.3)).foregroundStyle(.secondary)
                Text("Focus off").font(.system(size: s * 0.14, weight: .semibold, design: .rounded))
            case .needsAccess:
                Image(systemName: "lock").font(.system(size: s * 0.28)).foregroundStyle(.secondary)
                Text("Needs access").font(.system(size: s * 0.13, weight: .semibold, design: .rounded))
            case nil:
                Image(systemName: "moon").font(.system(size: s * 0.3)).foregroundStyle(.secondary)
                Text("…").font(.system(size: s * 0.15, weight: .semibold))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .nwTile(ctx, width: 1.2)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture {
            guard ctx.interactive else { return }
            if m.reading == .needsAccess { NW.openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
            else { NW.openURL("x-apple.systempreferences:com.apple.Focus-Settings.extension") }
        }
        .help(helpText(r))
    }

    private func helpText(_ r: NWFocus.Reading?) -> String {
        switch r {
        case .on(let n): return "Focus: \(n). Click for Focus settings."
        case .off: return "No Focus is on. Click for Focus settings."
        case .needsAccess: return "macOS keeps the Focus state in a protected folder. Click to open Full Disk Access and allow DockDock to read it."
        case nil: return "Focus"
        }
    }
}

struct FocusWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Focus Settings") { NW.openURL("x-apple.systempreferences:com.apple.Focus-Settings.extension") }
        Button("Open Full Disk Access") { NW.openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
        Button("Refresh") { NWFocusModel.shared.refresh() }
    }
}
