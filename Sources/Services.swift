import AppKit
import Carbon
import Combine
import IOKit.ps

// MARK: - Running apps

final class RunningApps: ObservableObject {
    static let shared = RunningApps()
    @Published private(set) var apps: [NSRunningApplication] = []
    @Published private(set) var frontmostPID: pid_t = 0

    private init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
    }

    func refresh() {
        let me = ProcessInfo.processInfo.processIdentifier
        let list = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated && $0.bundleURL != nil
        }
        if list.map(\.processIdentifier) != apps.map(\.processIdentifier) { apps = list }
        let f = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if f != frontmostPID { frontmostPID = f }
    }

    func app(forPath path: String) -> NSRunningApplication? {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        return apps.first { $0.bundleURL?.standardizedFileURL.path == p }
    }
}

// MARK: - Icons

enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forPath path: String) -> NSImage {
        if let img = cache[path] { return img }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: 256, height: 256)
        cache[path] = img
        return img
    }

    static func trashIcon(full: Bool) -> NSImage {
        let key = full ? "#trashfull" : "#trashempty"
        if let img = cache[key] { return img }
        let base = "/System/Library/CoreServices/Dock.app/Contents/Resources/"
        let img = NSImage(contentsOfFile: base + (full ? "trashfull.png" : "trashempty.png"))
            ?? NSImage(systemSymbolName: full ? "trash.fill" : "trash", accessibilityDescription: nil)!
        cache[key] = img
        return img
    }
}

// MARK: - System monitor

final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    @Published var cpu: Double = 0
    @Published var memory: Double = 0
    @Published var batteryLevel: Int?
    @Published var charging = false
    @Published var onAC = true
    @Published var trashFull = false

    private var lastTicks: (used: UInt64, total: UInt64)?
    /// Every 2 s, and only while a dock is showing: the values only feed widgets, and a hidden dock's stats bars
    /// would otherwise animate on every sample.
    private var timer: PresenceTimer?

    private init() {
        update()
        timer = PresenceTimer(interval: 2) { [weak self] in self?.update() }
    }

    /// @Published announces every assignment, equal or not, and each announcement redraws every widget watching the
    /// monitor (and animates the bars). Assign only what changed; CPU and RAM to the whole percent the widgets show.
    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<SystemMonitor, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    func update() {
        updateCPU()
        updateMemory()
        updateBattery()
        updateTrash()
    }

    private func updateCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        let user = UInt64(info.cpu_ticks.0), sys = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let used = user + sys + nice, total = used + idle
        if let last = lastTicks, total > last.total {
            set(\.cpu, (Double(used - last.used) / Double(total - last.total) * 100).rounded() / 100)
        }
        lastTicks = (used, total)
    }

    private func updateMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        let page = UInt64(getpagesize())
        let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        set(\.memory, (min(1, Double(used) / Double(ProcessInfo.processInfo.physicalMemory)) * 100).rounded() / 100)
    }

    private func updateBattery() {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef] else {
            set(\.batteryLevel, nil); return
        }
        var found = false
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            found = true
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            set(\.batteryLevel, max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur)
            set(\.charging, d[kIOPSIsChargingKey] as? Bool ?? false)
            set(\.onAC, (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
        }
        if !found { set(\.batteryLevel, nil); set(\.onAC, true) }
    }

    private func updateTrash() {
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        if let items = try? FileManager.default.contentsOfDirectory(atPath: trash.path) {
            set(\.trashFull, items.contains { $0 != ".DS_Store" && $0 != ".localized" })
        }
    }
}

// MARK: - Pomodoro

final class Pomodoro: ObservableObject {
    static let shared = Pomodoro()
    @Published var duration: TimeInterval = 25 * 60
    @Published var remaining: TimeInterval = 25 * 60
    @Published var running = false
    @Published var finishedFlash = false
    private var endDate: Date?
    private var timer: Timer?

    var progress: Double { 1 - remaining / duration }

    func toggle() { running ? pause() : start() }

    func start() {
        if remaining <= 0 { remaining = duration }
        endDate = Date().addingTimeInterval(remaining)
        running = true
        finishedFlash = false
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        running = false
        timer?.invalidate()
        if let e = endDate { remaining = max(0, e.timeIntervalSinceNow) }
    }

    func reset(minutes: Double? = nil) {
        pause()
        if let minutes { duration = minutes * 60 }
        remaining = duration
        finishedFlash = false
    }

    private func tick() {
        guard let e = endDate else { return }
        remaining = max(0, e.timeIntervalSinceNow)
        if remaining <= 0 {
            pause()
            finishedFlash = true
            NSSound(named: "Glass")?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSSound(named: "Glass")?.play() }
        }
    }
}

// MARK: - System Dock control

enum SystemDock {
    @discardableResult
    private static func run(_ args: [String], tool: String = "/usr/bin/defaults") -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        try? p.run()
        p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func restartDock() { run(["Dock"], tool: "/usr/bin/killall") }

    /// Hides the macOS Dock (auto-hide with a very long delay). Saves the user's values first.
    static func hide() {
        let store = Store.shared
        if store.config.savedSystemDock == nil {
            let autohide = run(["read", "com.apple.dock", "autohide"]) == "1"
            let delay = Double(run(["read", "com.apple.dock", "autohide-delay"]))
            // If another tool already hid the Dock, remember sane defaults instead.
            if let delay, delay >= 100 {
                store.config.savedSystemDock = SavedSystemDock(autohide: false, delay: nil)
            } else {
                store.config.savedSystemDock = SavedSystemDock(autohide: autohide, delay: delay)
            }
            store.save()
        }
        if store.config.savedSystemDock?.noBouncing == nil && store.config.savedSystemDock?.launchanim == nil {
            let nb = run(["read", "com.apple.dock", "no-bouncing"])
            let la = run(["read", "com.apple.dock", "launchanim"])
            store.config.savedSystemDock?.noBouncing = nb.isEmpty ? nil : nb == "1"
            store.config.savedSystemDock?.launchanim = la.isEmpty ? nil : la == "1"
            store.save()
        }
        run(["write", "com.apple.dock", "autohide", "-bool", "true"])
        run(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        // Stop bouncing icons from peeking out of the hidden Dock.
        run(["write", "com.apple.dock", "no-bouncing", "-bool", "true"])
        run(["write", "com.apple.dock", "launchanim", "-bool", "false"])
        restartDock()
    }

    static func restore() {
        let store = Store.shared
        let saved = store.config.savedSystemDock ?? SavedSystemDock(autohide: false, delay: nil)
        run(["write", "com.apple.dock", "autohide", "-bool", saved.autohide ? "true" : "false"])
        if let d = saved.delay {
            run(["write", "com.apple.dock", "autohide-delay", "-float", String(d)])
        } else {
            run(["delete", "com.apple.dock", "autohide-delay"])
        }
        if let nb = saved.noBouncing { run(["write", "com.apple.dock", "no-bouncing", "-bool", nb ? "true" : "false"]) }
        else { run(["delete", "com.apple.dock", "no-bouncing"]) }
        if let la = saved.launchanim { run(["write", "com.apple.dock", "launchanim", "-bool", la ? "true" : "false"]) }
        else { run(["delete", "com.apple.dock", "launchanim"]) }
        restartDock()
        store.config.savedSystemDock = nil
        store.save()
    }

    static func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        SystemMonitor.shared.update()
    }
}

// MARK: - Global hotkeys (Carbon – no Accessibility permission needed)

final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeys.shared.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
    }

    func register(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        install()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers),
                                         EventHotKeyID(signature: OSType(0x4841_564E), id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs.append(ref); handlers[id] = action }
    }

    static let numberKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                             kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    static let mods = controlKey | optionKey | cmdKey
}

// MARK: - Notification badges (read from the hidden macOS Dock via Accessibility)

import ApplicationServices

final class BadgeMonitor: ObservableObject {
    static let shared = BadgeMonitor()
    /// Standardized app path -> badge text ("3", "!", "•" …)
    @Published private(set) var badges: [String: String] = [:]
    @Published private(set) var trusted = AXIsProcessTrusted()
    /// Called with app paths whose badge appeared or changed.
    var onNewBadge: (([String]) -> Void)?
    private var timer: Timer?
    private var first = true

    private init() {
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        poll()
    }

    func requestAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(opts)
        if !trusted { SetupLinks.open(SetupLinks.accessibility) }
    }

    private func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    func poll() {
        let t = AXIsProcessTrusted()
        if t != trusted { trusted = t }
        guard t, Store.shared.settings.showBadges,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            if !badges.isEmpty { badges = [:] }
            return
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var result: [String: String] = [:]
        for child in (attr(app, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            guard (attr(child, kAXRoleAttribute) as? String) == kAXListRole else { continue }
            for item in (attr(child, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                guard let label = attr(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let u = attr(item, kAXURLAttribute), CFGetTypeID(u) == CFURLGetTypeID() else { continue }
                let url = (u as! CFURL) as URL
                result[url.standardizedFileURL.path] = label
            }
        }
        if result != badges {
            let changed = result.filter { badges[$0.key] != $0.value }.map(\.key)
            badges = result
            if !first && !changed.isEmpty { onNewBadge?(changed) }
        }
        first = false
    }

    func badge(forPath path: String) -> String? {
        badges[URL(fileURLWithPath: path).standardizedFileURL.path]
    }
}
