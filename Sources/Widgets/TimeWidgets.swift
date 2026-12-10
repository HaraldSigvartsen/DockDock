import AppKit
import SwiftUI

// Time & Calendar: FlipClockWidget, TimerWidget, ProgressWidget, CountdownWidget.

// MARK: - Shared helpers (file-private)

/// The app calendar: week starts Monday, ISO week numbers.
private func timeWidgetsCalendar() -> Calendar { appCalendar }

private let timeWidgetsLocale = appLocale

/// Runs `body` after the current event (e.g. after a context menu has closed) so modal prompts don't nest in menu tracking.
private func timeWidgetsDeferred(_ body: @escaping () -> Void) {
    DispatchQueue.main.async(execute: body)
}

private func plural(_ n: Int, _ one: String, _ many: String) -> String { abs(n) == 1 ? one : many }

// MARK: - Flip clock

struct FlipClockWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.everyMinute) { tl in cards(tl.date) }
            } else {
                cards(Date())
            }
        }
        .tile(width: ctx.size * 1.8, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { openApp("/System/Applications/Clock.app") } }
    }

    private func cards(_ date: Date) -> some View {
        // Monotonic counters (minutes/hours since epoch in local time) so 59 → 00 flips one step forward.
        let local = date.timeIntervalSince1970 + Double(TimeZone.autoupdatingCurrent.secondsFromGMT(for: date))
        let minutes = floor(local / 60), hours = floor(local / 3600)
        let h = ctx.size * 0.76, w = ctx.size * 0.7
        let flip = Animation.easeInOut(duration: 0.7)
        return HStack(spacing: ctx.size * 0.07) {
            FlipClockCard(value: hours, modulo: 24, width: w, height: h)
                .animation(flip, value: hours)
            FlipClockCard(value: minutes, modulo: 60, width: w, height: h)
                .animation(flip, value: minutes)
        }
    }
}

/// One split-flap card. `value` is animatable: between two integers the fractional part drives the flap.
private struct FlipClockCard: View, Animatable {
    var value: Double
    let modulo: Int
    let width: CGFloat
    let height: CGFloat

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let base = floor(value)
        let p = value - base
        let moving = p > 0.001
        let from = digits(base), to = moving ? digits(base + 1) : from
        VStack(spacing: 0) {
            // Top: the new value waits underneath while the old top flap falls towards the viewer.
            half(to, top: true)
                .overlay {
                    if moving && p < 0.5 {
                        half(from, top: true, shade: p * 0.9)
                            .rotation3DEffect(.degrees(-180 * p), axis: (x: 1, y: 0, z: 0),
                                              anchor: .bottom, perspective: 0.45)
                    }
                }
                .zIndex(1)
            // Bottom: the old value stays until the new bottom flap lands on it.
            half(from, top: false, shade: moving && p >= 0.5 ? (1 - p) * 0.5 : 0)
                .overlay {
                    if moving && p >= 0.5 {
                        half(to, top: false, shade: (1 - p) * 0.9)
                            .rotation3DEffect(.degrees(180 * (1 - p)), axis: (x: 1, y: 0, z: 0),
                                              anchor: .top, perspective: 0.45)
                    }
                }
        }
        .overlay { hinge }
        .shadow(color: .black.opacity(0.25), radius: height * 0.04, y: height * 0.03)
    }

    private func digits(_ v: Double) -> String {
        let n = Int(v)
        return String(format: "%02d", ((n % modulo) + modulo) % modulo)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
    }

    private func face(_ text: String, shade: Double) -> some View {
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.17), Color(white: 0.11)],
                                      startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
            Text(text)
                .font(.system(size: height * 0.58, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.96))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal, width * 0.04)
            if shade > 0 { shape.fill(Color.black.opacity(shade)) }
        }
        .frame(width: width, height: height)
    }

    private func half(_ text: String, top: Bool, shade: Double = 0) -> some View {
        face(text, shade: shade)
            .frame(width: width, height: height / 2, alignment: top ? .top : .bottom)
            .clipped()
    }

    /// The split line with small hinge notches on both sides.
    private var hinge: some View {
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.6))
                .frame(height: max(0.75, height * 0.022))
            HStack {
                Capsule().fill(Color(white: 0.05)).frame(width: width * 0.05, height: height * 0.11)
                Spacer()
                Capsule().fill(Color(white: 0.05)).frame(width: width * 0.05, height: height * 0.11)
            }
            .padding(.horizontal, -width * 0.012)
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

// MARK: - Countdown timer ("Nedtelling")

final class TimerWidgetModel: ObservableObject {
    static let shared = TimerWidgetModel()
    static let presets: [Double] = [1, 3, 5, 10, 15, 30, 60]
    static let flashDuration: TimeInterval = 8

    struct Entry {
        var duration: TimeInterval
        var remaining: TimeInterval
        var endDate: Date?
        var finishedAt: Date?

        var running: Bool { endDate != nil }
        var finished: Bool { finishedAt != nil }
        var started: Bool { running || finished || remaining < duration - 0.5 }

        func remaining(at d: Date) -> TimeInterval { endDate.map { max(0, $0.timeIntervalSince(d)) } ?? remaining }
        func flashing(at d: Date) -> Bool { finishedAt.map { d.timeIntervalSince($0) < TimerWidgetModel.flashDuration } ?? false }
    }

    @Published private(set) var entries: [UUID: Entry] = [:]
    /// 4 Hz while a dock shows; while every dock is hidden only one wake-up, at the earliest end.
    private var ticker: DeadlineTicker?

    private init() {}

    /// Current state for a widget instance (non-mutating, safe to call from `body`).
    func entry(_ id: UUID, minutes: Double) -> Entry {
        entries[id] ?? Entry(duration: minutes * 60, remaining: minutes * 60)
    }

    func toggle(_ id: UUID, minutes: Double) {
        var e = entry(id, minutes: minutes)
        if let end = e.endDate {
            e.remaining = max(0, end.timeIntervalSinceNow)
            e.endDate = nil
        } else if e.finished {
            // First tap after the alarm just acknowledges it and rewinds.
            e.finishedAt = nil
            e.remaining = e.duration
        } else {
            if e.remaining <= 0 { e.remaining = e.duration }
            e.endDate = Date().addingTimeInterval(e.remaining)
        }
        entries[id] = e
        updateTicker()
    }

    func set(_ id: UUID, minutes: Double, start: Bool) {
        let d = minutes * 60
        entries[id] = Entry(duration: d, remaining: d, endDate: start ? Date().addingTimeInterval(d) : nil)
        updateTicker()
    }

    func reset(_ id: UUID, minutes: Double) {
        var e = entry(id, minutes: minutes)
        e.endDate = nil
        e.finishedAt = nil
        e.remaining = e.duration
        entries[id] = e
        updateTicker()
    }

    private func updateTicker() {
        if entries.values.contains(where: { $0.running }) {
            if ticker == nil {
                ticker = DeadlineTicker(interval: 0.25, deadline: { [weak self] in self?.earliestEnd }, tick: { [weak self] in self?.tick() })
            } else {
                ticker?.reschedule()
            }
        } else {
            ticker?.stop()
            ticker = nil
        }
    }

    private var earliestEnd: Date? { entries.values.compactMap(\.endDate).min() }

    private func tick() {
        let now = Date()
        var finished = false
        for (id, e) in entries {
            guard let end = e.endDate, end <= now else { continue }
            var done = e
            done.endDate = nil
            done.remaining = 0
            done.finishedAt = now
            entries[id] = done
            finished = true
        }
        if finished {
            NSSound(named: "Glass")?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSSound(named: "Glass")?.play() }
            // Redraw once the flash period is over.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.flashDuration + 0.05) { [weak self] in
                self?.objectWillChange.send()
            }
        } else {
            objectWillChange.send()
        }
        updateTicker()
    }
}

/// Helpers shared by the timer widget and its menu.
enum TimerWidgetSupport {
    static func minutes(_ ctx: WidgetContext) -> Double {
        let raw = (ctx.config["minutes"] ?? "").replacingOccurrences(of: ",", with: ".")
        guard let m = Double(raw), m > 0 else { return 5 }
        return min(m, 24 * 60)
    }

    static func store(_ minutes: Double, in ctx: WidgetContext) {
        let s = minutes == minutes.rounded() ? String(Int(minutes)) : String(format: "%.4g", minutes)
        ctx.setConfig("minutes", s)
    }

    static func apply(_ minutes: Double, ctx: WidgetContext) {
        guard ctx.interactive else { return }
        store(minutes, in: ctx)
        TimerWidgetModel.shared.set(ctx.item.id, minutes: minutes, start: true)
    }

    /// Accepts "10", "2,5", "1:30" (m:ss) or "1:30:00" (h:mm:ss).
    static func parse(_ raw: String) -> Double? {
        let s = raw.lowercased().replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "min", with: "").trimmingCharacters(in: .whitespaces)
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        let v = parts.map { $0! }
        let minutes: Double
        switch v.count {
        case 1: minutes = v[0]
        case 2: minutes = v[0] + v[1] / 60
        case 3: minutes = v[0] * 60 + v[1] + v[2] / 60
        default: return nil
        }
        guard minutes > 0 else { return nil }
        return min(minutes, 24 * 60)
    }

    static func promptCustom(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        let cur = minutes(ctx)
        var value = cur == cur.rounded() ? String(Int(cur)) : String(format: "%.4g", cur)
        var message = "Number of minutes (e.g. 20, or 1:30 for a minute and a half)."
        while true {
            guard let input = promptText("Custom Timer", message: message, value: value) else { return }
            if let m = parse(input) {
                apply(m, ctx: ctx)
                return
            }
            value = input
            message = "Couldn't understand “\(input)”. Enter a number of minutes, e.g. 20 or 1:30."
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func durationLabel(_ minutes: Double) -> String {
        if minutes >= 60, minutes.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(minutes / 60)) h" }
        if minutes == minutes.rounded() { return "\(Int(minutes)) min" }
        let secs = Int((minutes * 60).rounded())
        return secs < 60 ? "\(secs) s" : String(format: "%d:%02d min", secs / 60, secs % 60)
    }
}

struct TimerWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = TimerWidgetModel.shared

    var body: some View {
        let minutes = TimerWidgetSupport.minutes(ctx)
        let now = Date()
        let e = ctx.interactive
            ? m.entry(ctx.item.id, minutes: minutes)
            // Static gallery state: "running", 3:24 left of 5:00 (nothing ticks without the model timer).
            : TimerWidgetModel.Entry(duration: 5 * 60, remaining: 5 * 60, endDate: now.addingTimeInterval(3 * 60 + 24))
        Group {
            if ctx.interactive && e.flashing(at: now) {
                VisibleTimeline(.animation(minimumInterval: 1.0 / 30, paused: false)) { tl in
                    face(e, now: tl.date, pulse: (sin(tl.date.timeIntervalSinceReferenceDate * .pi * 3) + 1) / 2)
                }
            } else {
                face(e, now: now, pulse: 0)
            }
        }
        .help(help(e, minutes: minutes))
        .onTapGesture {
            guard ctx.interactive else { return }
            m.toggle(ctx.item.id, minutes: minutes)
        }
    }

    private func face(_ e: TimerWidgetModel.Entry, now: Date, pulse: Double) -> some View {
        let s = ctx.size
        let rem = e.remaining(at: now)
        let frac = e.finished ? 1 : (e.duration > 0 ? rem / e.duration : 0)
        let ringColor: Color = e.finished ? .green : (e.running || !e.started ? ctx.accent : ctx.accent.opacity(0.55))
        let symbol = e.finished ? "bell.fill" : (e.running ? "pause.fill" : "play.fill")
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: s * 0.07)
            Circle()
                .trim(from: max(0, min(0.999, 1 - frac)), to: 1)
                .stroke(ringColor, style: StrokeStyle(lineWidth: s * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: frac)
            VStack(spacing: 0) {
                Text(TimerWidgetSupport.format(rem))
                    .font(.system(size: s * 0.2, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Image(systemName: symbol)
                    .font(.system(size: s * 0.12))
                    .foregroundStyle(e.finished ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary))
                    .scaleEffect(1 + 0.2 * pulse)
            }
            .padding(.horizontal, s * 0.06)
        }
        .padding(s * 0.12)
        .tile(width: s, height: s, enabled: ctx.tiles)
        .background {
            // Alarm flash: the whole tile pulses green.
            if pulse > 0 {
                RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
                    .fill(Color.green.opacity(0.1 + 0.35 * pulse))
            }
        }
    }

    private func help(_ e: TimerWidgetModel.Entry, minutes: Double) -> String {
        if e.finished { return "Done! Click to reset" }
        if e.running { return "Timer – click to pause" }
        return "Timer (\(TimerWidgetSupport.durationLabel(e.duration / 60))) – click to start"
    }
}

struct TimerWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = TimerWidgetModel.shared

    var body: some View {
        let minutes = TimerWidgetSupport.minutes(ctx)
        let e = m.entry(ctx.item.id, minutes: minutes)
        let id = ctx.item.id
        Button(e.running ? "Pause" : (e.started && !e.finished ? "Resume" : "Start")) {
            guard ctx.interactive else { return }
            if e.finished { m.reset(id, minutes: minutes) }
            m.toggle(id, minutes: minutes)
        }
        Button("Reset") {
            guard ctx.interactive else { return }
            m.reset(id, minutes: minutes)
        }
        Menu("Duration") {
            ForEach(TimerWidgetModel.presets, id: \.self) { p in
                Button {
                    TimerWidgetSupport.apply(p, ctx: ctx)
                } label: {
                    if abs(e.duration - p * 60) < 0.5 {
                        Label(TimerWidgetSupport.durationLabel(p), systemImage: "checkmark")
                    } else {
                        Text(TimerWidgetSupport.durationLabel(p))
                    }
                }
            }
            Divider()
            Button("Custom…") { timeWidgetsDeferred { TimerWidgetSupport.promptCustom(ctx) } }
        }
    }
}

// MARK: - Progress of day/week/month/year ("Progress")

enum ProgressPeriod: String, CaseIterable {
    case day, week, month, year

    var menuTitle: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    var next: ProgressPeriod {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    static func of(_ ctx: WidgetContext) -> ProgressPeriod {
        ProgressPeriod(rawValue: ctx.config["period"] ?? "") ?? .day
    }

    func label(_ d: Date, _ cal: Calendar) -> String {
        switch self {
        case .day: return "Today"
        case .week: return "Week \(cal.component(.weekOfYear, from: d))"
        case .month:
            let f = DateFormatter()
            f.locale = timeWidgetsLocale
            f.dateFormat = "LLLL"
            return f.string(from: d).capitalized(with: timeWidgetsLocale)
        case .year: return String(cal.component(.year, from: d))
        }
    }

    /// Fraction passed and seconds left of the period containing `d`.
    func progress(_ d: Date, _ cal: Calendar) -> (fraction: Double, left: TimeInterval) {
        guard let iv = cal.dateInterval(of: component, for: d), iv.duration > 0 else { return (0, 0) }
        let f = min(1, max(0, d.timeIntervalSince(iv.start) / iv.duration))
        return (f, iv.end.timeIntervalSince(d))
    }
}

struct ProgressWidget: View {
    let ctx: WidgetContext

    var body: some View {
        let period = ProgressPeriod.of(ctx)
        Group {
            if ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 30)) { tl in content(period, tl.date) }
            } else {
                content(period, Date())
            }
        }
        .padding(.horizontal, ctx.size * 0.14)
        .tile(width: ctx.size * 1.5, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture {
            guard ctx.interactive else { return }
            ctx.setConfig("period", period.next.rawValue)
        }
    }

    private func content(_ period: ProgressPeriod, _ date: Date) -> some View {
        let s = ctx.size
        let cal = timeWidgetsCalendar()
        let (f, left) = period.progress(date, cal)
        let pct = Int((f * 100).rounded(.down))
        return VStack(alignment: .leading, spacing: s * 0.035) {
            Text(period.label(date, cal))
                .font(.system(size: s * 0.15, weight: .bold, design: .rounded))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text("\(pct)%")
                .font(.system(size: s * 0.3, weight: .semibold, design: .rounded))
                .monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(ctx.accent)
                        .frame(width: max(geo.size.height, geo.size.width * f))
                }
            }
            .frame(height: max(3, s * 0.08))
            .animation(.easeOut(duration: 0.5), value: f)
            .padding(.top, s * 0.02)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("\(period.label(date, cal)): \(String(format: "%.1f", f * 100))% elapsed – \(leftText(left)) left. Click to change period.")
    }

    private func leftText(_ t: TimeInterval) -> String {
        let mins = Int(t / 60)
        if mins < 60 { return "\(mins) min" }
        let hours = mins / 60
        if hours < 48 { return "\(hours) \(plural(hours, "hour", "hours"))" }
        let days = hours / 24
        return "\(days) \(plural(days, "day", "days"))"
    }
}

struct ProgressWidgetMenu: View {
    let ctx: WidgetContext

    var body: some View {
        let current = ProgressPeriod.of(ctx)
        ForEach(ProgressPeriod.allCases, id: \.self) { p in
            Button {
                guard ctx.interactive else { return }
                ctx.setConfig("period", p.rawValue)
            } label: {
                if p == current { Label(p.menuTitle, systemImage: "checkmark") } else { Text(p.menuTitle) }
            }
        }
    }
}

// MARK: - Days until a date ("Countdown")

enum CountdownSupport {
    static func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        let cal = timeWidgetsCalendar()
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let c = cal.dateComponents([.year, .month, .day], from: date)
        guard c.year == y, c.month == m, c.day == d else { return nil }
        return date
    }

    /// Parses the stored ISO value (yyyy-MM-dd).
    static func parseISO(_ s: String?) -> Date? {
        guard let s else { return nil }
        let p = s.split(separator: "-").map { Int($0) }
        guard p.count == 3, let y = p[0], let m = p[1], let d = p[2], y >= 1000 else { return nil }
        return make(y, m, d)
    }

    static func iso(_ d: Date) -> String {
        let c = timeWidgetsCalendar().dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func display(_ d: Date, _ format: String = "dd/MM/yyyy") -> String {
        let f = DateFormatter()
        f.locale = timeWidgetsLocale
        f.dateFormat = format
        return f.string(from: d)
    }

    /// Next occurrence (today or later) of day/month.
    static func upcoming(_ m: Int, _ d: Int) -> Date? {
        let cal = timeWidgetsCalendar()
        let today = cal.startOfDay(for: Date())
        let y = cal.component(.year, from: today)
        if let date = make(y, m, d), date >= today { return date }
        // 29/02: the next leap year (never more than 8 years away: 2096 → 2104).
        for ahead in 1...8 { if let date = make(y + ahead, m, d) { return date } }
        return nil
    }

    /// Lenient user input: 24/12/2026, 24.12.2026, 24/12/26, 2026-12-24, 24/12, "24 Dec", "Dec 24", "24 December 2026".
    static func parseUser(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = trimmed.lowercased()
        if s.isEmpty { return nil }
        let parts = s.split(whereSeparator: { ".-/ ".contains($0) }).map(String.init)
        if (2...3).contains(parts.count), parts.allSatisfy({ Int($0) != nil }) {
            let n = parts.map { Int($0)! }
            if parts.count == 3 {
                if parts[0].count == 4 { return make(n[0], n[1], n[2]) }
                return make(n[2] < 100 ? 2000 + n[2] : n[2], n[1], n[0])
            }
            return upcoming(n[1], n[0])
        }
        let f = DateFormatter()
        f.locale = timeWidgetsLocale
        f.isLenient = true
        // Lenient parsing would turn "32 Dec" into some other day: the day the user typed must be the day we got.
        let typed = Set(trimmed.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) })
        func plausible(_ d: Date) -> Bool { typed.contains(Calendar(identifier: .gregorian).component(.day, from: d)) }
        for fmt in ["d MMMM yyyy", "d MMM yyyy", "MMMM d yyyy", "MMM d yyyy", "MMMM d, yyyy", "MMM d, yyyy", "d. MMMM yyyy", "d. MMM yyyy"] {
            f.dateFormat = fmt
            if let d = f.date(from: trimmed), plausible(d) { return timeWidgetsCalendar().startOfDay(for: d) }
        }
        for fmt in ["d MMMM", "d MMM", "MMMM d", "MMM d", "d. MMMM", "d. MMM"] {
            f.dateFormat = fmt
            if let d = f.date(from: trimmed), plausible(d) {
                let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: d)
                if let m = c.month, let day = c.day { return upcoming(m, day) }
            }
        }
        return nil
    }

    static func days(until target: Date, from now: Date) -> Int {
        let cal = timeWidgetsCalendar()
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: target)).day ?? 0
    }

    static func pickDate(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        var value = parseISO(ctx.config["date"]).map { display($0) } ?? ""
        var message = "Which day are you counting down to? Enter e.g. 24/12/2026 or “24 Dec”."
        while true {
            guard let input = promptText("Choose Date", message: message, value: value) else { return }
            if let d = parseUser(input) {
                ctx.setConfig("date", iso(d))
                if (ctx.config["title"] ?? "").isEmpty,
                   let t = promptText("What are you counting down to?", message: "Give the countdown a name, e.g. “Holiday”.", value: "") {
                    ctx.setConfig("title", t)
                }
                return
            }
            value = input
            message = "Couldn't find a date in “\(input)”. Try e.g. 24/12/2026, 2026-12-24 or “24 Dec”."
        }
    }

    static func editTitle(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        if let t = promptText("Edit Title", message: "What are you counting down to?", value: ctx.config["title"] ?? "") {
            ctx.setConfig("title", t)
        }
    }
}

struct CountdownWidget: View {
    let ctx: WidgetContext

    var body: some View {
        let target = CountdownSupport.parseISO(ctx.config["date"])
        Group {
            if let target, ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 60)) { tl in counter(target, title: ctx.config["title"], now: tl.date) }
            } else if let target {
                counter(target, title: ctx.config["title"], now: Date())
            } else if !ctx.interactive {
                // Gallery sample.
                counter(Date().addingTimeInterval(12 * 86400), title: "Holiday", now: Date())
            } else {
                empty
            }
        }
        .padding(.horizontal, ctx.size * 0.1)
        .tile(width: ctx.size * 1.6, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture {
            guard ctx.interactive, target == nil else { return }
            CountdownSupport.pickDate(ctx)
        }
    }

    private var empty: some View {
        VStack(spacing: ctx.size * 0.05) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: ctx.size * 0.3, weight: .medium))
                .foregroundStyle(ctx.accent)
            Text("Choose Date")
                .font(.system(size: ctx.size * 0.15, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .help("Click to choose a date to count down to")
    }

    private func counter(_ target: Date, title: String?, now: Date) -> some View {
        let s = ctx.size
        let days = CountdownSupport.days(until: target, from: now)
        let title = (title ?? "").isEmpty ? nil : title
        let dateText = CountdownSupport.display(target, "d MMM")
        let subtitle: String = {
            if days < 0 { return "ago" + (title.map { " · " + $0 } ?? " \(dateText)") }
            return title ?? dateText
        }()
        return VStack(spacing: 0) {
            if days == 0 {
                Text("Today!")
                    .font(.system(size: s * 0.3, weight: .bold, design: .rounded))
                    .foregroundStyle(ctx.accent)
                    .padding(.bottom, s * 0.03)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: s * 0.04) {
                    Text(String(abs(days)))
                        .font(.system(size: s * 0.4, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(plural(days, "day", "days"))
                        .font(.system(size: s * 0.16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            Text(subtitle)
                .font(.system(size: s * 0.15, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .help(helpText(days: days, title: title, target: target))
    }

    private func helpText(days: Int, title: String?, target: Date) -> String {
        let date = CountdownSupport.display(target, "EEEE d MMMM yyyy")
        let what = title.map { "\($0) – " } ?? ""
        if days == 0 { return "\(what)today (\(date))" }
        if days < 0 { return "\(what)\(date), \(-days) \(plural(days, "day", "days")) ago" }
        return "\(what)\(date), in \(days) \(plural(days, "day", "days"))"
    }
}

struct CountdownWidgetMenu: View {
    let ctx: WidgetContext

    var body: some View {
        Button("Choose Date…") { timeWidgetsDeferred { CountdownSupport.pickDate(ctx) } }
        Button("Edit Title…") { timeWidgetsDeferred { CountdownSupport.editTitle(ctx) } }
        if ctx.config["date"] != nil {
            Button("Remove Countdown") {
                guard ctx.interactive else { return }
                ctx.setConfig("date", nil)
                ctx.setConfig("title", nil)
            }
        }
    }
}
