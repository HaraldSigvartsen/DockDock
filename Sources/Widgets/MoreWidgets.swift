import AppKit
import SwiftUI

// More widgets, part 1: MonthCalendar, Todo, Uptime, QuoteOfDay, TimeZones, SunTimes.
// Part 2 (Bluetooth batteries, Crypto, Shortcuts) lives in MoreWidgets2.swift.
// No property-wrapper macros: state lives in ObservableObject singletons keyed by `ctx.item.id`.

// MARK: - Shared helpers (internal, prefixed MW)

let mwRowShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

extension View {
    /// Subtle filled row background used in the popovers.
    func mwRow(highlight: Bool = false) -> some View {
        background(mwRowShape.fill(Color.primary.opacity(highlight ? 0.1 : 0.06)))
    }
}

/// Small uppercase caption used at the top of tiles ("UPTIME", "BTC", ...).
func mwCaption(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size * 0.14, weight: .bold, design: .rounded))
        .textCase(.uppercase)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
}

/// Runs a process to completion and returns its status and stdout. Blocking: call off the main thread. A tool that
/// hangs is asked to stop after `timeout` seconds and killed a second later (status -2), so no widget ever waits
/// forever or leaves a zombie behind. Output is collected as it arrives, so a helper the tool left running (still
/// holding the pipe) can't keep us waiting once the tool itself is gone.
func mwRunProcess(_ path: String, _ args: [String], timeout: TimeInterval = 10) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    let sink = ProcessOutput()
    let eof = DispatchSemaphore(value: 0)
    pipe.fileHandleForReading.readabilityHandler = { h in
        let d = h.availableData
        if d.isEmpty { h.readabilityHandler = nil; eof.signal() } else { sink.append(d) }
    }
    do { try p.run() } catch { pipe.fileHandleForReading.readabilityHandler = nil; return (-1, "") }
    let pid = p.processIdentifier
    let watchdog = DispatchWorkItem {
        guard p.isRunning else { return }
        sink.markKilled()
        p.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { if p.isRunning { kill(pid, SIGKILL) } }
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
    p.waitUntilExit()
    watchdog.cancel()
    _ = eof.wait(timeout: .now() + 1)
    pipe.fileHandleForReading.readabilityHandler = nil
    let (data, killed) = sink.snapshot()
    return (killed ? -2 : p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

/// Output collected on the file handle's queue, read by the caller once the process is gone.
final class ProcessOutput {
    private let lock = NSLock()
    private var data = Data()
    private var killed = false
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    func markKilled() { lock.lock(); killed = true; lock.unlock() }
    func snapshot() -> (Data, Bool) { lock.lock(); defer { lock.unlock() }; return (data, killed) }
}

private let mwFormatterLock = NSLock()
private var mwFormatterCache: [String: DateFormatter] = [:]

/// A date formatter for `format` in `tz`. Formatters are expensive to build and widgets ask for them on every redraw,
/// so they are kept (a handful of formats and zones at most).
func mwFormatter(_ format: String, tz: TimeZone = .autoupdatingCurrent) -> DateFormatter {
    let key = format + "|" + tz.identifier
    mwFormatterLock.lock()
    defer { mwFormatterLock.unlock() }
    if let f = mwFormatterCache[key] { return f }
    let f = DateFormatter()
    f.locale = appLocale
    f.timeZone = tz
    f.dateFormat = format
    if mwFormatterCache.count > 64 { mwFormatterCache.removeAll() }
    mwFormatterCache[key] = f
    return f
}

/// Day-granular index used by the daily quote (days since 1970 in local time).
func mwDayNumber(_ date: Date = Date()) -> Int {
    let c = appCalendar.dateComponents([.year, .month, .day], from: date)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let d = utc.date(from: c) ?? date
    return Int(floor(d.timeIntervalSince1970 / 86400))
}

// MARK: - 1. Month calendar

enum MWMonth {
    /// Weeks (Monday first) of the month containing `date`; nil entries pad the first/last week.
    static func grid(for date: Date, calendar cal: Calendar = appCalendar) -> [[Date?]] {
        guard let interval = cal.dateInterval(of: .month, for: date),
              let days = cal.range(of: .day, in: .month, for: date) else { return [] }
        let first = interval.start
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        for d in days { cells.append(cal.date(byAdding: .day, value: d - 1, to: first)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    static func title(_ date: Date, short: Bool = false) -> String {
        mwFormatter(short ? "MMM yyyy" : "LLLL yyyy").string(from: date).capitalized(with: appLocale)
    }

    static let weekdayInitials = ["M", "T", "W", "T", "F", "S", "S"]
}

final class MWCalendarModel: ObservableObject {
    static let shared = MWCalendarModel()
    /// Months shown relative to the current one in each popover.
    @Published var offsets: [UUID: Int] = [:]
    func offset(_ id: UUID) -> Int { offsets[id] ?? 0 }
    func move(_ id: UUID, by n: Int) { offsets[id] = offset(id) + n }
    func reset(_ id: UUID) { offsets[id] = nil }
}

struct MonthCalendarWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 60)) { tl in content(tl.date) }
            } else {
                content(Date())
            }
        }
        .tile(width: ctx.size * 1.5, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { openApp("/System/Applications/Calendar.app") } }
    }

    private func content(_ now: Date) -> some View {
        let s = ctx.size
        let cal = appCalendar
        let weeks = MWMonth.grid(for: now)
        let today = cal.startOfDay(for: now)
        return VStack(spacing: s * 0.03) {
            Text(MWMonth.title(now, short: true))
                .font(.system(size: s * 0.15, weight: .bold, design: .rounded))
                .textCase(.uppercase)
                .foregroundStyle(ctx.accent)
                .lineLimit(1)
            GeometryReader { geo in
                let rowH = geo.size.height / CGFloat(max(weeks.count, 1))
                VStack(spacing: 0) {
                    ForEach(0..<weeks.count, id: \.self) { w in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { d in
                                cell(weeks[w][d], today: today, cal: cal, rowH: rowH)
                            }
                        }
                        .frame(height: rowH)
                    }
                }
            }
        }
        .padding(.horizontal, s * 0.09)
        .padding(.top, s * 0.07)
        .padding(.bottom, s * 0.08)
        .help("\(MWMonth.title(now)) – Click to open Calendar")
    }

    private func cell(_ date: Date?, today: Date, cal: Calendar, rowH: CGFloat) -> some View {
        let s = ctx.size
        let font = min(s * 0.115, rowH * 0.92)
        return ZStack {
            if let date {
                let isToday = cal.isDate(date, inSameDayAs: today)
                let weekend = cal.isDateInWeekend(date)
                if isToday { Circle().fill(ctx.accent).frame(width: rowH * 1.02, height: rowH * 1.02) }
                Text("\(cal.component(.day, from: date))")
                    .font(.system(size: font, weight: isToday ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : (weekend ? Color.secondary : Color.primary))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MonthCalendarWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Month…") { ctx.openPopover() }
        Button("Open Calendar") { openApp("/System/Applications/Calendar.app") }
    }
}

struct MonthCalendarWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWCalendarModel.shared

    var body: some View {
        let id = ctx.item.id
        let cal = appCalendar
        let now = Date()
        let shown = cal.date(byAdding: .month, value: m.offset(id), to: now) ?? now
        let weeks = MWMonth.grid(for: shown)
        let today = cal.startOfDay(for: now)
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(MWMonth.title(shown)).font(.headline).lineLimit(1).fixedSize()
                Spacer()
                navButton("chevron.left", help: "Previous Month") { m.move(id, by: -1) }
                Button("Today") { m.reset(id) }
                    .disabled(m.offset(id) == 0)
                navButton("chevron.right", help: "Next Month") { m.move(id, by: 1) }
            }
            HStack(spacing: 0) {
                Text("Wk").frame(width: 26)
                ForEach(0..<7, id: \.self) { i in
                    Text(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][i])
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            VStack(spacing: 2) {
                ForEach(0..<weeks.count, id: \.self) { w in
                    HStack(spacing: 0) {
                        let firstDay = weeks[w].compactMap { $0 }.first
                        Text(firstDay.map { String(cal.component(.weekOfYear, from: $0)) } ?? "")
                            .font(.system(size: 10, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .frame(width: 26)
                        ForEach(0..<7, id: \.self) { d in
                            day(weeks[w][d], today: today, cal: cal)
                        }
                    }
                }
            }
            HStack {
                Button("Open Calendar") {
                    openApp("/System/Applications/Calendar.app")
                    ctx.closePopover()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                Spacer()
            }
        }
        .padding(14)
        .frame(width: 300)
        .onDisappear { m.reset(id) }
    }

    private func navButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 18, height: 18)
        }
        .help(help)
    }

    private func day(_ date: Date?, today: Date, cal: Calendar) -> some View {
        ZStack {
            if let date {
                let isToday = cal.isDate(date, inSameDayAs: today)
                let weekend = cal.isDateInWeekend(date)
                if isToday { Circle().fill(ctx.accent).frame(width: 28, height: 28) }
                Text("\(cal.component(.day, from: date))")
                    .font(.system(size: 13, weight: isToday ? .bold : .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : (weekend ? Color.secondary : Color.primary))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30)
    }
}

// MARK: - 2. To-Do list

struct MWTodoItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var done = false
}

final class MWTodoModel: ObservableObject {
    static let shared = MWTodoModel()
    @Published var drafts: [UUID: String] = [:]
    @Published var hovered: UUID?
    private var cache: [UUID: [MWTodoItem]] = [:]

    static let sample: [MWTodoItem] = [
        MWTodoItem(text: "Send invoice to Nordlys", done: true),
        MWTodoItem(text: "Book dentist appointment"),
        MWTodoItem(text: "Review pull requests"),
        MWTodoItem(text: "Buy milk"),
    ]

    func items(_ ctx: WidgetContext) -> [MWTodoItem] {
        if !ctx.interactive { return Self.sample }
        if let c = cache[ctx.item.id] { return c }
        return Self.decode(ctx.config["todos"])
    }

    func forget(_ id: UUID) { cache[id] = nil; drafts[id] = nil }

    func add(_ text: String, _ ctx: WidgetContext) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ctx.interactive, !t.isEmpty else { return }
        save(items(ctx) + [MWTodoItem(text: t)], ctx)
    }

    func toggle(_ id: UUID, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        var l = items(ctx)
        guard let i = l.firstIndex(where: { $0.id == id }) else { return }
        l[i].done.toggle()
        save(l, ctx)
    }

    func delete(_ id: UUID, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        save(items(ctx).filter { $0.id != id }, ctx)
    }

    func clearDone(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        save(items(ctx).filter { !$0.done }, ctx)
    }

    /// Moves `id` to sit just before `target` (or to the end when `target` is nil).
    func move(_ id: UUID, before target: UUID?, _ ctx: WidgetContext) {
        guard ctx.interactive, id != target else { return }
        var l = items(ctx)
        guard let from = l.firstIndex(where: { $0.id == id }) else { return }
        let item = l.remove(at: from)
        if let target, let to = l.firstIndex(where: { $0.id == target }) { l.insert(item, at: to) } else { l.append(item) }
        save(l, ctx)
    }

    func nudge(_ id: UUID, by delta: Int, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        var l = items(ctx)
        guard let i = l.firstIndex(where: { $0.id == id }), l.indices.contains(i + delta) else { return }
        l.swapAt(i, i + delta)
        save(l, ctx)
    }

    private func save(_ l: [MWTodoItem], _ ctx: WidgetContext) {
        objectWillChange.send()
        cache[ctx.item.id] = l
        ctx.setConfig("todos", l.isEmpty ? nil : Self.encode(l))
    }

    static func decode(_ json: String?) -> [MWTodoItem] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([MWTodoItem].self, from: data)) ?? []
    }

    static func encode(_ l: [MWTodoItem]) -> String {
        (try? JSONEncoder().encode(l)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}

struct TodoWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWTodoModel.shared

    var body: some View {
        let s = ctx.size
        let items = m.items(ctx)
        let open = items.filter { !$0.done }
        VStack(alignment: .leading, spacing: s * 0.05) {
            HStack(spacing: s * 0.06) {
                Image(systemName: open.isEmpty && !items.isEmpty ? "checkmark.circle.fill" : "checklist")
                    .font(.system(size: s * 0.17, weight: .semibold))
                    .foregroundStyle(open.isEmpty && !items.isEmpty ? Color.green : ctx.accent)
                Text(open.isEmpty ? (items.isEmpty ? "To-Do" : "All Done") : "\(open.count) open")
                    .font(.system(size: s * 0.15, weight: .bold, design: .rounded))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text(open.first?.text ?? (items.isEmpty ? "Add a task" : "Nothing left"))
                .font(.system(size: s * 0.2, weight: .semibold))
                .foregroundStyle(open.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.leading)
        }
        .lineLimit(1)
        .padding(.horizontal, s * 0.14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(width: s * 1.6, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(open.isEmpty ? "To-Do List" : "Next: \(open[0].text)")
    }
}

struct TodoWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWTodoModel.shared

    var body: some View {
        let items = m.items(ctx)
        Button("Add Task…") { ctx.openPopover() }
        if items.contains(where: { $0.done }) {
            Button("Clear Completed") { m.clearDone(ctx) }
        }
    }
}

struct TodoWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWTodoModel.shared

    var body: some View {
        let id = ctx.item.id
        let items = m.items(ctx)
        let openCount = items.filter { !$0.done }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("To-Do").font(.headline)
                if !items.isEmpty {
                    Text("\(openCount) open").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if items.contains(where: { $0.done }) {
                    Button("Clear Completed") { m.clearDone(ctx) }
                        .buttonStyle(.link).font(.system(size: 12))
                }
            }
            HStack(spacing: 6) {
                TextField("New task…", text: Binding(get: { m.drafts[id] ?? "" }, set: { m.drafts[id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addDraft() }
                Button("Add") { addDraft() }
                    .disabled((m.drafts[id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checklist").font(.system(size: 26)).foregroundStyle(ctx.accent)
                    Text("No tasks yet").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            } else if items.count <= 8 {
                VStack(spacing: 4) { rows(items) }
            } else {
                ScrollView { VStack(spacing: 4) { rows(items) } }.frame(height: 300)
            }
            if items.count > 1 {
                Text("Drag tasks to reorder").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func addDraft() {
        let id = ctx.item.id
        m.add(m.drafts[id] ?? "", ctx)
        m.drafts[id] = ""
    }

    @ViewBuilder private func rows(_ items: [MWTodoItem]) -> some View {
        ForEach(items) { item in
            row(item, count: items.count)
        }
    }

    private func row(_ item: MWTodoItem, count: Int) -> some View {
        let hovered = m.hovered == item.id
        return HStack(alignment: .top, spacing: 9) {
            Button { m.toggle(item.id, ctx) } label: {
                ZStack {
                    Circle().strokeBorder(item.done ? ctx.accent : Color.secondary, lineWidth: 1.5)
                    if item.done {
                        Circle().fill(ctx.accent)
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                    }
                }
                .frame(width: 17, height: 17)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(item.done ? "Mark as Open" : "Mark as Done")
            Text(item.text)
                .font(.system(size: 13))
                .foregroundStyle(item.done ? Color.secondary : Color.primary)
                .strikethrough(item.done)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { m.delete(item.id, ctx) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .opacity(hovered ? 1 : 0)
            .help("Delete")
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .mwRow(highlight: hovered)
        .onHover { inside in
            if inside { m.hovered = item.id } else if m.hovered == item.id { m.hovered = nil }
        }
        .draggable(item.id.uuidString)
        .dropDestination(for: String.self) { dropped, _ in
            guard let raw = dropped.first, let moving = UUID(uuidString: raw) else { return false }
            m.move(moving, before: item.id, ctx)
            return true
        }
        .contextMenu {
            Button("Move Up") { m.nudge(item.id, by: -1, ctx) }
            Button("Move Down") { m.nudge(item.id, by: 1, ctx) }
            Divider()
            Button("Delete") { m.delete(item.id, ctx) }
        }
    }
}

// MARK: - 3. Uptime

enum MWUptime {
    static func bootDate() -> Date? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
    }

    /// "3 d 4 h", "5 h 12 m", "42 min".
    static func text(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let d = total / 86400, h = total % 86400 / 3600, m = total % 3600 / 60
        if d > 0 { return "\(d) d \(h) h" }
        if h > 0 { return "\(h) h \(m) m" }
        return "\(m) min"
    }
}

struct UptimeWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.periodic(from: .now, by: 30)) { tl in content(tl.date) }
            } else {
                content(Date())
            }
        }
        .tile(width: ctx.size * 1.3, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { openApp("/System/Applications/Utilities/Activity Monitor.app") } }
    }

    private func content(_ now: Date) -> some View {
        let s = ctx.size
        let boot = ctx.interactive ? MWUptime.bootDate() : now.addingTimeInterval(-(3 * 86400 + 4 * 3600 + 25 * 60))
        let text = boot.map { MWUptime.text(now.timeIntervalSince($0)) } ?? "–"
        return VStack(spacing: s * 0.04) {
            HStack(spacing: s * 0.05) {
                Image(systemName: "power").font(.system(size: s * 0.13, weight: .bold)).foregroundStyle(ctx.accent)
                mwCaption("Uptime", size: s)
            }
            Text(text)
                .font(.system(size: s * 0.27, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, s * 0.08)
        .help(boot.map { "Up since " + mwFormatter("EEE d MMM, HH:mm").string(from: $0) } ?? "Uptime")
    }
}

// MARK: - 4. Quote of the day

struct MWQuote {
    let text: String
    let author: String
}

enum MWQuotes {
    /// Public domain only: authors who died before 1950, or anonymous proverbs.
    static let all: [MWQuote] = [
        MWQuote(text: "The journey of a thousand miles begins with a single step.", author: "Lao Tzu"),
        MWQuote(text: "Nature does not hurry, yet everything is accomplished.", author: "Lao Tzu"),
        MWQuote(text: "It does not matter how slowly you go as long as you do not stop.", author: "Confucius"),
        MWQuote(text: "Real knowledge is to know the extent of one's ignorance.", author: "Confucius"),
        MWQuote(text: "Well begun is half done.", author: "Aristotle"),
        MWQuote(text: "The unexamined life is not worth living.", author: "Socrates"),
        MWQuote(text: "No man ever steps in the same river twice.", author: "Heraclitus"),
        MWQuote(text: "Fortune favours the bold.", author: "Virgil"),
        MWQuote(text: "Dare to be wise.", author: "Horace"),
        MWQuote(text: "While there's life, there's hope.", author: "Cicero"),
        MWQuote(text: "It is a bad plan that admits of no modification.", author: "Publilius Syrus"),
        MWQuote(text: "The mind is not a vessel to be filled, but a fire to be kindled.", author: "Plutarch"),
        MWQuote(text: "The soul becomes dyed with the colour of its thoughts.", author: "Marcus Aurelius"),
        MWQuote(text: "While we are postponing, life speeds by.", author: "Seneca"),
        MWQuote(text: "Difficulties strengthen the mind, as labour does the body.", author: "Seneca"),
        MWQuote(text: "It is not that we have a short time to live, but that we waste a lot of it.", author: "Seneca"),
        MWQuote(text: "Men are disturbed not by things, but by the views which they take of them.", author: "Epictetus"),
        MWQuote(text: "Slow and steady wins the race.", author: "Aesop"),
        MWQuote(text: "United we stand, divided we fall.", author: "Aesop"),
        MWQuote(text: "No act of kindness, no matter how small, is ever wasted.", author: "Aesop"),
        MWQuote(text: "Chance favours only the prepared mind.", author: "Louis Pasteur"),
        MWQuote(text: "I think, therefore I am.", author: "René Descartes"),
        MWQuote(text: "There is nothing either good or bad, but thinking makes it so.", author: "William Shakespeare"),
        MWQuote(text: "Better three hours too soon than a minute too late.", author: "William Shakespeare"),
        MWQuote(text: "Brevity is the soul of wit.", author: "William Shakespeare"),
        MWQuote(text: "Nothing will ever be attempted if all possible objections must first be overcome.", author: "Samuel Johnson"),
        MWQuote(text: "What is written without effort is in general read without pleasure.", author: "Samuel Johnson"),
        MWQuote(text: "Lost time is never found again.", author: "Benjamin Franklin"),
        MWQuote(text: "Well done is better than well said.", author: "Benjamin Franklin"),
        MWQuote(text: "Early to bed and early to rise makes a man healthy, wealthy and wise.", author: "Benjamin Franklin"),
        MWQuote(text: "Never put off till tomorrow what you can do today.", author: "Thomas Jefferson"),
        MWQuote(text: "There is no charm equal to tenderness of heart.", author: "Jane Austen"),
        MWQuote(text: "No one is useless in this world who lightens the burden of another.", author: "Charles Dickens"),
        MWQuote(text: "Nothing great was ever achieved without enthusiasm.", author: "Ralph Waldo Emerson"),
        MWQuote(text: "Do the thing and you shall have the power.", author: "Ralph Waldo Emerson"),
        MWQuote(text: "The only way to have a friend is to be one.", author: "Ralph Waldo Emerson"),
        MWQuote(text: "Our life is frittered away by detail. Simplify, simplify.", author: "Henry David Thoreau"),
        MWQuote(text: "Things do not change; we change.", author: "Henry David Thoreau"),
        MWQuote(text: "Great is the art of beginning, but greater is the art of ending.", author: "Henry Wadsworth Longfellow"),
        MWQuote(text: "Hope is the thing with feathers that perches in the soul.", author: "Emily Dickinson"),
        MWQuote(text: "To travel hopefully is a better thing than to arrive.", author: "Robert Louis Stevenson"),
        MWQuote(text: "Courage is resistance to fear, mastery of fear, not absence of fear.", author: "Mark Twain"),
        MWQuote(text: "The best way to cheer yourself up is to try to cheer somebody else up.", author: "Mark Twain"),
        MWQuote(text: "Experience is simply the name we give our mistakes.", author: "Oscar Wilde"),
        MWQuote(text: "We are all in the gutter, but some of us are looking at the stars.", author: "Oscar Wilde"),
        MWQuote(text: "Life can only be understood backwards; but it must be lived forwards.", author: "Søren Kierkegaard"),
        MWQuote(text: "He who has a why to live can bear almost any how.", author: "Friedrich Nietzsche"),
        MWQuote(text: "The strongest of all warriors are these two: time and patience.", author: "Leo Tolstoy"),
        MWQuote(text: "Knowing is not enough; we must apply. Willing is not enough; we must do.", author: "Johann Wolfgang von Goethe"),
        MWQuote(text: "The strongest man in the world is he who stands most alone.", author: "Henrik Ibsen"),
        MWQuote(text: "The difficult is what takes a little time; the impossible is what takes a little longer.", author: "Fridtjof Nansen"),
        MWQuote(text: "Genius is one per cent inspiration, ninety-nine per cent perspiration.", author: "Thomas Edison"),
        MWQuote(text: "A stitch in time saves nine.", author: "Proverb"),
        MWQuote(text: "Many hands make light work.", author: "Proverb"),
        MWQuote(text: "Rome wasn't built in a day.", author: "Proverb"),
        MWQuote(text: "Actions speak louder than words.", author: "Proverb"),
        MWQuote(text: "Where there's a will, there's a way.", author: "Proverb"),
        MWQuote(text: "Measure twice, cut once.", author: "Proverb"),
        MWQuote(text: "Little strokes fell great oaks.", author: "Proverb"),
        MWQuote(text: "A smooth sea never made a skilled sailor.", author: "Proverb"),
        MWQuote(text: "There is no bad weather, only bad clothes.", author: "Scandinavian proverb"),
        MWQuote(text: "Fall seven times, stand up eight.", author: "Japanese proverb"),
        MWQuote(text: "It is better to light a candle than to curse the darkness.", author: "Chinese proverb"),
    ]

    static func ymd(_ date: Date = Date()) -> String { mwFormatter("yyyy-MM-dd").string(from: date) }

    /// Index shown today: rotates daily, plus the number of "Next Quote" taps made today.
    static func index(_ ctx: WidgetContext, date: Date = Date()) -> Int {
        let n = all.count
        var skip = 0
        if ctx.config["quoteDay"] == ymd(date) { skip = min(100_000, max(0, Int(ctx.config["quoteSkip"] ?? "") ?? 0)) }   // clamped: Int.max would overflow below
        return (((mwDayNumber(date) + skip) % n) + n) % n
    }

    static func current(_ ctx: WidgetContext) -> MWQuote { all[index(ctx)] }

    static func next(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        let today = ymd()
        let skip = (ctx.config["quoteDay"] == today ? min(100_000, max(0, Int(ctx.config["quoteSkip"] ?? "") ?? 0)) : 0) + 1
        ctx.setConfig("quoteDay", today)
        ctx.setConfig("quoteSkip", String(skip))
    }
}

/// Popover state: the popover's `ctx` is a snapshot, so "Next Quote" keeps its own counter and mirrors it to config.
final class MWQuoteModel: ObservableObject {
    static let shared = MWQuoteModel()
    @Published var extra: [UUID: Int] = [:]
    @Published var copied: UUID?

    /// From the popover: its own snapshot of config is stale, so count locally (reset on close) and mirror to config.
    func next(_ ctx: WidgetContext) {
        extra[ctx.item.id, default: 0] += 1
        MWQuotes.next(ctx)
    }

    func reset(_ id: UUID) { extra[id] = nil }

    func quote(_ ctx: WidgetContext) -> MWQuote {
        let n = MWQuotes.all.count
        let base = MWQuotes.index(ctx)
        return MWQuotes.all[(base + extra[ctx.item.id, default: 0]) % n]
    }

    func copy(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        let q = quote(ctx)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("“\(q.text)” – \(q.author)", forType: .string)
        copied = ctx.item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.copied == ctx.item.id { self?.copied = nil }
        }
    }
}

struct QuoteOfDayWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.everyMinute) { _ in content }   // so the quote changes at midnight, not up to 10 minutes later
            } else {
                content
            }
        }
        .tile(width: ctx.size * 2.4, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }

    private var content: some View {
        let s = ctx.size
        let q = MWQuotes.current(ctx)
        return VStack(alignment: .leading, spacing: s * 0.05) {
            Text("“\(q.text)”")
                .font(.system(size: s * 0.17, weight: .medium, design: .serif))
                .italic()
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
                .frame(maxHeight: .infinity, alignment: .center)
            Text("– \(q.author)")
                .font(.system(size: s * 0.135, weight: .semibold))
                .foregroundStyle(ctx.accent)
                .lineLimit(1)
        }
        .padding(.horizontal, s * 0.16)
        .padding(.vertical, s * 0.12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("\(q.text) – \(q.author)")
    }
}

struct QuoteOfDayWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWQuoteModel.shared

    var body: some View {
        Button("Next Quote") { MWQuotes.next(ctx) }
        Button("Copy Quote") { m.copy(ctx) }
    }
}

struct QuoteOfDayWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWQuoteModel.shared

    var body: some View {
        let q = m.quote(ctx)
        VStack(alignment: .leading, spacing: 12) {
            Text("Quote of the Day").font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                Text("“\(q.text)”")
                    .font(.system(size: 18, weight: .medium, design: .serif))
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                Text("– \(q.author)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ctx.accent)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mwRow()
            HStack(spacing: 8) {
                Button("Next Quote") { m.next(ctx) }
                Button(m.copied == ctx.item.id ? "Copied" : "Copy") { m.copy(ctx) }
                Spacer()
            }
        }
        .padding(14)
        .frame(width: 320)
        .onDisappear { m.reset(ctx.item.id) }
    }
}

// MARK: - 5. Time zones

enum MWZones {
    static let cities: [(name: String, tz: String)] = [
        ("Oslo", "Europe/Oslo"), ("London", "Europe/London"), ("Berlin", "Europe/Berlin"), ("Paris", "Europe/Paris"),
        ("Reykjavik", "Atlantic/Reykjavik"), ("Cape Town", "Africa/Johannesburg"), ("Dubai", "Asia/Dubai"),
        ("Mumbai", "Asia/Kolkata"), ("Singapore", "Asia/Singapore"), ("Hong Kong", "Asia/Hong_Kong"),
        ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"), ("Auckland", "Pacific/Auckland"),
        ("New York", "America/New_York"), ("Chicago", "America/Chicago"), ("Los Angeles", "America/Los_Angeles"),
        ("Mexico City", "America/Mexico_City"), ("São Paulo", "America/Sao_Paulo"),
    ]
    static let defaults = ["Europe/Oslo", "America/New_York", "Asia/Tokyo"]

    static func name(_ tz: String) -> String {
        cities.first { $0.tz == tz }?.name
            ?? (tz.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz)
    }

    /// Stored as "tzA|tzB|tzC" (2 or 3 entries).
    static func zones(_ ctx: WidgetContext) -> [String] {
        let parsed = (ctx.config["zones"] ?? "").split(separator: "|").map(String.init).filter { TimeZone(identifier: $0) != nil }
        let z = parsed.isEmpty ? defaults : parsed
        return Array(z.prefix(3))
    }

    static func store(_ z: [String], _ ctx: WidgetContext) {
        ctx.setConfig("zones", z.joined(separator: "|"))
    }
}

struct TimeZonesWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Group {
            if ctx.interactive {
                VisibleTimeline(.everyMinute) { tl in content(tl.date) }   // hours and minutes only
            } else {
                content(Date())
            }
        }
        .tile(width: ctx.size * 1.7, height: ctx.size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { openApp("/System/Applications/Clock.app") } }
    }

    private func content(_ now: Date) -> some View {
        let s = ctx.size
        let zones = MWZones.zones(ctx)
        let fontSize = zones.count <= 2 ? s * 0.22 : s * 0.175
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .autoupdatingCurrent
        return VStack(spacing: zones.count <= 2 ? s * 0.1 : s * 0.05) {
            ForEach(Array(zones.enumerated()), id: \.offset) { _, id in
                let tz = TimeZone(identifier: id) ?? .current
                let dayShift = dayOffset(now, tz: tz, local: local)
                HStack(spacing: s * 0.04) {
                    Text(MWZones.name(id))
                        .font(.system(size: fontSize * 0.85, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: s * 0.03)
                    if dayShift != 0 {
                        Text(dayShift > 0 ? "+1" : "−1")
                            .font(.system(size: fontSize * 0.55, weight: .bold, design: .rounded))
                            .foregroundStyle(ctx.accent)
                    }
                    Text(mwFormatter("HH:mm", tz: tz).string(from: now))
                        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, s * 0.14)
        .help(zones.map { "\(MWZones.name($0)): " + mwFormatter("EEE HH:mm", tz: TimeZone(identifier: $0) ?? .current).string(from: now) }.joined(separator: "\n"))
    }

    private func dayOffset(_ now: Date, tz: TimeZone, local: Calendar) -> Int {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let there = c.dateComponents([.year, .month, .day], from: now)
        let here = local.dateComponents([.year, .month, .day], from: now)
        let a = (there.year ?? 0) * 10000 + (there.month ?? 0) * 100 + (there.day ?? 0)
        let b = (here.year ?? 0) * 10000 + (here.month ?? 0) * 100 + (here.day ?? 0)
        return a == b ? 0 : (a > b ? 1 : -1)
    }
}

struct TimeZonesWidgetMenu: View {
    let ctx: WidgetContext

    var body: some View {
        let zones = MWZones.zones(ctx)
        ForEach(0..<zones.count, id: \.self) { slot in
            Menu("City \(slot + 1): \(MWZones.name(zones[slot]))") {
                ForEach(MWZones.cities, id: \.tz) { city in
                    Button {
                        var z = zones
                        z[slot] = city.tz
                        MWZones.store(z, ctx)
                    } label: {
                        if zones[slot] == city.tz {
                            Label(city.name, systemImage: "checkmark")
                        } else {
                            Text(city.name)
                        }
                    }
                }
            }
        }
        Menu("Number of Cities") {
            ForEach([2, 3], id: \.self) { n in
                Button {
                    var z = zones
                    if n < z.count {
                        z = Array(z.prefix(n))
                    } else {
                        while z.count < n {
                            z.append(MWZones.cities.first { c in !z.contains(c.tz) }?.tz ?? "UTC")
                        }
                    }
                    MWZones.store(z, ctx)
                } label: {
                    if zones.count == n {
                        Label("\(n) Cities", systemImage: "checkmark")
                    } else {
                        Text("\(n) Cities")
                    }
                }
            }
        }
        Button("Open Clock") { openApp("/System/Applications/Clock.app") }
    }
}

// MARK: - 6. Sun times

/// NOAA solar position formulas (https://gml.noaa.gov/grad/solcalc/calcdetails.html).
enum MWSun {
    enum Result: Equatable {
        case normal(rise: Date, set: Date)
        case polarDay      // sun never sets
        case polarNight    // sun never rises
    }

    static func julianDay(year: Int, month: Int, day: Int) -> Double {
        var y = Double(year), m = Double(month)
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + Double(day) + b - 1524.5
    }

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Equation of time (minutes) and solar declination (degrees) at Julian day `jd`.
    private static func sunParams(_ jd: Double) -> (eqTime: Double, decl: Double) {
        let t = (jd - 2451545.0) / 36525.0
        let l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(rad(2 * m)) * (0.019993 - 0.000101 * t) + sin(rad(3 * m)) * 0.000289
        let trueLong = l0 + c
        let omega = 125.04 - 1934.136 * t
        let lambda = trueLong - 0.00569 - 0.00478 * sin(rad(omega))
        let seconds = 21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))
        let e0 = 23 + (26 + seconds / 60) / 60
        let eps = e0 + 0.00256 * cos(rad(omega))
        let decl = deg(asin(sin(rad(eps)) * sin(rad(lambda))))
        var y = tan(rad(eps) / 2)
        y *= y
        let eq = y * sin(2 * rad(l0)) - 2 * e * sin(rad(m)) + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
            - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * e * e * sin(2 * rad(m))
        return (4 * deg(eq), decl)
    }

    /// Minutes after 00:00 UTC of the given date (may be negative or > 1440), or nil in polar conditions.
    private static func eventMinutes(rise: Bool, jd: Double, lat: Double, lon: Double) -> (minutes: Double?, cosHA: Double) {
        let p = sunParams(jd)
        let cosHA = cos(rad(90.833)) / (cos(rad(lat)) * cos(rad(p.decl))) - tan(rad(lat)) * tan(rad(p.decl))
        guard abs(cosHA) <= 1 else { return (nil, cosHA) }
        var ha = acos(cosHA)
        if !rise { ha = -ha }
        return (720 - 4 * (lon + deg(ha)) - p.eqTime, cosHA)
    }

    /// Sunrise and sunset on the local calendar date `year-month-day` for a place (longitude positive east).
    static func times(lat: Double, lon: Double, year: Int, month: Int, day: Int) -> Result {
        let jd = julianDay(year: year, month: month, day: day)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let midnight = utc.date(from: DateComponents(year: year, month: month, day: day)) else { return .polarNight }
        var out: [Double] = []
        for rise in [true, false] {
            let first = eventMinutes(rise: rise, jd: jd, lat: lat, lon: lon)
            guard let m1 = first.minutes else { return first.cosHA > 1 ? .polarNight : .polarDay }
            // Second pass at the event time, as in the NOAA spreadsheet.
            let second = eventMinutes(rise: rise, jd: jd + m1 / 1440, lat: lat, lon: lon)
            guard let m2 = second.minutes else { return second.cosHA > 1 ? .polarNight : .polarDay }
            out.append(m2)
        }
        return .normal(rise: midnight.addingTimeInterval(out[0] * 60), set: midnight.addingTimeInterval(out[1] * 60))
    }
}

struct MWSunPlace {
    let name: String
    let lat: Double
    let lon: Double
    let tz: TimeZone
}

final class MWSunModel: ObservableObject {
    static let shared = MWSunModel()
    @Published private(set) var places: [String: MWSunPlace] = [:]
    /// Cities the geocoder doesn't know.
    @Published private(set) var failed: Set<String> = []
    /// Cities that couldn't be looked up because the service wasn't reachable.
    @Published private(set) var offline: Set<String> = []
    private var inFlight: Set<String> = []
    private var retryAfter: [String: Date] = [:]

    func place(_ city: String) -> MWSunPlace? { places[city.lowercased()] ?? GeoCache.cached(city).map(Self.place) }

    func isLoading(_ city: String) -> Bool { inFlight.contains(city.lowercased()) }

    private static func place(_ p: GeoPlace) -> MWSunPlace {
        MWSunPlace(name: p.name, lat: p.lat, lon: p.lon, tz: p.timezone.flatMap { TimeZone(identifier: $0) } ?? .autoupdatingCurrent)
    }

    /// Geocodes with Open-Meteo (same service and cache as the Weather widget); a city is only ever looked up once.
    func load(_ city: String, force: Bool = false) {
        let key = city.lowercased()
        guard !inFlight.contains(key) else { return }
        if !force {
            if places[key] != nil || GeoCache.cached(city) != nil { return }
            if let t = retryAfter[key], t > Date() { return }
        }
        inFlight.insert(key)
        failed.remove(key)
        offline.remove(key)
        Task { @MainActor in
            defer { self.inFlight.remove(key) }
            do {
                let found = try await GeoCache.locate(city)
                self.places[key] = Self.place(found)
            } catch WidgetNet.Failure.notFound {
                self.failed.insert(key)
                self.retryAfter[key] = Date().addingTimeInterval(30 * 60)
            } catch {
                self.offline.insert(key)
                self.retryAfter[key] = Date().addingTimeInterval(5 * 60)
            }
        }
    }
}

struct SunTimesWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = MWSunModel.shared

    static let sampleOslo = MWSunPlace(name: "Oslo", lat: 59.9127, lon: 10.7461, tz: TimeZone(identifier: "Europe/Oslo") ?? .current)

    private var city: String { (ctx.config["city"] ?? "Oslo").trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let place: MWSunPlace? = ctx.interactive ? model.place(city) : Self.sampleOslo
        Group {
            if ctx.interactive {
                VisibleTimeline(.everyMinute) { tl in
                    content(model.place(city), tl.date).onAppear { model.load(city) }   // retries a failed lookup after 5 minutes
                }
            } else {
                content(place, Date())
            }
        }
        .tile(width: ctx.size * 1.5, height: ctx.size, enabled: ctx.tiles)
        .onAppear { if ctx.interactive { model.load(city) } }
        .onChange(of: city) { _, new in if ctx.interactive { model.load(new) } }
    }

    private func content(_ place: MWSunPlace?, _ now: Date) -> some View {
        let s = ctx.size
        let label = place?.name ?? city
        let result = place.map { Self.result($0, now: now) }
        return VStack(alignment: .leading, spacing: s * 0.045) {
            mwCaption(label, size: s)
            switch result {
            case .normal(let rise, let set):
                let nextIsRise = now < rise
                let nextIsSet = !nextIsRise && now < set
                row("sunrise.fill", rise, place!.tz, highlight: nextIsRise)
                row("sunset.fill", set, place!.tz, highlight: nextIsSet)
            case .polarDay:
                note("sun.max.fill", "Midnight Sun")
            case .polarNight:
                note("moon.stars.fill", "Polar Night")
            case nil:
                if model.failed.contains(city.lowercased()) {
                    note("exclamationmark.triangle", "City not found")
                } else if model.offline.contains(city.lowercased()) {
                    note("icloud.slash", "Offline")
                } else {
                    note("location", "Locating…")
                }
            }
        }
        .padding(.horizontal, s * 0.14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(helpText(place, result))
    }

    private func row(_ symbol: String, _ date: Date, _ tz: TimeZone, highlight: Bool) -> some View {
        let s = ctx.size
        return HStack(spacing: s * 0.07) {
            Image(systemName: symbol)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: s * 0.2))
                .frame(width: s * 0.26)
            Text(mwFormatter("HH:mm", tz: tz).string(from: date))
                .font(.system(size: s * 0.23, weight: highlight ? .bold : .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(highlight ? ctx.accent : Color.primary)
        }
        .lineLimit(1)
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        let s = ctx.size
        return VStack(alignment: .leading, spacing: s * 0.04) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: s * 0.24))
            Text(text).font(.system(size: s * 0.16, weight: .semibold)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    static func result(_ p: MWSunPlace, now: Date) -> MWSun.Result {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = p.tz
        let d = c.dateComponents([.year, .month, .day], from: now)
        return MWSun.times(lat: p.lat, lon: p.lon, year: d.year ?? 2000, month: d.month ?? 1, day: d.day ?? 1)
    }

    private func helpText(_ place: MWSunPlace?, _ result: MWSun.Result?) -> String {
        guard let place, case .normal(let rise, let set)? = result else { return "Sunrise and sunset in \(city)" }
        let len = Int(set.timeIntervalSince(rise))
        return "\(place.name): daylight \(len / 3600) h \(len % 3600 / 60) m"
    }
}

struct SunTimesWidgetMenu: View {
    let ctx: WidgetContext

    var body: some View {
        Button("Change City…") {
            DispatchQueue.main.async {
                let cur = ctx.config["city"] ?? "Oslo"
                guard let city = promptText("Which city?", message: "Sunrise and sunset are calculated for this city.", value: cur) else { return }
                ctx.setConfig("city", city)
                MWSunModel.shared.load(city)
            }
        }
        Button("Refresh") { MWSunModel.shared.load(ctx.config["city"] ?? "Oslo", force: true) }
    }
}
