import AppKit
import AVFoundation
import SwiftUI

// New widgets, part 7 (wellness and focus): Posture, Breathe, Habit Tracker, Metronome, Soundscape and Quick Search.
// Nothing here runs in the background: timers are one-shot (posture, breathing, sleep timer) or exist only while the
// widget is started (metronome beat, audio engine); frames come from WMLive and only while something moves.
// Registered in NewWidgets5.swift.

enum NW5Sound {
    /// Plays a system sound on a copy, so quick repeats (a metronome) overlap instead of being dropped.
    static func play(_ name: String, volume: Float = 1) {
        guard let s = (NSSound(named: name)?.copy() as? NSSound) else { return }
        s.volume = volume
        s.play()
    }
}

// MARK: - Posture

/// Sit up every `interval` seconds. While running the figure slowly slouches; when the time is up it chimes and waits
/// for a tap, which straightens it and starts the next round.
struct NW5Posture: Equatable {
    enum Phase: Equatable { case stopped, running, due }
    var phase = Phase.stopped
    var start = Date.distantPast
    var interval: TimeInterval = 30 * 60

    mutating func begin(now: Date) { phase = .running; start = now }
    mutating func stop() { phase = .stopped }
    mutating func markDue() { if phase == .running { phase = .due } }
    /// The tap: straighten up and start the next round.
    mutating func acknowledge(now: Date) { if phase != .stopped { begin(now: now) } }

    var end: Date { start.addingTimeInterval(interval) }

    /// 0 upright … 1 slouched. A running round slouches to 0.85; a due one is fully slouched.
    func slouch(now: Date) -> Double {
        switch phase {
        case .stopped: return 0
        case .due: return 1
        case .running: return min(0.85, max(0, now.timeIntervalSince(start) / interval) * 0.85)
        }
    }

    func caption(now: Date) -> String {
        switch phase {
        case .stopped: return "Posture"
        case .due: return "Sit up!"
        case .running:
            let mins = Int((end.timeIntervalSince(now) / 60).rounded(.up))
            return mins <= 1 ? "in 1 min" : "in \(mins) min"
        }
    }
}

final class NW5PostureModel: ObservableObject {
    static let shared = NW5PostureModel()
    @Published private(set) var states: [UUID: NW5Posture] = [:]
    private var timers: [UUID: Timer] = [:]
    private init() {}

    func state(_ ctx: WidgetContext) -> NW5Posture {
        var s = states[ctx.item.id] ?? NW5Posture()
        s.interval = Self.minutes(ctx) * 60
        return s
    }

    static func minutes(_ ctx: WidgetContext) -> TimeInterval { TimeInterval(Int(ctx.config["minutes"] ?? "") ?? 30) }

    func toggle(_ ctx: WidgetContext) {
        var s = state(ctx)
        switch s.phase {
        case .stopped: s.begin(now: Date())
        case .running: s.stop()
        case .due: s.acknowledge(now: Date())
        }
        states[ctx.item.id] = s
        schedule(ctx.item.id, s)
    }

    func setMinutes(_ ctx: WidgetContext, _ m: Int) {
        ctx.setConfig("minutes", String(m))
        var s = state(ctx)
        s.interval = TimeInterval(m * 60)
        if s.phase == .running { s.begin(now: Date()) }
        states[ctx.item.id] = s
        schedule(ctx.item.id, s)
    }

    /// One timer for the end of the round, not a ticking one.
    private func schedule(_ id: UUID, _ s: NW5Posture) {
        timers[id]?.invalidate()
        timers[id] = nil
        guard s.phase == .running else { return }
        let t = Timer(fire: s.end, interval: 0, repeats: false) { [weak self] _ in
            guard let self, var cur = self.states[id] else { return }
            cur.markDue()
            self.states[id] = cur
            NW5Sound.play("Glass")
        }
        RunLoop.main.add(t, forMode: .common)
        timers[id] = t
    }

    func forget(_ id: UUID) {
        timers[id]?.invalidate()
        timers[id] = nil
        states[id] = nil
    }
}

/// A person in profile: the back curves and the head leans forward as `slouch` grows. Body is a stroke, head a disc.
struct PostureFigure: Shape {
    var slouch: Double
    var animatableData: Double {
        get { slouch }
        set { slouch = newValue }
    }

    static func shoulder(_ k: Double) -> (x: Double, y: Double) { (0.42 + 0.3 * k, 0.3 + 0.07 * k) }
    static func head(_ k: Double) -> (x: Double, y: Double) { (shoulder(k).x + 0.03 + 0.12 * k, shoulder(k).y - 0.15 + 0.03 * k) }

    func path(in r: CGRect) -> Path {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        let k = slouch
        let sh = Self.shoulder(k)
        var path = Path()
        path.move(to: p(0.34, 1.0))                 // foot
        path.addLine(to: p(0.42, 0.7))              // up the leg to the hip
        path.addQuadCurve(to: p(sh.x, sh.y), control: p(0.42 - 0.2 * k, 0.5))   // the back
        return path
    }
}

struct PostureHead: Shape {
    var slouch: Double
    var animatableData: Double {
        get { slouch }
        set { slouch = newValue }
    }

    func path(in r: CGRect) -> Path {
        let h = PostureFigure.head(slouch)
        let rad = r.width * 0.11
        return Path(ellipseIn: CGRect(x: r.minX + r.width * h.x - rad, y: r.minY + r.height * h.y - rad, width: rad * 2, height: rad * 2))
    }
}

/// Figure and head together, for the tile and the popover.
struct PostureFigureView: View {
    var slouch: Double
    var color: Color
    var line: CGFloat

    var body: some View {
        ZStack {
            PostureFigure(slouch: slouch).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            PostureHead(slouch: slouch).fill(color)
        }
    }
}

struct PostureWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5PostureModel.shared

    var body: some View {
        let st = ctx.interactive ? m.state(ctx) : NW5Posture(phase: .running, start: Date().addingTimeInterval(-18 * 60), interval: 30 * 60)
        Group {
            if ctx.interactive && st.phase == .running {
                VisibleTimeline(.periodic(from: .now, by: 20)) { tl in content(st, now: tl.date) }
            } else if st.phase == .due {
                WMLive(interactive: ctx.interactive, fps: 12) { f in content(st, now: f.date, pulse: 0.5 + 0.5 * sin(f.t * 4)) }
            } else {
                content(st, now: Date())
            }
        }
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { m.toggle(ctx) } }
        .help("Posture: a reminder every \(Int(NW5PostureModel.minutes(ctx))) minutes to sit up straight. Click to start or stop; click when it says Sit up.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posture reminder, \(st.phase == .stopped ? "off" : st.caption(now: Date()))")
        .accessibilityAddTraits(.isButton)
    }

    private func content(_ st: NW5Posture, now: Date, pulse: Double = 0) -> some View {
        let s = ctx.size
        let due = st.phase == .due
        let tint: Color = due ? .orange : ctx.accent
        return VStack(spacing: s * 0.02) {
            PostureFigureView(slouch: st.slouch(now: now), color: tint.opacity(st.phase == .stopped ? 0.5 : 1), line: max(1.5, s * 0.055))
                .frame(width: s * 0.5, height: s * 0.5)
                .animation(WMMotion.reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.3), value: st.slouch(now: now))
                .scaleEffect(1 + 0.08 * pulse)
            Text(st.caption(now: now))
                .font(.system(size: s * 0.14, weight: .semibold, design: .rounded))
                .foregroundStyle(due ? Color.orange : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

struct PostureWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5PostureModel.shared
    var body: some View {
        let st = m.state(ctx)
        Button(st.phase == .stopped ? "Start" : (st.phase == .due ? "I Sat Up" : "Stop")) { m.toggle(ctx) }
        Menu("Remind Every") {
            ForEach([15, 20, 30, 45, 60], id: \.self) { mins in Button("\(mins) minutes") { m.setMinutes(ctx, mins) } }
        }
    }
}

struct PostureWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5PostureModel.shared
    var body: some View {
        let st = ctx.interactive ? m.state(ctx) : NW5Posture(phase: .running, start: Date().addingTimeInterval(-10 * 60), interval: 30 * 60)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Posture", symbol: "figure.stand")
            HStack { Spacer(); PostureFigureView(slouch: st.slouch(now: Date()), color: ctx.accent, line: 4).frame(width: 90, height: 90); Spacer() }
            Text("Every \(Int(st.interval / 60)) minutes the figure asks you to sit up straight. It slouches as the time runs out; click the tile when you have sat up.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach([15, 30, 45, 60], id: \.self) { mins in
                    Button("\(mins)") { m.setMinutes(ctx, mins) }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(Capsule().fill(Int(st.interval / 60) == mins ? ctx.accent.opacity(0.3) : Color.primary.opacity(0.08)))
                }
            }
            nwAction(st.phase == .stopped ? "Start" : "Stop", symbol: st.phase == .stopped ? "play.fill" : "stop.fill") { if ctx.interactive { m.toggle(ctx) } }
        }
        .nwPopover(width: 260)
    }
}

// MARK: - Breathe

struct NW5BreathPattern: Equatable {
    struct Step: Equatable {
        let label: String
        let seconds: Double
        /// Circle size (0…1) at the start and the end of the step.
        let from: Double, to: Double
    }
    let id: String
    let name: String
    let steps: [Step]

    static let lo = 0.42, hi = 1.0
    static let box = NW5BreathPattern(id: "box", name: "Box 4-4-4-4", steps: [
        Step(label: "Breathe in", seconds: 4, from: lo, to: hi), Step(label: "Hold", seconds: 4, from: hi, to: hi),
        Step(label: "Breathe out", seconds: 4, from: hi, to: lo), Step(label: "Hold", seconds: 4, from: lo, to: lo)])
    static let relax = NW5BreathPattern(id: "relax", name: "Relax 4-7-8", steps: [
        Step(label: "Breathe in", seconds: 4, from: lo, to: hi), Step(label: "Hold", seconds: 7, from: hi, to: hi),
        Step(label: "Breathe out", seconds: 8, from: hi, to: lo)])
    static let calm = NW5BreathPattern(id: "calm", name: "Calm 5-5", steps: [
        Step(label: "Breathe in", seconds: 5, from: lo, to: hi), Step(label: "Breathe out", seconds: 5, from: hi, to: lo)])
    static let all = [box, relax, calm]
    static func named(_ id: String?) -> NW5BreathPattern { all.first { $0.id == id } ?? box }

    var cycle: Double { steps.reduce(0) { $0 + $1.seconds } }

    /// Where the circle is `elapsed` seconds into the exercise: the words, whole seconds left in the step, size 0…1.
    func state(at elapsed: Double) -> (label: String, left: Int, size: Double) {
        let t = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        var acc = 0.0
        for s in steps {
            if t < acc + s.seconds {
                let f = (t - acc) / s.seconds
                let eased = 0.5 - 0.5 * cos(f * .pi)   // slow at both ends, like a breath
                return (s.label, Int((s.seconds - (t - acc)).rounded(.up)), s.from + (s.to - s.from) * eased)
            }
            acc += s.seconds
        }
        return (steps[0].label, Int(steps[0].seconds), steps[0].from)
    }
}

final class NW5BreatheModel: ObservableObject {
    static let shared = NW5BreatheModel()
    @Published private(set) var started: [UUID: Date] = [:]
    private var timers: [UUID: Timer] = [:]
    private init() {}

    static func pattern(_ ctx: WidgetContext) -> NW5BreathPattern { .named(ctx.config["pattern"]) }
    static func minutes(_ ctx: WidgetContext) -> Int { Int(ctx.config["minutes"] ?? "") ?? 2 }

    func toggle(_ ctx: WidgetContext) {
        let id = ctx.item.id
        if started[id] != nil { stop(id); return }
        started[id] = Date()
        let t = Timer(timeInterval: TimeInterval(Self.minutes(ctx) * 60), repeats: false) { [weak self] _ in
            self?.stop(id)
            NW5Sound.play("Glass", volume: 0.6)
        }
        RunLoop.main.add(t, forMode: .common)
        timers[id] = t
    }

    func stop(_ id: UUID) {
        timers[id]?.invalidate()
        timers[id] = nil
        started[id] = nil
    }

    func forget(_ id: UUID) { stop(id) }
}

struct BreatheWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5BreatheModel.shared

    var body: some View {
        let start = ctx.interactive ? m.started[ctx.item.id] : nil
        WMLive(interactive: ctx.interactive, fps: 24, active: start != nil || !ctx.interactive) { f in
            let pattern = NW5BreatheModel.pattern(ctx)
            // Previews show a mid-breath still; hovering one plays the exercise.
            let elapsed = start.map { f.date.timeIntervalSince($0) } ?? (ctx.interactive ? nil : (f.animating ? f.t : 2.0))
            face(pattern: pattern, elapsed: elapsed)
        }
        .nwTileSquare(ctx)
        .onTapGesture { if ctx.interactive { m.toggle(ctx) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(start == nil ? "Breathe, click to start a \(NW5BreatheModel.minutes(ctx)) minute exercise" : "Breathing exercise running, click to stop")
        .accessibilityAddTraits(.isButton)
    }

    private func face(pattern: NW5BreathPattern, elapsed: Double?) -> some View {
        let s = ctx.size
        let st = elapsed.map { pattern.state(at: $0) }
        let size = st?.size ?? 0.62
        return ZStack {
            Circle().stroke(ctx.accent.opacity(0.22), lineWidth: 1).frame(width: s * 0.74, height: s * 0.74)
            Circle()
                .fill(RadialGradient(colors: [ctx.accent.opacity(0.95), ctx.accent.opacity(0.45)], center: .center, startRadius: 0, endRadius: s * 0.4))
                .frame(width: s * 0.74 * size, height: s * 0.74 * size)
                .shadow(color: ctx.accent.opacity(0.5 * size), radius: s * 0.1 * size)
            Text(st.map { "\($0.left)" } ?? "Breathe")
                .font(.system(size: st == nil ? s * 0.14 : s * 0.24, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.25), radius: 1)
        }
        .overlay(alignment: .bottom) {
            if let st { Text(st.label).font(.system(size: s * 0.12, weight: .medium)).foregroundStyle(.secondary).offset(y: -s * 0.01) }
        }
    }
}

struct BreatheWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5BreatheModel.shared
    var body: some View {
        Button(m.started[ctx.item.id] == nil ? "Start" : "Stop") { m.toggle(ctx) }
        Menu("Pattern") {
            ForEach(NW5BreathPattern.all, id: \.id) { p in Button(p.name) { ctx.setConfig("pattern", p.id) } }
        }
        Menu("Length") {
            ForEach([1, 2, 5, 10], id: \.self) { mins in Button("\(mins) min") { ctx.setConfig("minutes", String(mins)) } }
        }
    }
}

struct BreatheWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5BreatheModel.shared
    var body: some View {
        let cur = NW5BreatheModel.pattern(ctx)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Breathe", symbol: "wind")
            Text("Follow the circle: it grows as you breathe in and shrinks as you breathe out.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(NW5BreathPattern.all, id: \.id) { p in
                Button { ctx.setConfig("pattern", p.id) } label: {
                    HStack {
                        Image(systemName: p.id == cur.id ? "largecircle.fill.circle" : "circle")
                        Text(p.name)
                        Spacer()
                    }
                    .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 5).mwRow(highlight: p.id == cur.id)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 6) {
                ForEach([1, 2, 5, 10], id: \.self) { mins in
                    Button("\(mins) min") { ctx.setConfig("minutes", String(mins)) }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(Capsule().fill(NW5BreatheModel.minutes(ctx) == mins ? ctx.accent.opacity(0.3) : Color.primary.opacity(0.08)))
                }
            }
            nwAction(m.started[ctx.item.id] == nil ? "Start" : "Stop", symbol: m.started[ctx.item.id] == nil ? "play.fill" : "stop.fill") {
                if ctx.interactive { m.toggle(ctx) }
            }
        }
        .nwPopover(width: 260)
    }
}

// MARK: - Habit Tracker

enum NW5Habits {
    static func key(_ d: Date, calendar: Calendar = appCalendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func days(_ config: [String: String]) -> Set<String> {
        Set((config["days"] ?? "").split(separator: ",").map(String.init))
    }

    /// Done days, newest 120 kept, as the comma list the config stores.
    static func encode(_ days: Set<String>) -> String { days.sorted().suffix(120).joined(separator: ",") }

    /// Consecutive done days up to today; a day that isn't done yet doesn't break yesterday's streak.
    static func streak(_ days: Set<String>, today: Date, calendar: Calendar = appCalendar) -> Int {
        var d = today
        if !days.contains(key(d, calendar: calendar)) { d = calendar.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while days.contains(key(d, calendar: calendar)) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: d) else { break }
            d = prev
        }
        return n
    }

    static func best(_ days: Set<String>, calendar: Calendar = appCalendar) -> Int {
        let dates = days.compactMap { k -> Date? in
            let p = k.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
        }.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in dates {
            if let p = prev, calendar.date(byAdding: .day, value: 1, to: p).map({ calendar.isDate($0, inSameDayAs: d) }) == true { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    static func toggled(_ days: Set<String>, day: String) -> Set<String> {
        var out = days
        if out.contains(day) { out.remove(day) } else { out.insert(day) }
        return out
    }

    /// The last `count` days ending today, oldest first, with whether each is done.
    static func recent(_ days: Set<String>, today: Date, count: Int, calendar: Calendar = appCalendar) -> [(date: Date, done: Bool)] {
        (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { ($0, days.contains(key($0, calendar: calendar))) }
        }
    }

    static let sampleDays: (Date) -> Set<String> = { today in
        Set([0, 1, 2, 3, 5, 6, 8, 9, 10].compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }.map { key($0) })
    }
}

struct HabitsWidget: View {
    let ctx: WidgetContext

    var body: some View {
        let now = Date()
        let days = ctx.interactive ? NW5Habits.days(ctx.config) : NW5Habits.sampleDays(now)
        let done = days.contains(NW5Habits.key(now))
        let streak = NW5Habits.streak(days, today: now)
        let s = ctx.size
        let name = ctx.interactive ? (ctx.config["name"] ?? "Habit") : "Read"
        HStack(spacing: s * 0.1) {
            ZStack {
                WMRing(fraction: done ? 1 : 0, color: .green, lineWidth: s * 0.07)
                Image(systemName: done ? "checkmark" : "circle.dashed")
                    .font(.system(size: s * 0.22, weight: .bold))
                    .foregroundStyle(done ? Color.green : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .wmPop(done)
            .frame(width: s * 0.5, height: s * 0.5)
            VStack(alignment: .leading, spacing: s * 0.02) {
                Text(name).font(.system(size: s * 0.17, weight: .semibold)).lineLimit(1)
                HStack(spacing: s * 0.04) {
                    Image(systemName: "flame.fill").foregroundStyle(streak > 0 ? Color.orange : Color.secondary)
                    Text("\(streak)").monospacedDigit().wmRoll("\(streak)")
                }
                .font(.system(size: s * 0.2, weight: .semibold, design: .rounded))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s * 0.12)
        .tile(width: s * 1.5, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { HabitsWidget.toggleToday(ctx) } }
        .help("\(name): click to mark today as done")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(done ? "done today" : "not done today"), streak \(streak) \(streak == 1 ? "day" : "days")")
        .accessibilityAddTraits(.isButton)
    }

    static func toggleToday(_ ctx: WidgetContext) {
        let days = NW5Habits.toggled(NW5Habits.days(ctx.config), day: NW5Habits.key(Date()))
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { ctx.setConfig("days", NW5Habits.encode(days)) }
    }
}

struct HabitsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let done = NW5Habits.days(ctx.config).contains(NW5Habits.key(Date()))
        Button(done ? "Mark Today as Not Done" : "Mark Today as Done") { HabitsWidget.toggleToday(ctx) }
        Button("Rename…") {
            if let n = promptText("Name this habit", message: "What do you want to do every day?", value: ctx.config["name"] ?? "Habit") { ctx.setConfig("name", n) }
        }
        Button("Clear History") { ctx.setConfig("days", nil) }
    }
}

struct HabitsWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        let now = Date()
        let days = ctx.interactive ? NW5Habits.days(ctx.config) : NW5Habits.sampleDays(now)
        let recent = NW5Habits.recent(days, today: now, count: 28)
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader(ctx.interactive ? (ctx.config["name"] ?? "Habit") : "Read", symbol: "flame")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 5), count: 7), spacing: 5) {
                ForEach(Array(recent.enumerated()), id: \.offset) { _, d in
                    Text(String(appCalendar.component(.day, from: d.date)))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(d.done ? Color.green.opacity(0.85) : Color.primary.opacity(0.07)))
                        .foregroundStyle(d.done ? Color.white : Color.secondary)
                }
            }
            nwRow("Current streak", "\(NW5Habits.streak(days, today: now)) days")
            nwRow("Best streak", "\(NW5Habits.best(days)) days")
            nwRow("Done in the last 28 days", "\(recent.filter(\.done).count)")
            nwAction(days.contains(NW5Habits.key(now)) ? "Mark Today as Not Done" : "Mark Today as Done", symbol: "checkmark.circle") {
                if ctx.interactive { HabitsWidget.toggleToday(ctx) }
            }
        }
        .nwPopover(width: 260)
    }
}

// MARK: - Metronome

enum NW5Metronome {
    static let range = 30...240

    static func clamp(_ bpm: Int) -> Int { min(range.upperBound, max(range.lowerBound, bpm)) }
    static func interval(_ bpm: Int) -> TimeInterval { 60 / Double(clamp(bpm)) }

    static func tempoName(_ bpm: Int) -> String {
        switch bpm {
        case ..<60: return "Largo"
        case 60..<76: return "Adagio"
        case 76..<108: return "Andante"
        case 108..<120: return "Moderato"
        case 120..<156: return "Allegro"
        case 156..<176: return "Vivace"
        default: return "Presto"
        }
    }

    /// Tempo from the times of the last taps: the mean gap of up to the last five, ignoring a pause longer than 2.5 s.
    static func bpm(fromTaps taps: [Date]) -> Int? {
        var recent: [Date] = []
        for t in taps {
            if let last = recent.last, t.timeIntervalSince(last) > 2.5 { recent = [] }
            recent.append(t)
        }
        recent = Array(recent.suffix(6))
        guard recent.count >= 2, let first = recent.first, let last = recent.last else { return nil }
        let gap = last.timeIntervalSince(first) / Double(recent.count - 1)
        return gap > 0 ? clamp(Int((60 / gap).rounded())) : nil
    }
}

final class NW5MetronomeModel: ObservableObject {
    static let shared = NW5MetronomeModel()
    /// Beat counter of each running metronome (0 = not running); the tile swings on every change.
    @Published private(set) var beat: [UUID: Int] = [:]
    private var timers: [UUID: Timer] = [:]
    private var taps: [UUID: [Date]] = [:]
    private init() {}

    static func bpm(_ ctx: WidgetContext) -> Int { NW5Metronome.clamp(Int(ctx.config["bpm"] ?? "") ?? 100) }
    static func beats(_ ctx: WidgetContext) -> Int { min(9, max(1, Int(ctx.config["beats"] ?? "") ?? 4)) }
    func running(_ id: UUID) -> Bool { (beat[id] ?? 0) > 0 }

    func toggle(_ ctx: WidgetContext) { running(ctx.item.id) ? stop(ctx.item.id) : start(ctx) }

    func start(_ ctx: WidgetContext) {
        let id = ctx.item.id
        stop(id)
        let interval = NW5Metronome.interval(Self.bpm(ctx)), beats = Self.beats(ctx)
        tick(id, beats: beats)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick(id, beats: beats) }
        t.tolerance = 0.002
        RunLoop.main.add(t, forMode: .common)
        timers[id] = t
    }

    private func tick(_ id: UUID, beats: Int) {
        let n = (beat[id] ?? 0) + 1
        beat[id] = n
        NW5Sound.play((n - 1) % beats == 0 ? "Pop" : "Tink", volume: 0.8)
    }

    func stop(_ id: UUID) {
        timers[id]?.invalidate()
        timers[id] = nil
        if beat[id] != nil { beat[id] = nil }
    }

    func setBPM(_ ctx: WidgetContext, _ bpm: Int) {
        ctx.setConfig("bpm", String(NW5Metronome.clamp(bpm)))
        if running(ctx.item.id) { start(ctx) }
    }

    func setBeats(_ ctx: WidgetContext, _ n: Int) {
        ctx.setConfig("beats", String(n))
        if running(ctx.item.id) { start(ctx) }
    }

    func tap(_ ctx: WidgetContext) {
        var t = taps[ctx.item.id] ?? []
        t.append(Date())
        taps[ctx.item.id] = Array(t.suffix(8))
        if let b = NW5Metronome.bpm(fromTaps: taps[ctx.item.id] ?? []) { setBPM(ctx, b) }
    }

    func forget(_ id: UUID) { stop(id); taps[id] = nil }
}

struct MetronomeWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5MetronomeModel.shared

    var body: some View {
        let id = ctx.item.id
        let n = ctx.interactive ? (m.beat[id] ?? 0) : 1
        let bpm = NW5MetronomeModel.bpm(ctx)
        let s = ctx.size
        let swing: Double = n == 0 ? 0 : (n % 2 == 1 ? -26 : 26)
        VStack(spacing: s * 0.02) {
            ZStack(alignment: .bottom) {
                Path { p in
                    p.move(to: CGPoint(x: s * 0.12, y: s * 0.5)); p.addLine(to: CGPoint(x: s * 0.38, y: s * 0.5))
                    p.addLine(to: CGPoint(x: s * 0.31, y: 0)); p.addLine(to: CGPoint(x: s * 0.19, y: 0)); p.closeSubpath()
                }
                .stroke(Color.primary.opacity(0.5), style: StrokeStyle(lineWidth: max(1, s * 0.03), lineJoin: .round))
                .frame(width: s * 0.5, height: s * 0.5)
                Capsule().fill(ctx.accent).frame(width: max(1.5, s * 0.035), height: s * 0.42)
                    .overlay(alignment: .top) { Circle().fill(ctx.accent).frame(width: s * 0.1, height: s * 0.1).offset(y: s * 0.07) }
                    .rotationEffect(.degrees(swing), anchor: .bottom)
                    .animation(WMMotion.reduceMotion ? nil : .easeInOut(duration: NW5Metronome.interval(bpm)), value: n)
                    .padding(.bottom, s * 0.02)
            }
            .frame(width: s * 0.5, height: s * 0.5)
            Text("\(bpm)").font(.system(size: s * 0.16, weight: .semibold, design: .rounded)).monospacedDigit().wmRoll("\(bpm)")
        }
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { m.toggle(ctx) } }
        .help("Metronome, \(bpm) BPM: click to start or stop")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Metronome, \(bpm) beats per minute, \(n > 0 ? "running" : "stopped")")
        .accessibilityAddTraits(.isButton)
    }
}

struct MetronomeWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5MetronomeModel.shared
    var body: some View {
        Button(m.running(ctx.item.id) ? "Stop" : "Start") { m.toggle(ctx) }
        Menu("Tempo") {
            ForEach([60, 80, 100, 120, 140, 160], id: \.self) { b in Button("\(b) BPM") { m.setBPM(ctx, b) } }
        }
        Menu("Beats per Bar") {
            ForEach(2...7, id: \.self) { n in Button("\(n)") { m.setBeats(ctx, n) } }
        }
    }
}

struct MetronomeWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5MetronomeModel.shared
    var body: some View {
        let bpm = NW5MetronomeModel.bpm(ctx)
        let running = m.running(ctx.item.id)
        VStack(spacing: 10) {
            nwPopoverHeader("Metronome", symbol: "metronome")
            Text("\(bpm)").font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().wmRoll("\(bpm)")
            Text(NW5Metronome.tempoName(bpm)).font(.system(size: 12)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                stepButton("minus", -5); stepButton("minus.circle", -1)
                Slider(value: Binding(get: { Double(bpm) }, set: { if ctx.interactive { m.setBPM(ctx, Int($0.rounded())) } }),
                       in: Double(NW5Metronome.range.lowerBound)...Double(NW5Metronome.range.upperBound))
                stepButton("plus.circle", 1); stepButton("plus", 5)
            }
            HStack {
                Text("Beats per bar").foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(get: { NW5MetronomeModel.beats(ctx) }, set: { if ctx.interactive { m.setBeats(ctx, $0) } })) {
                    ForEach(2...7, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden().frame(width: 60)
            }
            .font(.system(size: 12))
            HStack(spacing: 8) {
                nwAction("Tap Tempo", symbol: "hand.tap") { if ctx.interactive { m.tap(ctx) } }
                nwAction(running ? "Stop" : "Start", symbol: running ? "stop.fill" : "play.fill") { if ctx.interactive { m.toggle(ctx) } }
            }
        }
        .nwPopover(width: 300)
    }

    private func stepButton(_ symbol: String, _ delta: Int) -> some View {
        Button { if ctx.interactive { m.setBPM(ctx, NW5MetronomeModel.bpm(ctx) + delta) } } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Soundscape

enum NW5SoundKind: String, CaseIterable, Identifiable {
    case rain, ocean, white, pink, brown
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rain: return "Rain"
        case .ocean: return "Ocean"
        case .white: return "White noise"
        case .pink: return "Pink noise"
        case .brown: return "Brown noise"
        }
    }
    var symbol: String {
        switch self {
        case .rain: return "cloud.rain"
        case .ocean: return "water.waves"
        case .white: return "waveform"
        case .pink: return "waveform.path"
        case .brown: return "waveform.path.ecg"
        }
    }
}

/// Noise made one sample at a time, no files. A small xorshift generator (fast, and the same every run for tests).
/// Runs on the audio thread: no allocation, no locks. Output stays within -1…1.
final class NW5NoiseGen {
    var kind: NW5SoundKind = .rain
    private var seed: UInt32 = 2_463_534_242
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var brown: Float = 0
    private var lp: Float = 0
    private var dropLeft = 0, dropTotal = 1
    private var dropPhase: Float = 0, dropStep: Float = 0
    private var wavePhase: Double = 0
    let sampleRate: Double

    init(sampleRate: Double = 44_100) { self.sampleRate = sampleRate }

    @inline(__always) private func white() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) / Float(Int32.max)
    }

    @inline(__always) private func pink() -> Float {
        let w = white()
        b0 = 0.99886 * b0 + w * 0.0555179; b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520; b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522; b5 = -0.7616 * b5 - w * 0.0168980
        let out = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11
        b6 = w * 0.115926
        return out
    }

    @inline(__always) private func brownNoise() -> Float {
        brown = (brown + 0.02 * white()) / 1.02
        return brown * 3.5
    }

    func next() -> Float {
        let v: Float
        switch kind {
        case .white: v = white() * 0.5
        case .pink: v = pink() * 0.9
        case .brown: v = brownNoise() * 0.9
        case .ocean:
            wavePhase += 1 / (sampleRate * 9)
            if wavePhase > 1 { wavePhase -= 1 }
            let swell = Float(0.5 + 0.5 * sin(wavePhase * 2 * .pi - 1.2))
            v = (brownNoise() * 0.8 + pink() * 0.25) * (0.25 + 0.75 * swell * swell)
        case .rain:
            let w = white()
            lp += 0.15 * (w - lp)
            var out = (w - lp) * 0.3 + pink() * 0.25     // hiss, a little body
            if dropLeft <= 0, white() > 0.99985 {
                dropTotal = 500 + Int((white() + 1) * 300); dropLeft = dropTotal
                dropPhase = 0; dropStep = Float((1_800 + Double(white() + 1) * 1_400) / sampleRate * 2 * .pi)
            }
            if dropLeft > 0 {
                let env = Float(dropLeft) / Float(dropTotal)
                out += sin(dropPhase) * env * env * 0.3
                dropPhase += dropStep
                dropLeft -= 1
            }
            v = out
        }
        return max(-1, min(1, v))
    }
}

final class NW5SoundscapeModel: ObservableObject {
    static let shared = NW5SoundscapeModel()
    /// The widget that is playing (one at a time) and when its sleep timer ends.
    @Published private(set) var playing: UUID?
    @Published private(set) var sleepEnd: Date?
    private var engine: AVAudioEngine?
    private let gen = NW5NoiseGen()
    private var sleepTimer: Timer?
    private var fade: Timer?
    private init() {}

    static func kind(_ ctx: WidgetContext) -> NW5SoundKind { NW5SoundKind(rawValue: ctx.config["sound"] ?? "") ?? .rain }
    static func volume(_ ctx: WidgetContext) -> Double { min(1, max(0, Double(ctx.config["volume"] ?? "") ?? 0.5)) }

    func toggle(_ ctx: WidgetContext) { playing == ctx.item.id ? stop() : start(ctx) }

    func start(_ ctx: WidgetContext) {
        stop(immediately: true)
        gen.kind = Self.kind(ctx)
        let e = AVAudioEngine()
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) else { return }
        let g = gen
        let node = AVAudioSourceNode(format: fmt) { _, _, frames, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            for f in 0..<Int(frames) {
                let v = g.next()
                for b in list { b.mData?.assumingMemoryBound(to: Float.self)[f] = v }
            }
            return noErr
        }
        e.attach(node)
        e.connect(node, to: e.mainMixerNode, format: fmt)
        e.mainMixerNode.outputVolume = 0
        do { try e.start() } catch { return }
        engine = e
        playing = ctx.item.id
        ramp(to: Float(Self.volume(ctx)))
    }

    func stop(immediately: Bool = false) {
        sleepTimer?.invalidate(); sleepTimer = nil; sleepEnd = nil
        guard let e = engine else { playing = nil; return }
        engine = nil
        playing = nil
        fade?.invalidate()
        if immediately { e.stop(); return }
        var v = e.mainMixerNode.outputVolume
        let step = max(0.01, v / 12)
        fade = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] t in
            v -= step
            e.mainMixerNode.outputVolume = max(0, v)
            if v <= 0 { t.invalidate(); e.stop(); self?.fade = nil }
        }
    }

    func setKind(_ ctx: WidgetContext, _ k: NW5SoundKind) {
        ctx.setConfig("sound", k.rawValue)
        if playing == ctx.item.id { gen.kind = k }
    }

    func setVolume(_ ctx: WidgetContext, _ v: Double) {
        ctx.setConfig("volume", String(format: "%.2f", v))
        if playing == ctx.item.id { engine?.mainMixerNode.outputVolume = Float(v) }
    }

    /// Stops the sound after `minutes` (nil: no timer). One-shot timer.
    func setSleep(_ minutes: Int?) {
        sleepTimer?.invalidate(); sleepTimer = nil; sleepEnd = nil
        guard let minutes, playing != nil else { return }
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        sleepEnd = end
        let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.stop() }
        RunLoop.main.add(t, forMode: .common)
        sleepTimer = t
    }

    private func ramp(to target: Float) {
        guard let e = engine else { return }
        fade?.invalidate()
        var v: Float = 0
        fade = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] t in
            v += max(0.01, target / 12)
            e.mainMixerNode.outputVolume = min(target, v)
            if v >= target { t.invalidate(); self?.fade = nil }
        }
    }

    func forget(_ id: UUID) { if playing == id { stop(immediately: true) } }
}

struct SoundscapeWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5SoundscapeModel.shared

    var body: some View {
        let on = ctx.interactive ? m.playing == ctx.item.id : true
        let kind = NW5SoundscapeModel.kind(ctx)
        let s = ctx.size
        HStack(spacing: s * 0.1) {
            WMLive(interactive: ctx.interactive, fps: 15, active: on) { f in
                WMEqualizer(playing: on, t: f.t, color: ctx.accent, bars: 5)
            }
            .frame(width: s * 0.36, height: s * 0.4)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: s * 0.17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(on ? "Playing" : "Paused").font(.system(size: s * 0.14)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s * 0.12)
        .tile(width: s * 1.4, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { m.toggle(ctx) } }
        .onLongPressGesture(minimumDuration: 0.4) { if ctx.interactive { ctx.openPopover() } }
        .help("\(kind.title): click to play or pause, hold for more sounds")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Soundscape, \(kind.title), \(on ? "playing" : "paused")")
        .accessibilityAddTraits(.isButton)
    }
}

struct SoundscapeWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5SoundscapeModel.shared
    var body: some View {
        Button(m.playing == ctx.item.id ? "Pause" : "Play") { m.toggle(ctx) }
        Menu("Sound") { ForEach(NW5SoundKind.allCases) { k in Button(k.title) { m.setKind(ctx, k) } } }
        Menu("Sleep Timer") {
            Button("Off") { m.setSleep(nil) }
            ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) minutes") { m.setSleep(mins) } }
        }
        Button("Choose Sound…") { ctx.openPopover() }
    }
}

struct SoundscapeWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5SoundscapeModel.shared

    var body: some View {
        let cur = NW5SoundscapeModel.kind(ctx)
        let on = m.playing == ctx.item.id
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Soundscape", symbol: "waveform")
            Text("Sound made on your Mac while it plays. Nothing is downloaded.").font(.system(size: 12)).foregroundStyle(.secondary)
            ForEach(NW5SoundKind.allCases) { k in
                Button { if ctx.interactive { m.setKind(ctx, k) } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: k.symbol).frame(width: 20)
                        Text(k.title)
                        Spacer()
                        if k == cur { Image(systemName: "checkmark").foregroundStyle(ctx.accent) }
                    }
                    .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 5).mwRow(highlight: k == cur)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                Slider(value: Binding(get: { NW5SoundscapeModel.volume(ctx) }, set: { if ctx.interactive { m.setVolume(ctx, $0) } }), in: 0...1)
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack {
                Text("Sleep timer").foregroundStyle(.secondary)
                Spacer()
                Menu(m.sleepEnd == nil ? "Off" : "On") {
                    Button("Off") { m.setSleep(nil) }
                    ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) minutes") { m.setSleep(mins) } }
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            .font(.system(size: 12))
            nwAction(on ? "Pause" : "Play", symbol: on ? "pause.fill" : "play.fill") { if ctx.interactive { m.toggle(ctx) } }
        }
        .nwPopover(width: 280)
    }
}

// MARK: - Quick Search

struct NW5SearchHit: Identifiable, Equatable {
    let path: String
    let isApp: Bool
    let modified: Date?
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }
}

enum NW5Search {
    /// Apps first, then names that start with the query, then shorter names, then the most recently changed.
    static func rank(_ hits: [NW5SearchHit], query: String) -> [NW5SearchHit] {
        let q = query.lowercased()
        func score(_ h: NW5SearchHit) -> Int { (h.isApp ? 0 : 4) + (h.name.lowercased().hasPrefix(q) ? 0 : 2) }
        return hits.sorted {
            let a = score($0), b = score($1)
            if a != b { return a < b }
            if $0.name.count != $1.name.count { return $0.name.count < $1.name.count }
            return ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast)
        }
    }

    /// Skips hidden files and the inside of app bundles and library folders (apps are listed, their guts aren't).
    static func isNoise(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        if parts.contains(where: { $0.hasPrefix(".") }) { return true }
        if let i = parts.firstIndex(where: { $0.hasSuffix(".app") }), i < parts.count - 1 { return true }
        if path.contains("/Library/") && !path.hasPrefix("/System/Applications") { return true }
        return false
    }

    static func abbreviate(_ path: String) -> String {
        let dir = (path as NSString).deletingLastPathComponent
        return (dir as NSString).abbreviatingWithTildeInPath
    }

    static let sample: [NW5SearchHit] = [
        NW5SearchHit(path: "/Applications/Photos.app", isApp: true, modified: nil),
        NW5SearchHit(path: "/Users/you/Pictures/Photo Booth Library", isApp: false, modified: nil),
        NW5SearchHit(path: "/Users/you/Documents/Photo notes.txt", isApp: false, modified: nil),
    ]
}

/// One Spotlight query at a time, started 0.25 s after the last keystroke, over the home folder and the app folders.
final class NW5SearchModel: ObservableObject {
    static let shared = NW5SearchModel()
    @Published var text: [UUID: String] = [:]
    @Published private(set) var hits: [UUID: [NW5SearchHit]] = [:]
    @Published private(set) var searching = false
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?
    private var work: DispatchWorkItem?
    private var activeID: UUID?
    private init() {}

    func setText(_ id: UUID, _ t: String) {
        text[id] = t
        work?.cancel()
        let q = t.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { stopQuery(); hits[id] = []; return }
        let w = DispatchWorkItem { [weak self] in self?.run(id, q) }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func run(_ id: UUID, _ q: String) {
        stopQuery()
        activeID = id
        let mq = NSMetadataQuery()
        mq.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemDisplayNameKey, q)
        mq.searchScopes = [NSMetadataQueryUserHomeScope, "/Applications", "/System/Applications", "/System/Applications/Utilities"]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: mq, queue: .main) { [weak self, weak mq] _ in
            guard let self, let mq else { return }
            mq.disableUpdates()
            var out: [NW5SearchHit] = []
            for case let item as NSMetadataItem in mq.results {
                guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, !NW5Search.isNoise(path) else { continue }
                let tree = item.value(forAttribute: NSMetadataItemContentTypeTreeKey) as? [String] ?? []
                out.append(NW5SearchHit(path: path, isApp: tree.contains("com.apple.application-bundle"),
                                        modified: item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date))
                if out.count >= 300 { break }
            }
            self.hits[id] = Array(NW5Search.rank(out, query: q).prefix(8))
            self.stopQuery()
        }
        query = mq
        searching = true
        mq.start()
    }

    private func stopQuery() {
        query?.stop()
        query = nil
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
        if searching { searching = false }
    }

    func open(_ hit: NW5SearchHit, reveal: Bool = false) {
        let url = URL(fileURLWithPath: hit.path)
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSWorkspace.shared.open(url) }
    }

    func forget(_ id: UUID) {
        text[id] = nil
        hits[id] = nil
        if activeID == id { stopQuery() }
    }
}

struct QuickSearchWidget: View {
    let ctx: WidgetContext

    var body: some View {
        let s = ctx.size
        ZStack {
            Image(systemName: "magnifyingglass")
                .font(.system(size: s * 0.36, weight: .medium))
                .foregroundStyle(ctx.accent)
        }
        .nwTileSquare(ctx)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("Quick Search: find apps, files and folders")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Quick Search")
        .accessibilityAddTraits(.isButton)
    }
}

struct QuickSearchWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NW5SearchModel.shared

    var body: some View {
        let id = ctx.item.id
        let text = ctx.interactive ? (m.text[id] ?? "") : "photo"
        let hits = ctx.interactive ? (m.hits[id] ?? []) : NW5Search.sample
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search apps, files and folders", text: Binding(get: { text }, set: { if ctx.interactive { m.setText(id, $0) } }))
                    .textFieldStyle(.plain)
                    .onSubmit { if ctx.interactive, let first = hits.first { m.open(first); ctx.closePopover() } }
                if m.searching && ctx.interactive { ProgressView().controlSize(.small) }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
            if hits.isEmpty {
                Text(text.trimmingCharacters(in: .whitespaces).count < 2 ? "Type at least two letters." : (m.searching ? "Searching…" : "Nothing found."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 2)
            }
            ForEach(hits) { h in
                Button {
                    guard ctx.interactive else { return }
                    m.open(h, reveal: NSEvent.modifierFlags.contains(.command))
                    ctx.closePopover()
                } label: {
                    HStack(spacing: 8) {
                        Image(nsImage: ctx.interactive ? IconCache.icon(forPath: h.path) : (NSImage(systemSymbolName: h.isApp ? "app" : "doc", accessibilityDescription: nil) ?? NSImage()))
                            .resizable().frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(h.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(NW5Search.abbreviate(h.path)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3).mwRow().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Return opens the first result. ⌘-click shows it in Finder.").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .nwPopover(width: 340)
    }
}
