import AppKit
import CoreAudio
import SwiftUI

// App widgets, part 2: App Time (where today went), App Memory (which app is eating the RAM), Dev Ports (what listens
// on this Mac) and On Air (the microphone is in use). Registered in AppWidgets.swift. No network, no new permission.

// MARK: - App Time

enum AWAppTime {
    /// One day of use: seconds in front per app (by bundle id), app switches and launches.
    struct Day: Codable, Equatable {
        var day: String
        var seconds: [String: Double] = [:]
        var switches = 0
        var launches = 0
    }

    /// No keyboard or mouse for this long: the Mac is on, but nobody is using the app in front.
    static let idleAfter: Double = 120

    /// How much of a stretch in front counts. Idle time at the end of it (nobody at the Mac) is taken off; a stretch
    /// over 12 hours is a clock jump or a sleep we missed and is capped.
    static func credit(elapsed: Double, idle: Double) -> Double {
        guard elapsed > 0 else { return 0 }
        let e = min(elapsed, 12 * 3600)
        return idle > idleAfter ? max(0, e - idle) : e
    }

    static func dayKey(_ d: Date, calendar: Calendar = appCalendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func total(_ d: Day) -> Double { d.seconds.values.reduce(0, +) }

    /// The apps with the most time, longest first (ties by name so the order doesn't flicker).
    static func top(_ d: Day, count: Int) -> [(id: String, seconds: Double)] {
        d.seconds.filter { $0.value >= 1 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(count).map { ($0.key, $0.value) }
    }

    /// Big text for the tile: "42" "min", or "4:12" "h".
    static func short(_ seconds: Double) -> (value: String, unit: String) {
        let m = Int(max(0, seconds) / 60)
        return m < 60 ? ("\(m)", "min") : ("\(m / 60):" + String(format: "%02d", m % 60), "h")
    }

    /// "1 h 05 min", "42 min", "under a minute".
    static func long(_ seconds: Double) -> String {
        let m = Int(max(0, seconds) / 60)
        if m < 1 { return "under a minute" }
        return m < 60 ? "\(m) min" : "\(m / 60) h " + String(format: "%02d", m % 60) + " min"
    }

    /// Keeps the last `keep` days (a week is what the popover shows).
    static func prune(_ days: [String: Day], keep: Int, today: Date, calendar: Calendar = appCalendar) -> [String: Day] {
        let keys = Set((0..<keep).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { dayKey($0, calendar: calendar) })
        return days.filter { keys.contains($0.key) }
    }

    /// Apps that are not "using the Mac": DockDock's own windows and the lock screen.
    static var ignored: Set<String> {
        ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", Bundle.main.bundleIdentifier ?? "com.haraldsigvartsen.dockdock"]
    }

    static func sample() -> Day {
        Day(day: "sample", seconds: ["com.apple.Safari": 5400, "com.apple.mail": 3100, "com.apple.Notes": 1500, "com.apple.finder": 600, "com.apple.Terminal": 300],
            switches: 212, launches: 6)
    }
}

/// Counts the time each app is in front, kept in `app-time.json` next to the dock's config, a week back. Event driven:
/// nothing ticks; it only reads the clock when the front app changes, the Mac sleeps or locks, or a tile asks.
final class AWAppTimeModel: ObservableObject {
    static let shared = AWAppTimeModel(file: Store.supportDir.appendingPathComponent("app-time.json"))
    /// Bumped when the data a tile shows has changed.
    @Published private(set) var stamp = 0
    private(set) var days: [String: AWAppTime.Day] = [:]
    private(set) var front: String?
    private var since = Date()
    private var users = 0
    private var tokens: [NSObjectProtocol] = []
    private var lastSave = Date.distantPast
    private var dirty = false
    private var paths: [String: String] = [:]
    let file: URL

    init(file: URL) { self.file = file }

    // MARK: Pure-ish core (tests call these with their own clock and idle time)

    func activate(_ id: String?, now: Date, idle: Double) {
        settle(now: now, idle: idle)
        let ignored = AWAppTime.ignored
        let next = id.flatMap { ignored.contains($0) ? nil : $0 }
        if next != nil && next != front { bump(now) { $0.switches += 1 } }
        front = next
        since = now
        stamp += 1
    }

    func launched(now: Date) { bump(now) { $0.launches += 1 }; stamp += 1 }

    /// Adds the open stretch to the front app and starts a new one.
    func settle(now: Date, idle: Double) {
        defer { since = now }
        guard let front else { return }
        let sinceMidnight = now.timeIntervalSince(appCalendar.startOfDay(for: now))
        let secs = min(AWAppTime.credit(elapsed: now.timeIntervalSince(since), idle: idle), max(0, sinceMidnight))
        guard secs > 0 else { return }
        bump(now) { $0.seconds[front, default: 0] += secs }
    }

    /// Pause: the Mac sleeps or locks.
    func pause(now: Date, idle: Double) { settle(now: now, idle: idle); front = nil; stamp += 1 }

    /// Today including the stretch in progress (no idle taken off: this is only for drawing).
    func today(now: Date = Date()) -> AWAppTime.Day {
        var d = days[AWAppTime.dayKey(now)] ?? AWAppTime.Day(day: AWAppTime.dayKey(now))
        if let front {
            let sinceMidnight = now.timeIntervalSince(appCalendar.startOfDay(for: now))
            d.seconds[front, default: 0] += min(AWAppTime.credit(elapsed: now.timeIntervalSince(since), idle: 0), max(0, sinceMidnight))
        }
        return d
    }

    func resetToday(now: Date = Date()) {
        days[AWAppTime.dayKey(now)] = nil
        dirty = true
        save(now: now)
        stamp += 1
    }

    private func bump(_ now: Date, _ change: (inout AWAppTime.Day) -> Void) {
        let k = AWAppTime.dayKey(now)
        var d = days[k] ?? AWAppTime.Day(day: k)
        change(&d)
        days[k] = d
        dirty = true
    }

    // MARK: Storage

    func load() {
        guard let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([AWAppTime.Day].self, from: data) else { return }
        days = Dictionary(list.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func save(now: Date = Date(), force: Bool = true) {
        guard dirty, force || now.timeIntervalSince(lastSave) > 30 else { return }
        days = AWAppTime.prune(days, keep: 7, today: now)
        let list = days.values.sorted { $0.day < $1.day }
        if let data = try? JSONEncoder().encode(list) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        dirty = false
        lastSave = now
    }

    // MARK: Following the front app (only while a tile exists)

    private static func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    func acquire() {
        users += 1
        guard users == 1 else { return }
        load()
        let nc = NSWorkspace.shared.notificationCenter
        front = nil
        let now = Date()
        activate(NSWorkspace.shared.frontmostApplication?.bundleIdentifier, now: now, idle: 0)
        func note(_ name: Notification.Name, _ f: @escaping (Notification) -> Void) { tokens.append(nc.addObserver(forName: name, object: nil, queue: .main, using: f)) }
        note(NSWorkspace.didActivateApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier, let url = app?.bundleURL { self?.paths[id] = url.standardizedFileURL.path }
            self?.activate(app?.bundleIdentifier, now: Date(), idle: Self.idleSeconds())
            self?.save(force: false)
        }
        note(NSWorkspace.didLaunchApplicationNotification) { [weak self] n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.activationPolicy == .regular { self?.launched(now: Date()) }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            note(name) { [weak self] _ in self?.pause(now: Date(), idle: 0); self?.save() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            note(name) { [weak self] _ in self?.activate(NSWorkspace.shared.frontmostApplication?.bundleIdentifier, now: Date(), idle: 0) }
        }
        tokens.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.settle(now: Date(), idle: Self.idleSeconds()); self?.save()
        })
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        settle(now: Date(), idle: Self.idleSeconds())
        save()
        front = nil
        let nc = NSWorkspace.shared.notificationCenter
        for t in tokens { nc.removeObserver(t); NotificationCenter.default.removeObserver(t) }
        tokens = []
    }

    // MARK: Names and icons

    func path(_ id: String) -> String? {
        if let p = paths[id] { return p }
        let p = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.standardizedFileURL.path
        if let p { paths[id] = p }
        return p
    }
    func name(_ id: String) -> String { path(id).map(AWApps.name) ?? id.split(separator: ".").last.map(String.init) ?? id }
}

struct AppTimeWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWAppTimeModel.shared

    var body: some View {
        if ctx.interactive {
            VisibleTimeline(.everyMinute) { t in
                let _ = model.stamp
                AppTimeContent(ctx: ctx, day: model.today(now: t.date), model: model)
            }
            .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        } else {
            AppTimeContent(ctx: ctx, day: AWAppTime.sample(), model: model)
        }
    }
}

private struct AppTimeContent: View {
    let ctx: WidgetContext
    let day: AWAppTime.Day
    let model: AWAppTimeModel

    var body: some View {
        let s = ctx.size
        let total = AWAppTime.total(day)
        let top = AWAppTime.top(day, count: 1).first
        let t = AWAppTime.short(total)
        let share = top.map { total > 0 ? $0.seconds / total : 0 } ?? 0
        HStack(spacing: s * 0.1) {
            ZStack {
                WMRing(fraction: share, color: ctx.accent, lineWidth: s * 0.06, glow: false)
                if let top, let p = model.path(top.id) {
                    Image(nsImage: IconCache.icon(forPath: p)).resizable().interpolation(.high).frame(width: s * 0.36, height: s * 0.36)
                } else {
                    Image(systemName: "hourglass").font(.system(size: s * 0.26)).foregroundStyle(.secondary)
                }
            }
            .frame(width: s * 0.6, height: s * 0.6)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: s * 0.03) {
                    Text(t.value).font(.system(size: s * 0.31, weight: .bold, design: .rounded)).monospacedDigit().wmRoll(t.value)
                    Text(t.unit).font(.system(size: s * 0.14, weight: .semibold)).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                mwCaption("Today", size: s)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, s * 0.1).padding(.trailing, s * 0.06)
        .tile(width: s * 1.7, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time in apps today: \(AWAppTime.long(total))" + (top.map { ", most in \(model.name($0.id))" } ?? ""))
    }
}

struct AppTimeWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Reset Today") { AWAppTimeModel.shared.resetToday() }
        Button("Show Time Log in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AWAppTimeModel.shared.file]) }
    }
}

struct AppTimeWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWAppTimeModel.shared
    var body: some View {
        let live = ctx.interactive
        let now = Date()
        let day = live ? model.today(now: now) : AWAppTime.sample()
        let total = AWAppTime.total(day)
        let rows = AWAppTime.top(day, count: 6)
        let peak = max(1, rows.first?.seconds ?? 1)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Time in apps", symbol: "hourglass")
            nwRow("Today", AWAppTime.long(total))
            ForEach(rows, id: \.id) { r in
                HStack(spacing: 8) {
                    if let p = model.path(r.id) {
                        Image(nsImage: IconCache.icon(forPath: p)).resizable().frame(width: 18, height: 18)
                    }
                    Text(model.name(r.id))
                        .font(.system(size: 12)).lineLimit(1).frame(width: 78, alignment: .leading)
                    nwBar(r.seconds / peak, color: ctx.accent)
                    Text(AWAppTime.short(r.seconds).value + " " + AWAppTime.short(r.seconds).unit)
                        .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                }
            }
            if rows.isEmpty { Text("Nothing yet today.").font(.system(size: 12)).foregroundStyle(.secondary) }
            Divider()
            nwRow("Switches between apps", "\(day.switches)")
            nwRow("Apps opened", "\(day.launches)")
            Text("Kept on this Mac for a week, never sent anywhere. Time when you are away from the keyboard is left out.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .nwPopover(width: 280)
    }
}

// MARK: - App Memory

enum AWMemory {
    struct App: Equatable, Identifiable {
        let path: String
        let bytes: Int64
        var id: String { path }
        var name: String { AWApps.name(path) }
    }

    /// The app bundle a command path belongs to: everything up to the first ".app" (so Chrome's helpers count for Chrome).
    static func bundlePath(inCommand cmd: String) -> String? {
        guard cmd.hasPrefix("/") else { return nil }
        if let r = cmd.range(of: ".app/") { return String(cmd[..<r.lowerBound]) + ".app" }
        return cmd.hasSuffix(".app") ? cmd : nil
    }

    /// `ps -axo rss=,comm=` summed per app (resident memory in kB), biggest first. `include` keeps only the apps asked about.
    static func parse(_ out: String, include: (String) -> Bool = { _ in true }) -> [App] {
        var sums: [String: Int64] = [:]
        for line in out.split(separator: "\n") {
            let t = line.drop(while: { $0 == " " })
            guard let sp = t.firstIndex(of: " "), let kb = Int64(t[..<sp]), kb > 0 else { continue }
            let cmd = t[t.index(after: sp)...].trimmingCharacters(in: .whitespaces)
            guard let p = bundlePath(inCommand: cmd), include(p) else { continue }
            sums[p, default: 0] += kb * 1024
        }
        return sums.map { App(path: $0.key, bytes: $0.value) }.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path }
    }

    /// Orange when one app holds a quarter of the RAM, red at 40 %.
    static func tint(_ bytes: Int64, of ram: UInt64, base: Color) -> Color {
        guard ram > 0 else { return base }
        let f = Double(bytes) / Double(ram)
        return f >= 0.4 ? .red : (f >= 0.25 ? .orange : base)
    }

    static func sample() -> [App] {
        [App(path: "/System/Applications/Messages.app", bytes: 3_400_000_000), App(path: "/System/Applications/Mail.app", bytes: 1_100_000_000),
         App(path: "/System/Applications/Notes.app", bytes: 420_000_000)]
    }
}

final class AWMemoryModel: ObservableObject {
    static let shared = AWMemoryModel()
    @Published private(set) var apps: [AWMemory.App] = []
    @Published private(set) var loaded = false
    private var sampler: NWSampler?
    private var busy = false

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 15, tick: { [weak self] in self?.refresh() }, onStop: {}) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    func refresh() {
        guard !busy else { return }
        busy = true
        let running = Set(RunningApps.shared.apps.compactMap { $0.bundleURL?.standardizedFileURL.path })
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = mwRunProcess("/bin/ps", ["-axo", "rss=,comm="])
            let parsed = r.status == 0 ? AWMemory.parse(r.out) { running.contains($0) } : []
            DispatchQueue.main.async {
                self?.busy = false
                guard r.status == 0 else { return }
                self?.apps = parsed
                self?.loaded = true
            }
        }
    }
}

struct AppMemoryWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWMemoryModel.shared
    var body: some View {
        let apps = ctx.interactive ? Array(model.apps.prefix(3)) : AWMemory.sample()
        let ram = ProcessInfo.processInfo.physicalMemory
        let s = ctx.size
        let peak = Double(max(1, apps.first?.bytes ?? 1))
        VStack(spacing: s * 0.05) {
            if apps.isEmpty {
                Image(systemName: "memorychip").font(.system(size: s * 0.3)).foregroundStyle(.secondary)
                mwCaption(model.loaded ? "No apps" : "Reading", size: s)
            }
            ForEach(apps) { a in
                HStack(spacing: s * 0.06) {
                    Image(nsImage: IconCache.icon(forPath: a.path)).resizable().interpolation(.high).frame(width: s * 0.22, height: s * 0.22)
                    nwBar(Double(a.bytes) / peak, color: AWMemory.tint(a.bytes, of: ram, base: ctx.accent), height: max(3, s * 0.06))
                    Text(NW.bytes(a.bytes)).font(.system(size: s * 0.13, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: s * 0.6, alignment: .trailing)
                        .wmRoll(NW.bytes(a.bytes))
                }
            }
        }
        .padding(.horizontal, s * 0.1)
        .tile(width: s * 1.7, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App memory: " + apps.map { "\($0.name) \(NW.bytes($0.bytes))" }.joined(separator: ", "))
    }
}

struct AppMemoryWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Refresh") { AWMemoryModel.shared.refresh() }
        Button("Open Activity Monitor") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
    }
}

struct AppMemoryWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWMemoryModel.shared
    var body: some View {
        let apps = ctx.interactive ? Array(model.apps.prefix(8)) : AWMemory.sample()
        let ram = ProcessInfo.processInfo.physicalMemory
        let used = (ctx.interactive ? model.apps : apps).reduce(Int64(0)) { $0 + $1.bytes }
        VStack(alignment: .leading, spacing: 6) {
            nwPopoverHeader("Memory by app", symbol: "memorychip", refresh: ctx.interactive ? { model.refresh() } : nil)
            nwRow("Open apps", "\(NW.bytes(used)) of \(NW.bytes(Int64(ram)))")
            ForEach(apps) { a in
                HStack(spacing: 8) {
                    Image(nsImage: IconCache.icon(forPath: a.path)).resizable().frame(width: 20, height: 20)
                    Text(a.name).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(NW.bytes(a.bytes)).font(.system(size: 12)).monospacedDigit().foregroundStyle(AWMemory.tint(a.bytes, of: ram, base: .secondary))
                    Button("Quit") { RunningApps.shared.app(forPath: a.path)?.terminate() }
                        .buttonStyle(.borderless).font(.system(size: 11)).foregroundStyle(.secondary)
                        .help("Ask \(a.name) to quit")
                        .opacity(ctx.interactive ? 1 : 0)
                }
            }
            Text("Resident memory, helper processes included. Shared memory is counted in each app, so the sum can be a little high.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .nwPopover(width: 300)
    }
}

// MARK: - Dev Ports

enum AWPorts {
    struct Listener: Equatable, Identifiable {
        let port: Int
        let process: String
        let pid: Int
        /// Reachable only from this Mac (127.0.0.1, ::1); otherwise anything on the network can connect.
        let localOnly: Bool
        var id: String { "\(pid):\(port)" }
    }

    /// Background daemons that listen on high ports and are not what a developer is looking for.
    static let hidden: Set<String> = ["rapportd", "sharingd", "identityservicesd", "remoted", "ControlCenter", "WiFiAgent", "AirPlayXPCHelper",
                                      "controlcenter", "mDNSResponder", "launchd", "netbiosd", "screensharingd", "ARDAgent", "cupsd", "apsd"]

    /// `lsof -F pcn` output: p<pid>, c<command>, n<address> lines.
    static func parse(_ out: String) -> [Listener] {
        var pid = 0, cmd = ""
        var seen = Set<String>()
        var list: [Listener] = []
        for line in out.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let rest = line.dropFirst()
            switch tag {
            case "p": pid = Int(rest) ?? 0
            case "c": cmd = String(rest)
            case "n":
                guard let colon = rest.lastIndex(of: ":"), let port = Int(rest[rest.index(after: colon)...]), (1...65535).contains(port) else { continue }
                let host = String(rest[..<colon])
                let l = Listener(port: port, process: cmd, pid: pid, localOnly: ["127.0.0.1", "[::1]", "localhost"].contains(host))
                if seen.insert(l.id).inserted { list.append(l) }
            default: break
            }
        }
        // The same port on IPv4 and IPv6 is one server; if either side is open to the network, it is.
        var merged: [String: Listener] = [:]
        var order: [String] = []
        for l in list {
            if let old = merged[l.id] { merged[l.id] = Listener(port: l.port, process: l.process, pid: l.pid, localOnly: old.localOnly && l.localOnly) } else { order.append(l.id); merged[l.id] = l }
        }
        return order.compactMap { merged[$0] }.sorted { $0.port != $1.port ? $0.port < $1.port : $0.pid < $1.pid }
    }

    /// Ports of servers started from a terminal or an editor: no system daemons, no ports below 1024 (those need root),
    /// and nothing that is a regular app in the dock (`appPIDs`), whose ports are its own business.
    static func relevant(_ all: [Listener], appPIDs: Set<Int>) -> [Listener] {
        let lower = Set(hidden.map { $0.lowercased() })
        return all.filter { $0.port >= 1024 && !lower.contains($0.process.lowercased()) && !appPIDs.contains($0.pid) }
    }

    static func url(_ l: Listener) -> URL? { URL(string: "http://localhost:\(l.port)") }

    static func sample() -> [Listener] {
        [Listener(port: 3000, process: "node", pid: 1, localOnly: true), Listener(port: 5173, process: "node", pid: 2, localOnly: true),
         Listener(port: 8000, process: "python3", pid: 3, localOnly: false)]
    }
}

final class AWPortsModel: ObservableObject {
    static let shared = AWPortsModel()
    @Published private(set) var listeners: [AWPorts.Listener] = []
    @Published private(set) var loaded = false
    private var sampler: NWSampler?
    private var busy = false

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 8, tick: { [weak self] in self?.refresh() }) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    func refresh() {
        guard !busy else { return }
        busy = true
        let appPIDs = Set(RunningApps.shared.apps.map { Int($0.processIdentifier) })
        DispatchQueue.global(qos: .utility).async { [weak self] in
            // Only this user's sockets, numeric, full command names; the exit status is 1 when nothing listens.
            let r = mwRunProcess("/usr/sbin/lsof", ["-nP", "+c", "0", "-a", "-u", NSUserName(), "-iTCP", "-sTCP:LISTEN", "-F", "pcn"])
            let found = AWPorts.relevant(AWPorts.parse(r.out), appPIDs: appPIDs)
            DispatchQueue.main.async {
                self?.busy = false
                guard r.status == 0 || r.status == 1 else { return }
                if found != self?.listeners { self?.listeners = found }
                self?.loaded = true
            }
        }
    }
}

struct DevPortsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWPortsModel.shared
    var body: some View {
        let list = ctx.interactive ? model.listeners : AWPorts.sample()
        let s = ctx.size
        let count = String(list.count)
        HStack(spacing: s * 0.09) {
            VStack(spacing: 0) {
                Text(list.isEmpty ? "–" : count).font(.system(size: s * 0.4, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(list.isEmpty ? Color.secondary : Color.primary).wmRoll(count).wmPop(count, amount: 0.1)
                mwCaption(list.count == 1 ? "Port" : "Ports", size: s)
            }
            .frame(width: s * 0.5)
            VStack(alignment: .leading, spacing: s * 0.04) {
                if list.isEmpty {
                    Text(model.loaded || !ctx.interactive ? "No servers" : "Looking").font(.system(size: s * 0.15, weight: .medium)).foregroundStyle(.secondary)
                }
                ForEach(list.prefix(3)) { l in
                    HStack(spacing: s * 0.04) {
                        Text(":" + String(l.port)).font(.system(size: s * 0.16, weight: .semibold, design: .monospaced)).lineLimit(1)
                        if !l.localOnly { Image(systemName: "network").font(.system(size: s * 0.11, weight: .bold)).foregroundStyle(.orange) }
                    }
                }
                if list.count > 3 { Text("+\(list.count - 3) more").font(.system(size: s * 0.12)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s * 0.1)
        
        .tile(width: s * 1.7, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(list.isEmpty ? "No local servers listening" : "Listening ports: " + list.map { String($0.port) }.joined(separator: ", "))
    }
}

struct DevPortsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWPortsModel.shared
    var body: some View {
        ForEach(model.listeners.prefix(8)) { l in
            Button("Open localhost:\(l.port)  (\(l.process))") { if let u = AWPorts.url(l) { NSWorkspace.shared.open(u) } }
        }
        if !model.listeners.isEmpty { Divider() }
        Button("Refresh") { model.refresh() }
    }
}

struct DevPortsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWPortsModel.shared
    var body: some View {
        let list = ctx.interactive ? model.listeners : AWPorts.sample()
        VStack(alignment: .leading, spacing: 6) {
            nwPopoverHeader("Listening ports", symbol: "network", refresh: ctx.interactive ? { model.refresh() } : nil)
            if list.isEmpty { Text("Nothing is listening. Start a dev server and it shows up here.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(list) { l in
                HStack(spacing: 8) {
                    Text(":" + String(l.port)).font(.system(size: 12, weight: .semibold, design: .monospaced)).frame(width: 52, alignment: .leading)
                    Text(l.process).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 6)
                    if !l.localOnly {
                        Text("network").font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
                            .help("Reachable from other devices on the network, not only from this Mac")
                    }
                    Button { if ctx.interactive, let u = AWPorts.url(l) { NSWorkspace.shared.open(u) } } label: { Image(systemName: "safari") }
                        .buttonStyle(.borderless).help("Open http://localhost:\(l.port)")
                    Button { NW.copy("http://localhost:\(l.port)") } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).help("Copy the address")
                }
                .padding(.horizontal, 8).padding(.vertical, 4).mwRow()
            }
            Text("TCP servers started by you, not apps in the dock. “network” means it is open to the local network.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .nwPopover(width: 300)
    }
}

// MARK: - On Air

enum AWOnAir {
    /// "4:07", "1:02:09".
    static func clock(_ seconds: TimeInterval) -> String {
        let t = Int(max(0, seconds))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    /// Is any microphone in use by any app? Reads "is running somewhere" on each input device: nothing is recorded,
    /// nothing is opened, and macOS asks for no permission for it.
    static func micInUse() -> Bool {
        CWAudio.devices().contains { $0.inputs > 0 && CWAudio.get($0.id, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0 }
    }
}

final class AWOnAirModel: ObservableObject {
    static let shared = AWOnAirModel()
    @Published private(set) var live = false
    @Published private(set) var since: Date?
    private var sampler: NWSampler?

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 2, tick: { [weak self] in self?.check() }, onStop: { [weak self] in self?.set(false, now: Date()) }) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    private func check() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let on = AWOnAir.micInUse()
            DispatchQueue.main.async { self?.set(on, now: Date()) }
        }
    }

    /// A change of state; `since` is when the microphone came on.
    func set(_ on: Bool, now: Date) {
        guard on != live else { return }
        live = on
        since = on ? now : nil
    }
}

struct OnAirWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWOnAirModel.shared
    var body: some View {
        let live = ctx.interactive ? model.live : true
        let s = ctx.size
        let red = AWColor.red
        WMLive(interactive: ctx.interactive, fps: 12, active: live) { f in
            let pulse = f.animating ? (sin(f.t * 3.2) + 1) / 2 : 0.5
            VStack(spacing: s * 0.04) {
                ZStack {
                    if live { Circle().fill(red.opacity(0.22 * (0.4 + pulse))).frame(width: s * (0.5 + 0.12 * pulse), height: s * (0.5 + 0.12 * pulse)) }
                    Circle().fill(live ? red : Color.primary.opacity(0.1)).frame(width: s * 0.38, height: s * 0.38)
                        .shadow(color: live ? red.opacity(0.6) : .clear, radius: s * 0.08)
                    Image(systemName: live ? "mic.fill" : "mic").font(.system(size: s * 0.19, weight: .semibold)).foregroundStyle(live ? Color.white : Color.secondary)
                }
                .frame(height: s * 0.6)
                if live {
                    VisibleTimeline(.periodic(from: .now, by: 1)) { t in
                        let secs = ctx.interactive ? t.date.timeIntervalSince(model.since ?? t.date) : 247
                        Text(AWOnAir.clock(secs)).font(.system(size: s * 0.16, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(red)
                    }
                } else {
                    Text("Quiet").font(.system(size: s * 0.14, weight: .medium)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: s, height: s)
        .tile(width: s, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .help(live ? "A microphone is in use" : "No microphone in use")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? "On air: a microphone is in use" : "On air: no microphone in use")
    }
}

struct OnAirWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Sound Settings…") { NW.openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension") }
        Button("Open Privacy Settings for Microphone…") { NW.openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") }
    }
}
