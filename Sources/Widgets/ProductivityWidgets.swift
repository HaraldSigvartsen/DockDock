import AppKit
import EventKit
import SwiftUI

// Productivity widgets ("Productivity"): Reminders, Note, Bookmarks.
// No property-wrapper macros: state lives in ObservableObject singletons keyed by `ctx.item.id`.

// MARK: - Shared helpers

fileprivate let productivityRowShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

fileprivate extension View {
    /// Subtle filled row background used in the popovers (matches ClipboardPopover).
    func productivityRow(highlight: Bool = false) -> some View {
        background(productivityRowShape.fill(Color.primary.opacity(highlight ? 0.1 : 0.06)))
    }
}

/// Short lists hug their content; long lists scroll inside a fixed height (keeps popover sizing predictable).
fileprivate struct ProductivityList<Content: View>: View {
    let count: Int
    let maxRows: Int
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if count <= maxRows {
            VStack(spacing: 4, content: content)
        } else {
            ScrollView { VStack(spacing: 4, content: content) }
                .frame(height: height)
        }
    }
}

// MARK: - 1. Reminders (EventKit reminders)

final class RemindersWidgetModel: ObservableObject {
    static let shared = RemindersWidgetModel()

    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
        let hasTime: Bool
        let color: Color
        let list: String
    }

    @Published private(set) var status: EKAuthorizationStatus = .notDetermined
    @Published private(set) var items: [Item] = []
    @Published private(set) var completing: Set<String> = []
    @Published private(set) var defaultList: String?
    @Published private(set) var listCount = 1
    @Published var drafts: [UUID: String] = [:]
    @Published var error: String?

    var authorized: Bool { status == .fullAccess }

    /// Created lazily so gallery previews never touch EventKit.
    private lazy var store = EKEventStore()
    private var refs: [String: EKReminder] = [:]
    private var started = false
    private var observing = false
    private var timer: PresenceTimer?
    private var fetchToken: Any?

    private init() {}

    /// Starts polling (60 s while a dock shows) and reads the current authorization. Never prompts. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        // Once a minute, but only while a dock is showing (and once as it appears): nothing polls EventKit while hidden.
        timer = PresenceTimer(interval: 60, tolerance: 5) { [weak self] in self?.reload() }
        reload()
    }

    /// Shows the system prompt (only call from a user tap). `then` runs on the main thread if access was granted.
    func requestAccess(then: (() -> Void)? = nil) {
        start()
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToReminders { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.reload()
                if granted { then?() }
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func reload() {
        let s = EKEventStore.authorizationStatus(for: .reminder)
        if s != status { status = s }
        guard authorized else {
            if !items.isEmpty { items = [] }
            refs = [:]
            return
        }
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                self?.reload()
            }
        }
        defaultList = store.defaultCalendarForNewReminders()?.title
        listCount = store.calendars(for: .reminder).count
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        if let tok = fetchToken { store.cancelFetchRequest(tok) }
        fetchToken = store.fetchReminders(matching: pred) { [weak self] reminders in
            let list = reminders ?? []
            DispatchQueue.main.async { self?.apply(list) }
        }
    }

    private func apply(_ reminders: [EKReminder]) {
        fetchToken = nil
        var refs: [String: EKReminder] = [:]
        let mapped: [(Item, Date)] = reminders.compactMap { r in
            guard !r.isCompleted else { return nil }
            let id = r.calendarItemIdentifier
            refs[id] = r
            let comps = r.dueDateComponents
            let due = comps.flatMap { Calendar.current.date(from: $0) }
            let item = Item(id: id,
                            title: (r.title?.isEmpty == false ? r.title! : "Untitled"),
                            due: due,
                            hasTime: comps?.hour != nil,
                            color: r.calendar.map { Color(nsColor: $0.color) } ?? .accentColor,
                            list: r.calendar?.title ?? "")
            return (item, r.creationDate ?? .distantPast)
        }
        // Reminders with a due date first (soonest first), then the rest by creation date.
        items = mapped.sorted { a, b in
            switch (a.0.due, b.0.due) {
            case let (x?, y?): return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.1 < b.1
            }
        }.map(\.0)
        self.refs = refs
    }

    /// Fills the circle briefly, then marks the reminder completed.
    func complete(_ id: String) {
        guard let r = refs[id], !completing.contains(id) else { return }
        completing.insert(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            r.isCompleted = true
            do {
                try self.store.save(r, commit: true)
                withAnimation(.easeOut(duration: 0.2)) { self.items.removeAll { $0.id == id } }
                self.error = nil
            } catch {
                r.isCompleted = false
                self.error = "Couldn’t complete the reminder."
            }
            self.completing.remove(id)
        }
    }

    /// Adds a reminder (no due date) to the default list. Returns true on success.
    @discardableResult
    func add(_ raw: String) -> Bool {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, authorized else { return false }
        guard let cal = store.defaultCalendarForNewReminders() else {
            error = "No default list found in Reminders."
            return false
        }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = cal
        do {
            try store.save(r, commit: true)
            error = nil
            reload()
            return true
        } catch {
            self.error = "Couldn’t add the reminder."
            return false
        }
    }

    // MARK: Pure helpers

    static func isOverdue(_ i: Item, now: Date) -> Bool {
        guard let d = i.due else { return false }
        return i.hasTime ? d < now : d < Calendar.current.startOfDay(for: now)
    }

    static func isDueTodayOrEarlier(_ i: Item, now: Date) -> Bool {
        guard let d = i.due else { return false }
        let startOfTomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        return d < startOfTomorrow
    }

    static func dueText(_ i: Item, now: Date) -> String? {
        guard let d = i.due else { return nil }
        let cal = Calendar.current
        let time = i.hasTime ? " " + d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(appLocale)) : ""
        if cal.isDateInToday(d) { return "Today" + time }
        if cal.isDateInTomorrow(d) { return "Tomorrow" + time }
        if cal.isDateInYesterday(d) { return "Yesterday" + time }
        let f = DateFormatter()
        f.locale = appLocale
        f.setLocalizedDateFormatFromTemplate(cal.isDate(d, equalTo: now, toGranularity: .year) ? "d MMM" : "d MMM y")
        return f.string(from: d) + time
    }

    /// Static content for gallery previews (interactive == false).
    static var sample: [Item] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return [
            Item(id: "s1", title: "Pay electricity bill", due: cal.date(byAdding: .day, value: -1, to: today),
                 hasTime: false, color: .orange, list: "Home"),
            Item(id: "s2", title: "Send report to Kari", due: cal.date(byAdding: .hour, value: 23, to: today),
                 hasTime: true, color: .blue, list: "Work"),
            Item(id: "s3", title: "Buy birthday present", due: cal.date(byAdding: .day, value: 1, to: today),
                 hasTime: false, color: .purple, list: "Personal"),
            Item(id: "s4", title: "Book a haircut", due: nil, hasTime: false, color: .blue, list: "Work"),
        ]
    }
}

struct RemindersWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = RemindersWidgetModel.shared

    var body: some View {
        let size = ctx.size
        let authorized = ctx.interactive ? m.authorized : true
        let items = ctx.interactive ? m.items : RemindersWidgetModel.sample
        Group {
            if authorized {
                countView(items, size: size)
            } else {
                VStack(spacing: size * 0.05) {
                    Image(systemName: "checklist")
                        .font(.system(size: size * 0.26, weight: .medium))
                        .foregroundStyle(ctx.accent)
                    Text("Click to Grant Access")
                        .font(.system(size: size * 0.15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, size * 0.08)
            }
        }
        .tile(width: size * 1.4, height: size, enabled: ctx.tiles)
        .onAppear { if ctx.interactive { m.start() } }
        .onTapGesture {
            guard ctx.interactive else { return }
            m.start()
            if m.status == .notDetermined {
                m.requestAccess(then: ctx.openPopover)
            } else {
                ctx.openPopover()
            }
        }
        .help(authorized ? "Reminders" : "Click to grant access to Reminders")
    }

    private func countView(_ items: [RemindersWidgetModel.Item], size: CGFloat) -> some View {
        let now = Date()
        let soon = items.filter { RemindersWidgetModel.isDueTodayOrEarlier($0, now: now) }
        let overdue = soon.contains { RemindersWidgetModel.isOverdue($0, now: now) }
        let count = soon.isEmpty ? items.count : soon.count
        let label = !soon.isEmpty ? "today" : (items.isEmpty ? "all done" : "open")
        return VStack(spacing: size * 0.02) {
            HStack(spacing: size * 0.08) {
                Image(systemName: items.isEmpty ? "checkmark.circle" : "checklist")
                    .font(.system(size: size * 0.28, weight: .medium))
                    .foregroundStyle(ctx.accent)
                if !items.isEmpty {
                    Text("\(count)")
                        .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(overdue ? Color.red : Color.primary)
                }
            }
            Text(label)
                .font(.system(size: size * 0.16, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

struct RemindersWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = RemindersWidgetModel.shared

    var body: some View {
        Button("Open Reminders") { openApp("/System/Applications/Reminders.app") }
        if m.authorized {
            Button("Refresh") { m.reload() }
        } else if m.status == .notDetermined {
            Button("Grant Access to Reminders…") { m.requestAccess(then: ctx.openPopover) }
        } else {
            Button("Open Privacy Settings…") { m.openPrivacySettings() }
        }
    }
}

struct RemindersWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = RemindersWidgetModel.shared

    var body: some View {
        let authorized = ctx.interactive ? m.authorized : true
        let items = ctx.interactive ? m.items : RemindersWidgetModel.sample
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Reminders").font(.headline)
                if authorized && !items.isEmpty {
                    Text("\(items.count)").font(.headline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
            }
            if authorized {
                list(items)
                addRow
                if let e = m.error, ctx.interactive {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
            } else {
                accessView
            }
            Button("Open Reminders") {
                openApp("/System/Applications/Reminders.app")
                ctx.closePopover()
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            guard ctx.interactive else { return }
            m.start()
            m.reload()
        }
    }

    @ViewBuilder private func list(_ items: [RemindersWidgetModel.Item]) -> some View {
        if items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle").font(.system(size: 26)).foregroundStyle(ctx.accent)
                Text("All done!").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 80)
        } else {
            let now = Date()
            let showList = ctx.interactive ? m.listCount > 1 : true
            // The list is a plain stack, so a few thousand reminders would make the popover crawl: it shows the first 200
            // (soonest due first); the count in the header and on the tile still covers all of them.
            ProductivityList(count: items.count, maxRows: 6, height: 300) {
                ForEach(Array(items.prefix(200))) { item in
                    row(item, now: now, showList: showList)
                }
            }
        }
    }

    private func row(_ item: RemindersWidgetModel.Item, now: Date, showList: Bool) -> some View {
        let done = m.completing.contains(item.id)
        let overdue = RemindersWidgetModel.isOverdue(item, now: now)
        let due = RemindersWidgetModel.dueText(item, now: now)
        return HStack(alignment: .top, spacing: 9) {
            Button {
                if ctx.interactive { m.complete(item.id) }
            } label: {
                ZStack {
                    Circle().strokeBorder(item.color, lineWidth: 1.5)
                    if done { Circle().fill(item.color).padding(3.5) }
                }
                .frame(width: 17, height: 17)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Mark as Completed")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13))
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .strikethrough(done)
                    .lineLimit(2)
                if due != nil || showList {
                    HStack(spacing: 4) {
                        if let due {
                            Text(due).foregroundStyle(overdue ? Color.red : Color.secondary)
                        }
                        if due != nil && showList { Text("·").foregroundStyle(.tertiary) }
                        if showList {
                            Circle().fill(item.color).frame(width: 6, height: 6)
                            Text(item.list).foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .productivityRow()
        .opacity(done ? 0.6 : 1)
    }

    private var addRow: some View {
        let id = ctx.item.id
        let text = Binding<String>(get: { m.drafts[id] ?? "" }, set: { m.drafts[id] = $0 })
        let placeholder = m.defaultList.map { "New reminder in “\($0)”" } ?? "New Reminder"
        let submit = {
            guard ctx.interactive else { return }
            if m.add(m.drafts[id] ?? "") { m.drafts[id] = "" }
        }
        return HStack(spacing: 6) {
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Button("Add", action: submit)
                .disabled((m.drafts[id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var accessView: some View {
        VStack(spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 28)).foregroundStyle(ctx.accent)
            if m.status == .notDetermined {
                Text("DockDock needs access to Reminders to show and complete your tasks.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Grant Access") { m.requestAccess() }
            } else {
                Text("DockDock doesn’t have full access to Reminders. Turn it on under Privacy & Security → Reminders.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Open Settings") { m.openPrivacySettings() }
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

// MARK: - 2. Note (quick note, autosaved to Application Support/DockDock/notes/<id>.txt)

final class NotesWidgetModel: ObservableObject {
    static let shared = NotesWidgetModel()
    static let sample = "Shopping list\nMilk, bread and coffee\nCall the dentist before Friday"

    /// Loaded note texts; read lazily from disk (not published so loading inside `body` is safe).
    private var texts: [UUID: String] = [:]
    /// Text removed by "Clear", kept so it can be restored with "Undo" until the user types again.
    private var undo: [UUID: String] = [:]
    private var pending: [UUID: DispatchWorkItem] = [:]
    private let io = DispatchQueue(label: "dockdock.notes.io", qos: .utility)
    @Published private(set) var copied: UUID?

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flushAll()
            self?.io.sync {}
        }
    }

    /// Notes live next to the config: Application Support/DockDock/notes (or the test folder from
    /// DOCKDOCK_SUPPORT_DIR / HAVN_SUPPORT_DIR). `Store.supportDir` moves old Havn notes over once.
    static var folder: URL { Store.supportDir.appendingPathComponent("notes", isDirectory: true) }

    static func fileURL(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".txt") }

    func text(_ id: UUID) -> String {
        if let t = texts[id] { return t }
        let t = (try? String(contentsOf: Self.fileURL(id), encoding: .utf8)) ?? ""
        texts[id] = t
        return t
    }

    func set(_ id: UUID, _ t: String) {
        guard text(id) != t else { return }
        objectWillChange.send()
        texts[id] = t
        if !t.isEmpty { undo[id] = nil }
        scheduleSave(id)
    }

    func canUndo(_ id: UUID) -> Bool { undo[id] != nil && text(id).isEmpty }

    func clear(_ id: UUID) {
        let old = text(id)
        guard !old.isEmpty else { return }
        set(id, "")
        undo[id] = old
    }

    func restore(_ id: UUID) {
        guard let old = undo[id] else { return }
        set(id, old)
        undo[id] = nil
    }

    func copy(_ id: UUID) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text(id), forType: .string)
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            if self?.copied == id { self?.copied = nil }
        }
    }

    /// Writes any pending change for this note right away (e.g. when the popover closes).
    func flush(_ id: UUID) {
        guard let w = pending.removeValue(forKey: id) else { return }
        w.cancel()
        write(id)
    }

    func flushAll() { Array(pending.keys).forEach(flush) }

    /// Deletes the note file (call when the widget is removed from the dock).
    func delete(_ id: UUID) {
        pending.removeValue(forKey: id)?.cancel()
        texts[id] = nil
        undo[id] = nil
        let url = Self.fileURL(id)
        io.async { try? FileManager.default.removeItem(at: url) }
    }

    private func scheduleSave(_ id: UUID) {
        pending[id]?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.pending[id] = nil
            self?.write(id)
        }
        pending[id] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    private func write(_ id: UUID) {
        let t = texts[id] ?? ""
        let url = Self.fileURL(id)
        io.async {
            let fm = FileManager.default
            if t.isEmpty {
                try? fm.removeItem(at: url)
            } else {
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? t.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    static func firstLine(_ t: String) -> String? {
        t.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }
}

struct NotesWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NotesWidgetModel.shared

    var body: some View {
        let size = ctx.size
        let text = ctx.interactive ? m.text(ctx.item.id) : NotesWidgetModel.sample
        let line = NotesWidgetModel.firstLine(text)
        HStack(spacing: size * 0.1) {
            Image(systemName: line == nil ? "square.and.pencil" : "note.text")
                .font(.system(size: size * 0.3, weight: .medium))
                .foregroundStyle(ctx.accent)
            Text(line ?? "New Note")
                .font(.system(size: size * 0.18, weight: line == nil ? .medium : .semibold, design: .rounded))
                .foregroundStyle(line == nil ? Color.secondary : Color.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 0.14)
        .tile(width: size * 1.8, height: size, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(line ?? "New Note")
    }
}

struct NotesWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NotesWidgetModel.shared

    var body: some View {
        Button("Edit Note…") { ctx.openPopover() }
        Button("Copy Note") { m.copy(ctx.item.id) }
            .disabled(m.text(ctx.item.id).isEmpty)
    }
}

struct NotesWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NotesWidgetModel.shared

    var body: some View {
        let id = ctx.item.id
        let current = ctx.interactive ? m.text(id) : NotesWidgetModel.sample
        let binding = Binding<String>(get: { ctx.interactive ? m.text(id) : NotesWidgetModel.sample },
                                      set: { if ctx.interactive { m.set(id, $0) } })
        let words = current.split { $0.isWhitespace || $0.isNewline }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Note").font(.headline)
                Spacer()
                Text(words == 1 ? "1 word" : "\(words) words")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            TextEditor(text: binding)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(width: 300, height: 220)
                .background(productivityRowShape.fill(Color.primary.opacity(0.05)))
                .overlay(productivityRowShape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                .overlay(alignment: .topLeading) {
                    if current.isEmpty {
                        Text("Write a note…")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 11)
                            .padding(.top, 6)
                            .allowsHitTesting(false)
                    }
                }
            HStack(spacing: 8) {
                Text("Saved automatically").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(m.copied == id ? "Copied" : "Copy") { if ctx.interactive { m.copy(id) } }
                    .disabled(current.isEmpty)
                if ctx.interactive && m.canUndo(id) {
                    Button("Undo") { m.restore(id) }
                } else {
                    Button("Clear") { if ctx.interactive { m.clear(id) } }
                        .disabled(current.isEmpty)
                }
            }
        }
        .padding(14)
        .onDisappear { if ctx.interactive { m.flush(id) } }
    }
}

// MARK: - 3. Bookmarks (link launcher, stored as JSON in ctx.config["links"])

final class BookmarksWidgetModel: ObservableObject {
    static let shared = BookmarksWidgetModel()

    struct Link: Codable, Identifiable, Hashable {
        var id: UUID
        var title: String
        var url: String

        init(id: UUID = UUID(), title: String, url: String) {
            self.id = id
            self.title = title
            self.url = url
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            url = try c.decode(String.self, forKey: .url)
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        }

        var host: String {
            guard let h = URL(string: url)?.host else { return url }
            return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        }

        var displayTitle: String { title.isEmpty ? host : title }
    }

    /// Session cache per widget instance (source of truth after first read; `ctx.config` may be a stale snapshot).
    private var cache: [UUID: [Link]] = [:]
    @Published var hovered: UUID?
    @Published var showAdd: Set<UUID> = []
    @Published var titleDraft: [UUID: String] = [:]
    @Published var urlDraft: [UUID: String] = [:]
    @Published var error: [UUID: String] = [:]

    private init() {}

    func links(_ ctx: WidgetContext) -> [Link] {
        guard ctx.interactive else {
            let l = Self.decode(ctx.config["links"])
            return l.isEmpty ? Self.sample : l
        }
        if let l = cache[ctx.item.id] { return l }
        let l = Self.decode(ctx.config["links"])
        cache[ctx.item.id] = l
        return l
    }

    func open(_ link: Link) {
        if let u = URL(string: link.url) { NSWorkspace.shared.open(u) }
    }

    /// Validates the drafts and appends a link. Returns true on success.
    @discardableResult
    func add(_ ctx: WidgetContext) -> Bool {
        let id = ctx.item.id
        guard ctx.interactive else { return false }
        guard let url = Self.normalize(urlDraft[id] ?? "") else {
            error[id] = "Invalid address"
            return false
        }
        let title = (titleDraft[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var l = links(ctx)
        l.append(Link(title: title, url: url.absoluteString))
        save(l, ctx)
        titleDraft[id] = nil
        urlDraft[id] = nil
        error[id] = nil
        showAdd.remove(id)
        return true
    }

    func remove(_ link: Link, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        save(links(ctx).filter { $0.id != link.id }, ctx)
        if hovered == link.id { hovered = nil }
    }

    func toggleAdd(_ id: UUID) {
        if showAdd.contains(id) { showAdd.remove(id) } else { showAdd.insert(id) }
        error[id] = nil
    }

    private func save(_ l: [Link], _ ctx: WidgetContext) {
        objectWillChange.send()
        cache[ctx.item.id] = l
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let json = l.isEmpty ? nil : (try? enc.encode(l)).flatMap { String(data: $0, encoding: .utf8) }
        ctx.setConfig("links", json)
    }

    static func decode(_ json: String?) -> [Link] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([Link].self, from: data)) ?? []
    }

    static func encode(_ links: [Link]) -> String {
        (try? JSONEncoder().encode(links)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// Trims, prefixes `https://` when no scheme is given, and checks that web links have a plausible host.
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(where: { $0.isWhitespace }) else { return nil }
        let lower = s.lowercased()
        if !lower.contains("://") && !lower.hasPrefix("mailto:") { s = "https://" + s }
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), !scheme.isEmpty else { return nil }
        if scheme == "javascript" { return nil }
        if scheme == "http" || scheme == "https" {
            guard let host = u.host, !host.isEmpty, host.contains(".") || host == "localhost",
                  !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        }
        return u
    }

    static func letter(_ link: Link) -> String {
        String(link.displayTitle.first(where: { $0.isLetter || $0.isNumber }) ?? "?").uppercased()
    }

    static func color(_ link: Link) -> Color {
        let palette: [Color] = [.blue, .purple, .pink, .red, .orange, .green, .teal, .indigo, .mint, .cyan]
        // Stable (non-randomised) string hash so a site keeps its colour across launches.
        let h = link.host.unicodeScalars.reduce(UInt32(2166136261)) { ($0 ^ $1.value) &* 16777619 }
        return palette[Int(h % UInt32(palette.count))]
    }

    static let sample: [Link] = [
        Link(title: "BBC", url: "https://www.bbc.com"),
        Link(title: "Wikipedia", url: "https://www.wikipedia.org"),
        Link(title: "GitHub", url: "https://github.com"),
    ]
}

struct BookmarksWidget: View {
    let ctx: WidgetContext

    var body: some View {
        Image(systemName: "bookmark.fill")
            .font(.system(size: ctx.size * 0.36, weight: .medium))
            .foregroundStyle(ctx.accent)
            .tile(width: ctx.size, height: ctx.size, enabled: ctx.tiles)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("Bookmarks")
    }
}

struct BookmarksWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = BookmarksWidgetModel.shared

    var body: some View {
        let links = m.links(ctx)
        ForEach(links) { l in
            Button(l.displayTitle) { m.open(l) }
        }
        if !links.isEmpty { Divider() }
        Button(links.isEmpty ? "Add Bookmark…" : "Edit Bookmarks…") { ctx.openPopover() }
    }
}

struct BookmarksWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = BookmarksWidgetModel.shared

    var body: some View {
        let id = ctx.item.id
        let links = m.links(ctx)
        let adding = m.showAdd.contains(id) || links.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bookmarks").font(.headline)
                Spacer()
                if !links.isEmpty {
                    Button { m.toggleAdd(id) } label: {
                        Image(systemName: m.showAdd.contains(id) ? "xmark.circle.fill" : "plus.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(m.showAdd.contains(id) ? Color.secondary : ctx.accent)
                    }
                    .buttonStyle(.plain)
                    .help(m.showAdd.contains(id) ? "Cancel" : "Add Bookmark")
                }
            }
            if links.isEmpty {
                Text("No bookmarks yet. Add a link below.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ProductivityList(count: links.count, maxRows: 8, height: 330) {
                    ForEach(links) { link in row(link) }
                }
            }
            if adding { addForm }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func row(_ link: BookmarksWidgetModel.Link) -> some View {
        let hovered = m.hovered == link.id
        return HStack(spacing: 6) {
            Button {
                guard ctx.interactive else { return }
                m.open(link)
                ctx.closePopover()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(BookmarksWidgetModel.color(link).gradient)
                        Text(BookmarksWidgetModel.letter(link))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(link.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(link.host).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(link.url)
            if hovered {
                Button { m.remove(link, ctx) } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white, .red)
                }
                .buttonStyle(.plain)
                .help("Remove Bookmark")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .productivityRow(highlight: hovered)
        .onHover { inside in
            guard ctx.interactive else { return }
            if inside { m.hovered = link.id } else if m.hovered == link.id { m.hovered = nil }
        }
    }

    private var addForm: some View {
        let id = ctx.item.id
        let title = Binding<String>(get: { m.titleDraft[id] ?? "" }, set: { m.titleDraft[id] = $0 })
        let url = Binding<String>(get: { m.urlDraft[id] ?? "" },
                                  set: { m.urlDraft[id] = $0; if m.error[id] != nil { m.error[id] = nil } })
        let submit = { _ = m.add(ctx) }
        let empty = (m.urlDraft[id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            TextField("Title (optional)", text: title)
                .onSubmit(submit)
            TextField("Address, e.g. apple.com", text: url)
                .onSubmit(submit)
            HStack {
                if let e = m.error[id] {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
                Spacer()
                Button("Add", action: submit).disabled(empty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(10)
        .background(productivityRowShape.fill(Color.primary.opacity(0.04)))
    }
}
