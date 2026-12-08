import AppKit
import Darwin
import IOKit.pwr_mgt
import SwiftUI

// Mac tools widgets: Color Picker, Keep Awake, Quick Actions, Network, Storage.
//
// Rules followed here: no @State / macros (state lives in ObservableObject singletons),
// nothing is started (timers, samplers, assertions, processes, alerts) unless `ctx.interactive`,
// and shell tools are run with `Process` + argument arrays (never a shell string).

// MARK: - Shared helpers

fileprivate enum MacTools {
    static let locale = appLocale

    private static let formatters: [NumberFormatter] = (0...2).map { decimals in
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = decimals
        return f
    }

    /// Number formatting with the app locale ("1.2", "234").
    static func number(_ v: Double, decimals: Int) -> String {
        formatters[min(2, max(0, decimals))].string(from: NSNumber(value: v)) ?? String(v)
    }

    /// Runs a command-line tool directly (no shell, so no interpolation of anything into a command string)
    /// on a background queue. The completion gets the exit status and trimmed stdout on the main queue.
    static func run(_ tool: String, _ args: [String], completion: ((Int32, String) -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var status: Int32 = -1
            var text = ""
            do {
                try p.run()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                status = p.terminationStatus
                text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {}
            if let completion { DispatchQueue.main.async { completion(status, text) } }
        }
    }

    static func openApp(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
    }

    static func openURL(_ s: String) {
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    static func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }

    static let activityMonitor = "/System/Applications/Utilities/Activity Monitor.app"
}

/// Subtle press feedback for plain buttons (no @State needed).
fileprivate struct MacToolsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Reference-counted start/stop so a shared sampler only runs while an interactive widget is on screen.
fileprivate final class MacToolsSampler {
    private var users = 0
    private var timer: Timer?
    private let interval: TimeInterval
    private let tick: () -> Void
    private let onStop: () -> Void

    init(interval: TimeInterval, tick: @escaping () -> Void, onStop: @escaping () -> Void = {}) {
        self.interval = interval
        self.tick = tick
        self.onStop = onStop
    }

    func acquire() {
        users += 1
        guard users == 1 else { return }
        tick()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        onStop()
    }
}

// MARK: - 1. Color Picker

final class ColorPickerWidgetModel: ObservableObject {
    static let shared = ColorPickerWidgetModel()
    static let maxHistory = 12
    /// Shown in gallery previews.
    fileprivate static let sample = ["#1E90FF", "#FF6B6B", "#34C759", "#FFCC00", "#AF52DE", "#FF9500", "#5AC8FA", "#1C1C1E"]

    enum Format: String, CaseIterable, Identifiable {
        case hex, rgb, swiftUI
        var id: String { rawValue }
        var title: String {
            switch self {
            case .hex: return "HEX"
            case .rgb: return "RGB"
            case .swiftUI: return "SwiftUI"
            }
        }
    }

    /// Per-instance history (newest first), keyed by `ctx.item.id`. Seeded from / persisted to `ctx.config["history"]`.
    @Published private var histories: [UUID: [String]] = [:]
    @Published private var selection: [UUID: String] = [:]
    /// "<item id>|<copied text>" – drives the short "Copied" feedback.
    @Published private var copiedKey: String?
    private var sampler: NSColorSampler?
    private var clearCopied: DispatchWorkItem?

    private init() {}

    func history(_ ctx: WidgetContext) -> [String] {
        guard ctx.interactive else { return Self.sample }
        if let h = histories[ctx.item.id] { return h }
        return (ctx.config["history"] ?? "")
            .split(separator: ",")
            .map(String.init)
            .filter { Self.rgb($0) != nil }
    }

    func selected(_ ctx: WidgetContext) -> String? {
        let h = history(ctx)
        if let s = selection[ctx.item.id], h.contains(s) { return s }
        return h.first
    }

    func select(_ hex: String, _ ctx: WidgetContext) { selection[ctx.item.id] = hex }

    func isCopied(_ text: String, _ ctx: WidgetContext) -> Bool { copiedKey == "\(ctx.item.id)|\(text)" }
    func justCopied(_ ctx: WidgetContext) -> Bool { copiedKey?.hasPrefix("\(ctx.item.id)|") ?? false }

    /// Starts the system colour loupe. No Screen Recording permission is needed for NSColorSampler.
    func pick(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        let s = NSColorSampler()
        sampler = s
        s.show { [weak self] color in
            DispatchQueue.main.async {
                guard let self else { return }
                self.sampler = nil
                guard let color, let hex = Self.hex(color) else { return }   // nil = cancelled (Esc)
                self.add(hex, ctx)
                self.copy(hex, ctx)
            }
        }
    }

    func copy(_ text: String, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        MacTools.copy(text)
        copiedKey = "\(ctx.item.id)|\(text)"
        clearCopied?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.copiedKey = nil }
        clearCopied = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    func clear(_ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        histories[ctx.item.id] = []
        selection[ctx.item.id] = nil
        ctx.setConfig("history", nil)
    }

    private func add(_ hex: String, _ ctx: WidgetContext) {
        var h = history(ctx)
        h.removeAll { $0 == hex }
        h.insert(hex, at: 0)
        if h.count > Self.maxHistory { h.removeLast(h.count - Self.maxHistory) }
        histories[ctx.item.id] = h
        selection[ctx.item.id] = hex
        ctx.setConfig("history", h.joined(separator: ","))
    }

    // Conversions

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        func b(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", b(c.redComponent), b(c.greenComponent), b(c.blueComponent))
    }

    static func rgb(_ hex: String) -> (r: Int, g: Int, b: Int)? {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Int(v >> 16 & 0xFF), Int(v >> 8 & 0xFF), Int(v & 0xFF))
    }

    static func color(_ hex: String) -> Color? {
        guard let c = rgb(hex) else { return nil }
        return Color(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    /// Perceived lightness, used to choose black/white text on top of a swatch.
    static func isLight(_ hex: String) -> Bool {
        guard let c = rgb(hex) else { return true }
        return (0.299 * Double(c.r) + 0.587 * Double(c.g) + 0.114 * Double(c.b)) / 255 > 0.62
    }

    static func string(_ hex: String, _ f: Format) -> String {
        guard let c = rgb(hex) else { return hex }
        switch f {
        case .hex:
            return hex.uppercased()
        case .rgb:
            return "rgb(\(c.r), \(c.g), \(c.b))"
        case .swiftUI:
            // Swift source, so always "." as decimal separator; trailing zeros trimmed (1.000 -> 1).
            func comp(_ v: Int) -> String {
                var s = String(format: "%.3f", Double(v) / 255)
                while s.hasSuffix("0") { s.removeLast() }
                if s.hasSuffix(".") { s.removeLast() }
                return s
            }
            return "Color(red: \(comp(c.r)), green: \(comp(c.g)), blue: \(comp(c.b)))"
        }
    }
}

struct ColorPickerWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = ColorPickerWidgetModel.shared

    var body: some View {
        let s = ctx.size
        let hex = m.history(ctx).first
        let copied = m.justCopied(ctx)
        let shape = RoundedRectangle(cornerRadius: s * 0.13, style: .continuous)
        VStack(spacing: s * 0.07) {
            ZStack {
                shape.fill(hex.flatMap(ColorPickerWidgetModel.color) ?? Color.primary.opacity(0.06))
                shape.strokeBorder(Color.primary.opacity(hex == nil ? 0.25 : 0.15),
                                   style: StrokeStyle(lineWidth: hex == nil ? 1 : 0.5, dash: hex == nil ? [2.5, 2] : []))
                Image(systemName: copied ? "checkmark" : "eyedropper")
                    .font(.system(size: s * (hex == nil ? 0.2 : 0.15), weight: .semibold))
                    .foregroundStyle(hex.map { ColorPickerWidgetModel.isLight($0) ? Color.black.opacity(0.55) : Color.white.opacity(0.9) }
                                     ?? Color.secondary)
            }
            .frame(width: s * 0.56, height: s * 0.4)
            Text(copied ? "Copied" : (hex ?? "Pick"))
                .font(.system(size: s * 0.15, weight: .semibold, design: .monospaced))
                .foregroundStyle(copied ? ctx.accent : (hex == nil ? .secondary : .primary))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .onTapGesture { m.pick(ctx) }
        .help("Click and point at a color – the HEX code is copied")
    }
}

struct ColorPickerWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = ColorPickerWidgetModel.shared

    var body: some View {
        let h = m.history(ctx)
        Button("Pick Color from Screen") { m.pick(ctx) }
        Button("Color History…") { DispatchQueue.main.async { ctx.openPopover() } }
        if !h.isEmpty {
            Menu("Copy Previous Color") {
                ForEach(h, id: \.self) { hex in
                    Menu(hex) {
                        ForEach(ColorPickerWidgetModel.Format.allCases) { f in
                            let text = ColorPickerWidgetModel.string(hex, f)
                            Button(text) { m.copy(text, ctx) }
                        }
                    }
                }
            }
            Button("Clear Color History") { m.clear(ctx) }
        }
    }
}

struct ColorPickerWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = ColorPickerWidgetModel.shared

    var body: some View {
        let h = m.history(ctx)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Color Picker").font(.headline)
                Spacer()
                Button {
                    ctx.closePopover()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { m.pick(ctx) }
                } label: {
                    Label("Pick Color", systemImage: "eyedropper")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(ctx.accent))
                }
                .buttonStyle(MacToolsPressStyle())
            }

            if h.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "eyedropper.halffull").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text("No colors yet").font(.system(size: 13, weight: .semibold))
                    Text("Click “Pick Color” and point at anything on the screen.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                swatchGrid(h)
                if let sel = m.selected(ctx) { detail(sel) }
                HStack {
                    Text("Click a row to copy").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { m.clear(ctx) }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ctx.accent)
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func swatchGrid(_ h: [String]) -> some View {
        let sel = m.selected(ctx)
        let rows = stride(from: 0, to: h.count, by: 6).map { Array(h[$0..<min($0 + 6, h.count)]) }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { hex in
                        Button { m.select(hex, ctx) } label: {
                            Circle()
                                .fill(ColorPickerWidgetModel.color(hex) ?? .clear)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                                .frame(width: 30, height: 30)
                                .padding(3)
                                .overlay(Circle().strokeBorder(hex == sel ? ctx.accent : .clear, lineWidth: 2))
                                .contentShape(Circle())
                        }
                        .buttonStyle(MacToolsPressStyle())
                        .help(hex)
                    }
                }
            }
        }
    }

    private func detail(_ hex: String) -> some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ColorPickerWidgetModel.color(hex) ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                .overlay(alignment: .leading) {
                    Text(hex)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(ColorPickerWidgetModel.isLight(hex) ? Color.black.opacity(0.75) : Color.white)
                        .padding(.leading, 12)
                }
                .frame(height: 44)
            ForEach(ColorPickerWidgetModel.Format.allCases) { f in
                let text = ColorPickerWidgetModel.string(hex, f)
                let copied = m.isCopied(text, ctx)
                Button { m.copy(text, ctx) } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.title)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(text)
                                .font(.system(size: 11.5, design: .monospaced))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(copied ? ctx.accent : .secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(MacToolsPressStyle())
            }
        }
    }
}

// MARK: - 2. Keep Awake

final class KeepAwakeWidgetModel: ObservableObject {
    static let shared = KeepAwakeWidgetModel()
    @Published private(set) var active = false
    /// nil while active = "until I turn it off".
    @Published private(set) var endDate: Date?

    private var assertionID: IOPMAssertionID = 0
    private var deadlineTimer: Timer?
    private var terminationObserver: NSObjectProtocol?

    private init() {}

    /// Turns keep-awake on, optionally for a number of minutes.
    func enable(minutes: Double?) {
        if assertionID == 0 {
            var id: IOPMAssertionID = 0
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "DockDock – Keep Awake" as CFString, &id)
            guard r == kIOReturnSuccess else { return }
            assertionID = id
        }
        observeTermination()
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        if let minutes {
            endDate = Date().addingTimeInterval(minutes * 60)
            // Check wall-clock time every few seconds instead of one long Timer: Timer fire dates
            // don't advance while the Mac sleeps (lid closed), so a single timer could fire late.
            let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
                guard let self, let end = self.endDate, Date() >= end else { return }
                self.disable()
            }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            deadlineTimer = t
        } else {
            endDate = nil
        }
        active = true
    }

    func disable() {
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        endDate = nil
        active = false
    }

    func toggle() { active ? disable() : enable(minutes: nil) }

    private func observeTermination() {
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                     object: nil, queue: .main) { [weak self] _ in
            self?.disable()
        }
    }

    static func remainingText(_ r: TimeInterval) -> String {
        let t = max(0, Int(r.rounded(.up)))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct KeepAwakeWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = KeepAwakeWidgetModel.shared

    var body: some View {
        let s = ctx.size
        // Gallery preview: show the "on" look (static, nothing is started).
        let on = ctx.interactive ? m.active : true
        let end = ctx.interactive ? m.endDate : nil
        let shape = RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
        Group {
            if let end {
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    face(on: on, label: KeepAwakeWidgetModel.remainingText(end.timeIntervalSince(tl.date)))
                }
            } else {
                face(on: on, label: on ? "On" : "Off")
            }
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .background { if on { shape.fill(ctx.accent.opacity(0.16)) } }
        .onTapGesture { if ctx.interactive { m.toggle() } }
        .help(on ? "Keeping your Mac awake – click to turn off" : "Click to prevent your Mac from sleeping")
    }

    private func face(on: Bool, label: String) -> some View {
        let s = ctx.size
        return VStack(spacing: s * 0.05) {
            Image(systemName: on ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: s * 0.3, weight: .medium))
                .foregroundStyle(on ? ctx.accent : Color.secondary)
                .frame(height: s * 0.34)
            Text(label)
                .font(.system(size: s * 0.17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(on ? ctx.accent : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

struct KeepAwakeWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = KeepAwakeWidgetModel.shared

    var body: some View {
        if m.active {
            Button(m.endDate.map { "Awake until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Awake until you turn it off") {}
                .disabled(true)
        }
        Button("Until I Turn It Off") { m.enable(minutes: nil) }
        ForEach([(15.0, "15 min"), (30, "30 min"), (60, "1 h"), (120, "2 h"), (240, "4 h")], id: \.0) { minutes, title in
            Button(title) { m.enable(minutes: minutes) }
        }
        Divider()
        Button("Turn Off") { m.disable() }
            .disabled(!m.active)
    }
}

// MARK: - 3. Quick Actions

final class QuickActionsWidgetModel: ObservableObject {
    static let shared = QuickActionsWidgetModel()
    /// Finder's AppleShowAllFiles; nil until read.
    @Published private(set) var hiddenFilesShown: Bool?

    private init() {}

    enum Action: String, CaseIterable, Identifiable {
        case lock, screenSaver, displayOff, hiddenFiles, missionControl, activityMonitor
        var id: String { rawValue }
        var title: String {
            switch self {
            case .lock: return "Lock Screen"
            case .screenSaver: return "Screen Saver"
            case .displayOff: return "Turn Off Display"
            case .hiddenFiles: return "Show Hidden Files"
            case .missionControl: return "Mission Control"
            case .activityMonitor: return "Activity Monitor"
            }
        }
        var symbol: String {
            switch self {
            case .lock: return "lock.fill"
            case .screenSaver: return "sparkles.tv"
            case .displayOff: return "moon.zzz.fill"
            case .hiddenFiles: return "eye"
            case .missionControl: return "rectangle.3.group"
            case .activityMonitor: return "waveform.path.ecg"
            }
        }
    }

    func refreshHiddenFiles(then: (() -> Void)? = nil) {
        MacTools.run("/usr/bin/defaults", ["read", "com.apple.finder", "AppleShowAllFiles"]) { [weak self] status, out in
            // Missing key -> exit status 1 -> hidden files are not shown.
            self?.hiddenFilesShown = status == 0 && ["1", "yes", "true"].contains(out.lowercased())
            then?()
        }
    }

    func perform(_ a: Action) {
        switch a {
        case .lock: Self.lockScreen()
        case .screenSaver: Self.startScreenSaver()
        case .displayOff: MacTools.run("/usr/bin/pmset", ["displaysleepnow"])
        case .hiddenFiles: refreshHiddenFiles { [weak self] in self?.confirmToggleHiddenFiles() }   // re-read: may have changed elsewhere
        case .missionControl: MacTools.openApp("/System/Applications/Mission Control.app")
        case .activityMonitor: MacTools.openApp(MacTools.activityMonitor)
        }
    }

    /// Locks immediately without Accessibility permission: `SACLockScreenImmediate()` from the private
    /// login.framework (what Hammerspoon's `hs.caffeinate.lockScreen()` uses; present on macOS 10.13 → 27).
    /// If the symbol ever disappears we start the screen saver, which locks when
    /// "Require password after screen saver begins" is set to immediately (the default).
    static func lockScreen() {
        typealias LockFn = @convention(c) () -> Int32
        let paths = ["/System/Library/PrivateFrameworks/login.framework/Versions/Current/login",
                     "/System/Library/PrivateFrameworks/login.framework/login"]
        for p in paths {
            if let h = dlopen(p, RTLD_LAZY), let sym = dlsym(h, "SACLockScreenImmediate") {
                _ = unsafeBitCast(sym, to: LockFn.self)()
                return
            }
        }
        startScreenSaver()
    }

    static func startScreenSaver() {
        let path = "/System/Library/CoreServices/ScreenSaverEngine.app"
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
        } else {
            MacTools.run("/usr/bin/open", ["-a", "ScreenSaverEngine"])
        }
    }

    private func confirmToggleHiddenFiles() {
        let show = !(hiddenFilesShown ?? false)
        NSApp.activate()
        let a = NSAlert()
        a.messageText = show ? "Show hidden files in Finder?" : "Hide hidden files in Finder?"
        a.informativeText = "Finder will relaunch for the change to take effect. Open Finder windows will close and reopen.\n\nTip: ⌘⇧. (period) shows and hides hidden files temporarily, without a relaunch."
        a.addButton(withTitle: "Relaunch Finder")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        MacTools.run("/usr/bin/defaults", ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", show ? "true" : "false"]) { [weak self] status, _ in
            guard status == 0 else { return }
            self?.hiddenFilesShown = show
            MacTools.run("/usr/bin/killall", ["Finder"])
        }
    }
}

struct QuickActionsWidget: View {
    let ctx: WidgetContext

    var body: some View {
        let s = ctx.size
        Image(systemName: "switch.2")
            .font(.system(size: s * 0.36, weight: .medium))
            .tile(width: s, height: s, enabled: ctx.tiles)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("Quick Actions – lock screen, screen saver, and more")
    }
}

struct QuickActionsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = QuickActionsWidgetModel.shared

    var body: some View {
        ForEach(QuickActionsWidgetModel.Action.allCases) { a in
            let title = a == .hiddenFiles ? (m.hiddenFilesShown == true ? "Hide Hidden Files…" : "Show Hidden Files…") : a.title
            Button(title) { if ctx.interactive { m.perform(a) } }
        }
    }
}

struct QuickActionsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = QuickActionsWidgetModel.shared

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(96), spacing: 2), count: 3)
        VStack(alignment: .leading, spacing: 12) {
            Text("Quick Actions").font(.headline)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(QuickActionsWidgetModel.Action.allCases) { a in
                    Button { run(a) } label: { button(a) }
                        .buttonStyle(MacToolsPressStyle())
                }
            }
        }
        .padding(14)
        .onAppear { if ctx.interactive { m.refreshHiddenFiles() } }
    }

    private func button(_ a: QuickActionsWidgetModel.Action) -> some View {
        let on = a == .hiddenFiles && m.hiddenFilesShown == true
        return VStack(spacing: 6) {
            Image(systemName: a == .hiddenFiles && !on ? "eye.slash" : a.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(on ? Color.white : Color.primary)
                .frame(width: 52, height: 52)
                .background(Circle().fill(on ? ctx.accent : Color.primary.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.primary.opacity(on ? 0 : 0.08), lineWidth: 0.5))
            Text(a.title)
                .font(.system(size: 11, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 28, alignment: .top)
        }
        .frame(width: 96)
        .contentShape(Rectangle())
    }

    private func run(_ a: QuickActionsWidgetModel.Action) {
        guard ctx.interactive else { return }
        ctx.closePopover()
        // Let the popover close (and the click finish) first – otherwise the mouse-up can
        // immediately wake the display / stop the screen saver.
        DispatchQueue.main.asyncAfter(deadline: .now() + (a == .displayOff || a == .screenSaver ? 0.6 : 0.25)) {
            m.perform(a)
        }
    }
}

// MARK: - 4. Network

final class NetworkWidgetModel: ObservableObject {
    static let shared = NetworkWidgetModel()
    /// Bytes per second; nil until two samples exist.
    @Published private(set) var down: Double?
    @Published private(set) var up: Double?
    /// Recent download+upload rates for the sparkline (oldest first).
    @Published private(set) var recent: [Double] = []

    private var last: [String: (ib: UInt32, ob: UInt32)] = [:]
    private var lastTime: TimeInterval = 0
    private lazy var sampler = MacToolsSampler(interval: 2, tick: { [weak self] in self?.sample() },
                                               onStop: { [weak self] in self?.reset() })

    private init() {}

    func acquire() { sampler.acquire() }
    func release() { sampler.release() }

    private func reset() {
        last = [:]
        lastTime = 0
        down = nil
        up = nil
        recent = []
    }

    private func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        let cur = Self.readCounters()
        if lastTime > 0, now - lastTime > 0.5 {
            let dt = now - lastTime
            var din: UInt64 = 0, dout: UInt64 = 0
            for (name, c) in cur {
                guard let p = last[name] else { continue }   // new interface: no baseline yet
                // if_data counters are 32-bit and wrap at 4 GiB; modular subtraction handles one wrap.
                din += UInt64(c.ib &- p.ib)
                dout += UInt64(c.ob &- p.ob)
            }
            down = Double(din) / dt
            up = Double(dout) / dt
            recent.append(Double(din + dout) / dt)
            if recent.count > 30 { recent.removeFirst(recent.count - 30) }
        }
        last = cur
        lastTime = now
    }

    /// Byte counters of physical interfaces (`en*`: Wi-Fi, Ethernet, Thunderbolt/USB Ethernet, iPhone USB).
    /// Excluded: lo0, utun* (VPN/system tunnels – their traffic also crosses en*, so it would be counted
    /// twice), awdl*/llw* (AirDrop peer links), bridge*/ap* (sharing – duplicates member interfaces).
    static func readCounters() -> [String: (ib: UInt32, ob: UInt32)] {
        var result: [String: (ib: UInt32, ob: UInt32)] = [:]
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return result }
        defer { freeifaddrs(head) }
        var cursor = head
        while let ifa = cursor {
            cursor = ifa.pointee.ifa_next
            let flags = ifa.pointee.ifa_flags
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  flags & UInt32(IFF_UP) != 0, flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = ifa.pointee.ifa_data else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            result[name] = (d.ifi_ibytes, d.ifi_obytes)
        }
        return result
    }

    /// "1.2 MB/s", "85 kB/s", "340 B/s" – decimal units, dot as decimal separator.
    static func rate(_ bytesPerSecond: Double?) -> String {
        guard let b = bytesPerSecond else { return "–" }
        let units = ["B/s", "kB/s", "MB/s", "GB/s"]
        var v = max(0, b), i = 0
        while v >= 999.5 && i < units.count - 1 { v /= 1000; i += 1 }
        return MacTools.number(v, decimals: i > 0 && v < 9.95 ? 1 : 0) + " " + units[i]
    }
}

struct NetworkWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NetworkWidgetModel.shared
    static let widthFactor: CGFloat = 1.6

    private static let sampleRecent: [Double] = [3, 5, 4, 9, 14, 11, 6, 8, 12, 18, 13, 9, 7, 10, 16, 21, 15, 12, 9, 13]

    var body: some View {
        let s = ctx.size
        let down = ctx.interactive ? m.down : 1_230_000
        let up = ctx.interactive ? m.up : 85_000
        let recent = ctx.interactive ? m.recent : Self.sampleRecent
        VStack(alignment: .leading, spacing: s * 0.05) {
            row("arrow.down", NetworkWidgetModel.rate(down), color: ctx.accent)
            row("arrow.up", NetworkWidgetModel.rate(up), color: .secondary)
        }
        .padding(.horizontal, s * 0.14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) { sparkline(recent).padding(.horizontal, s * 0.1).padding(.bottom, s * 0.08) }
        .tile(width: s * Self.widthFactor, height: s, enabled: ctx.tiles)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
        .onTapGesture { if ctx.interactive { MacTools.openApp(MacTools.activityMonitor) } }
        .help("Network – download and upload (click for Activity Monitor)")
    }

    private func row(_ symbol: String, _ text: String, color: Color) -> some View {
        let s = ctx.size
        return HStack(spacing: s * 0.07) {
            Image(systemName: symbol)
                .font(.system(size: s * 0.15, weight: .heavy))
                .foregroundStyle(color)
                .frame(width: s * 0.16)
            Text(text)
                .font(.system(size: s * 0.2, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private func sparkline(_ values: [Double]) -> some View {
        let s = ctx.size
        return Canvas { c, size in
            guard values.count > 1, let peak = values.max(), peak > 0 else { return }
            let step = size.width / CGFloat(max(1, values.count - 1))
            var p = Path()
            p.move(to: CGPoint(x: 0, y: size.height))
            for (i, v) in values.enumerated() {
                p.addLine(to: CGPoint(x: CGFloat(i) * step, y: size.height * (1 - CGFloat(v / peak))))
            }
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.closeSubpath()
            c.fill(p, with: .color(ctx.accent.opacity(0.13)))
        }
        .frame(height: s * 0.34)
        .allowsHitTesting(false)
    }
}

struct NetworkWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Activity Monitor") { MacTools.openApp(MacTools.activityMonitor) }
        Button("Network Settings…") { MacTools.openURL("x-apple.systempreferences:com.apple.Network-Settings.extension") }
    }
}

// MARK: - 5. Storage (startup disk free space)

final class DiskWidgetModel: ObservableObject {
    static let shared = DiskWidgetModel()
    @Published private(set) var free: Int64?
    @Published private(set) var total: Int64?
    private lazy var sampler = MacToolsSampler(interval: 60, tick: { [weak self] in self?.refresh() })

    private init() {}

    func acquire() { sampler.acquire() }
    func release() { sampler.release() }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey]
            guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return }
            // "Important usage" includes purgeable space – matches what Finder/System Settings call available.
            let free = v.volumeAvailableCapacityForImportantUsage ?? v.volumeAvailableCapacity.map(Int64.init)
            let total = v.volumeTotalCapacity.map(Int64.init)
            DispatchQueue.main.async {
                self.free = free
                self.total = total
            }
        }
    }

    static func openStorageSettings() {
        MacTools.openURL("x-apple.systempreferences:com.apple.settings.Storage")
    }

    /// "234 GB", "1.2 TB" (decimal units like Finder).
    static func size(_ bytes: Int64?) -> String {
        guard let bytes else { return "–" }
        let gb = Double(bytes) / 1e9
        if gb >= 999.5 { return MacTools.number(gb / 1000, decimals: gb / 1000 < 9.95 ? 1 : 0) + " TB" }
        return MacTools.number(gb, decimals: gb < 9.95 ? 1 : 0) + " GB"
    }
}

struct DiskWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = DiskWidgetModel.shared

    var body: some View {
        let s = ctx.size
        let free = ctx.interactive ? m.free : 234_000_000_000
        let total = ctx.interactive ? m.total : 494_000_000_000
        let freeFraction: Double? = {
            guard let free, let total, total > 0 else { return nil }
            return min(1, max(0, Double(free) / Double(total)))
        }()
        let used = 1 - (freeFraction ?? 1)
        let color: Color = {
            guard let f = freeFraction else { return ctx.accent }
            if f < 0.05 || (free ?? .max) < 10_000_000_000 { return .red }
            if f < 0.15 { return .orange }
            return ctx.accent
        }()
        VStack(spacing: s * 0.04) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: s * 0.065)
                Circle()
                    .trim(from: 0, to: max(0.001, used))
                    .stroke(color, style: StrokeStyle(lineWidth: s * 0.065, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: used)
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: s * 0.13))
                    .foregroundStyle(.secondary)
            }
            .frame(width: s * 0.4, height: s * 0.4)
            VStack(spacing: 0) {
                Text(DiskWidgetModel.size(free))
                    .font(.system(size: s * 0.17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("free")
                    .font(.system(size: s * 0.13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
        .onTapGesture { if ctx.interactive { DiskWidgetModel.openStorageSettings() } }
        .help(total.map { "Storage: \(DiskWidgetModel.size(free)) free of \(DiskWidgetModel.size($0))" } ?? "Storage")
    }
}

struct DiskWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = DiskWidgetModel.shared
    var body: some View {
        if ctx.interactive, let total = m.total {
            Button("\(DiskWidgetModel.size(m.free)) free of \(DiskWidgetModel.size(total))") {}
                .disabled(true)
        }
        Button("Refresh Now") { if ctx.interactive { m.refresh() } }
        Button("Open Storage in System Settings") { DiskWidgetModel.openStorageSettings() }
    }
}
