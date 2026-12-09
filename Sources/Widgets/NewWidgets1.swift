import AppKit
import Darwin
import IOKit
import SwiftUI

// New widgets, part 1 (system health, no permissions): Battery Health, CPU Cores, Memory, Thermal State, Volumes.
// Every sampler is reference counted and only runs while one of these widgets is on screen.

// MARK: - 1. Battery Health

struct NWBatteryInfo: Equatable {
    var cycles: Int?
    var designCycles: Int?
    var healthPercent: Int?
    var maxCapacity: Int?      // mAh
    var designCapacity: Int?   // mAh
    var temperature: Double?   // °C
    var percent: Int?
    var onAC = false
    var charging = false

    /// Reads what the AppleSmartBattery registry entry publishes (readable without root). Apple Silicon keeps the
    /// capacities inside `BatteryData`; Intel publishes them at the top level.
    static func parse(_ p: [String: Any]) -> NWBatteryInfo {
        let inner = p["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? {
            for src in [p, inner] {
                if let n = src[key] as? NSNumber {
                    let v = n.int64Value
                    // Negative / huge values are unsigned amperage-style counters, never capacities.
                    if v >= 0 && v < 1_000_000 { return Int(v) }
                }
            }
            return nil
        }
        var i = NWBatteryInfo()
        i.cycles = int("CycleCount")
        i.designCycles = int("DesignCycleCount9C")
        i.designCapacity = int("DesignCapacity")
        // On Apple Silicon `MaxCapacity` is already a percentage (≤ 100); the raw figure is AppleRawMaxCapacity.
        i.maxCapacity = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity") ?? int("FullChargeCapacity")
            ?? int("MaxCapacity").flatMap { $0 > 100 ? $0 : nil }
        if let m = i.maxCapacity, let d = i.designCapacity, d > 0 {
            i.healthPercent = min(100, Int((Double(m) / Double(d) * 100).rounded()))
        } else if let m = int("MaxCapacity"), m <= 100, i.designCapacity == nil {
            i.healthPercent = m
        }
        if let t = int("Temperature"), t > 0, t < 10_000 { i.temperature = Double(t) / 100 }
        i.percent = int("CurrentCapacity").flatMap { $0 <= 100 ? $0 : nil }
        i.onAC = (p["ExternalConnected"] as? Bool) ?? false
        i.charging = (p["IsCharging"] as? Bool) ?? false
        return i
    }

    static func read() -> NWBatteryInfo? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        guard (dict["BatteryInstalled"] as? Bool) ?? true else { return nil }
        return parse(dict)
    }

    /// Apple calls a battery worn out ("Service Recommended") below 80 %.
    static func healthColor(_ percent: Int, base: Color) -> Color { percent < 60 ? .red : (percent < 80 ? .orange : base) }
}

final class NWBatteryModel: ObservableObject {
    static let shared = NWBatteryModel()
    @Published private(set) var info: NWBatteryInfo?
    @Published private(set) var loaded = false
    private lazy var sampler = NWSampler(interval: 300, tick: { [weak self] in self?.refresh() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let i = NWBatteryInfo.read()
            DispatchQueue.main.async { self.info = i; self.loaded = true }
        }
    }
    static let sample: NWBatteryInfo = {
        var i = NWBatteryInfo()
        i.cycles = 214; i.designCycles = 1000; i.healthPercent = 93; i.maxCapacity = 7980; i.designCapacity = 8579
        i.temperature = 30.2; i.percent = 78
        return i
    }()
}

struct BatteryHealthWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWBatteryModel.shared

    var body: some View {
        let info = ctx.interactive ? m.info : NWBatteryModel.sample
        Group {
            if let h = info?.healthPercent {
                nwValueTile(ctx, symbol: "heart.fill", caption: "Health", value: "\(h) %",
                            detail: info?.cycles.map { "\($0) cycles" },
                            valueColor: NWBatteryInfo.healthColor(h, base: Color.primary))
            } else {
                nwValueTile(ctx, symbol: "heart.fill", caption: "Health", value: m.loaded || !ctx.interactive ? "–" : "…",
                            detail: m.loaded ? "No battery" : nil)
            }
        }
        .nwTile(ctx, width: 1.2)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(info.flatMap { i in i.healthPercent.map { "Battery health \($0) %, \(i.cycles ?? 0) charge cycles" } } ?? "Battery health")
    }
}

struct BatteryHealthWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Details…") { ctx.openPopover() }
        Button("Refresh") { NWBatteryModel.shared.refresh() }
        Button("Open Battery Settings") { NW.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension") }
    }
}

struct BatteryHealthWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWBatteryModel.shared

    var body: some View {
        let info = ctx.interactive ? m.info : NWBatteryModel.sample
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Battery Health", symbol: "heart.fill") { if ctx.interactive { m.refresh() } }
            if let i = info {
                if let h = i.healthPercent {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(h) % of original capacity").font(.system(size: 13, weight: .semibold))
                        nwBar(Double(h) / 100, color: NWBatteryInfo.healthColor(h, base: ctx.accent), height: 6)
                        if h < 80 { Text("macOS recommends service below 80 %.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if let c = i.cycles {
                    VStack(alignment: .leading, spacing: 4) {
                        nwRow("Charge cycles", i.designCycles.map { "\(c) of \($0)" } ?? "\(c)")
                        if let d = i.designCycles, d > 0 { nwBar(Double(c) / Double(d), color: ctx.accent) }
                    }
                }
                if let m = i.maxCapacity, let d = i.designCapacity {
                    nwRow("Capacity", "\(m) of \(d) mAh")
                }
                if let t = i.temperature { nwRow("Temperature", NW.number(t) + " °C") }
                if let p = i.percent { nwRow("Charge", "\(p) %" + (i.charging ? ", charging" : (i.onAC ? ", on power" : ""))) }
            } else {
                Text(m.loaded ? "This Mac has no battery." : "Reading…").foregroundStyle(.secondary)
            }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.refresh() } }
    }
}

// MARK: - 2. CPU Cores

enum NWCores {
    /// Ticks per core: [user, system, idle, nice].
    static func read() -> [[UInt32]] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(count)).map { i in
            [CPU_STATE_USER, CPU_STATE_SYSTEM, CPU_STATE_IDLE, CPU_STATE_NICE].map { UInt32(bitPattern: info[i * stride + Int($0)]) }
        }
    }

    /// Busy fraction of each core between two readings (tick counters wrap, so subtract modularly).
    static func usage(prev: [[UInt32]], cur: [[UInt32]]) -> [Double] {
        guard prev.count == cur.count else { return [] }
        return zip(prev, cur).map { p, c in
            guard p.count == 4, c.count == 4 else { return 0 }
            let d = (0..<4).map { UInt64(c[$0] &- p[$0]) }
            let total = d.reduce(0, +)
            return total == 0 ? 0 : Double(total - d[2]) / Double(total)
        }
    }
}

final class NWCoresModel: ObservableObject {
    static let shared = NWCoresModel()
    @Published private(set) var usage: [Double] = []
    private var last: [[UInt32]] = []
    private lazy var sampler = NWSampler(interval: 2, tick: { [weak self] in self?.sample() },
                                         onStop: { [weak self] in self?.last = []; self?.usage = [] })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    private func sample() {
        let cur = NWCores.read()
        if !last.isEmpty { usage = NWCores.usage(prev: last, cur: cur) }
        last = cur
    }
    static let sample: [Double] = [0.8, 0.55, 0.3, 0.12, 0.2, 0.05, 0.9, 0.62, 0.4, 0.1, 0.15, 0.07, 0.03, 0.22, 0.5, 0.18]
}

struct CPUCoresWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWCoresModel.shared

    var body: some View {
        let s = ctx.size
        let u = ctx.interactive ? m.usage : NWCoresModel.sample
        let avg = u.isEmpty ? 0 : u.reduce(0, +) / Double(u.count)
        VStack(alignment: .leading, spacing: s * 0.05) {
            HStack(spacing: s * 0.05) {
                Image(systemName: "cpu").font(.system(size: s * 0.13, weight: .bold)).foregroundStyle(ctx.accent)
                mwCaption(u.isEmpty ? "CPU" : "\(u.count) cores", size: s)
                Spacer(minLength: 0)
                Text(u.isEmpty ? "–" : NW.percent(avg))
                    .font(.system(size: s * 0.17, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            Canvas { c, size in
                guard !u.isEmpty else { return }
                let gap: CGFloat = 1.5
                let w = max(1.5, (size.width - gap * CGFloat(u.count - 1)) / CGFloat(u.count))
                for (i, v) in u.enumerated() {
                    let x = CGFloat(i) * (w + gap)
                    c.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: w / 2),
                           with: .color(Color.primary.opacity(0.1)))
                    let h = max(w, size.height * CGFloat(min(1, v)))
                    c.fill(Path(roundedRect: CGRect(x: x, y: size.height - h, width: w, height: h), cornerRadius: w / 2),
                           with: .color(NW.load(v, warn: 0.75, bad: 0.92, base: ctx.accent)))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.vertical, s * 0.12)
        .nwTile(ctx, width: 1.8)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("CPU load per core")
    }
}

struct CPUCoresWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Cores…") { ctx.openPopover() }
        Button("Open Activity Monitor") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
    }
}

struct CPUCoresWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWCoresModel.shared

    var body: some View {
        let u = ctx.interactive ? m.usage : NWCoresModel.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("CPU Cores", symbol: "cpu")
            if u.isEmpty {
                Text("Measuring…").foregroundStyle(.secondary)
            } else {
                ForEach(u.indices, id: \.self) { i in
                    HStack(spacing: 8) {
                        Text("\(i + 1)").font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                        nwBar(u[i], color: NW.load(u[i], warn: 0.75, bad: 0.92, base: ctx.accent))
                        Text(NW.percent(u[i])).font(.system(size: 11, design: .rounded)).monospacedDigit().frame(width: 42, alignment: .trailing)
                    }
                }
            }
        }
        .nwPopover(width: 260)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 3. Memory

struct NWMemoryInfo: Equatable {
    var total: Int64 = 0
    var app: Int64 = 0
    var wired: Int64 = 0
    var compressed: Int64 = 0
    var cached: Int64 = 0
    var swapUsed: Int64 = 0
    var swapTotal: Int64 = 0
    var pressure = 1   // 1 normal, 2 warning, 4 critical (kern.memorystatus_vm_pressure_level)

    /// Same split Activity Monitor uses: Memory Used = app memory + wired + compressed.
    var used: Int64 { app + wired + compressed }
    var fraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
    var pressureText: String { pressure >= 4 ? "Critical" : (pressure >= 2 ? "Warning" : "Normal") }
    func pressureColor(_ base: Color) -> Color { pressure >= 4 ? .red : (pressure >= 2 ? .orange : base) }

    static func make(pageSize: Int64, anon: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, external: UInt64,
                     total: Int64, swapUsed: Int64, swapTotal: Int64, pressure: Int) -> NWMemoryInfo {
        var m = NWMemoryInfo()
        m.total = total
        m.app = Int64(anon > purgeable ? anon - purgeable : 0) * pageSize
        m.wired = Int64(wired) * pageSize
        m.compressed = Int64(compressed) * pageSize
        m.cached = Int64(external + purgeable) * pageSize
        m.swapUsed = swapUsed
        m.swapTotal = swapTotal
        m.pressure = pressure
        return m
    }

    static func read() -> NWMemoryInfo? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        var total: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &total, &size, nil, 0)
        var sw = xsw_usage()
        var swSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &sw, &swSize, nil, 0)
        var level: Int32 = 1
        var lSize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lSize, nil, 0)
        return make(pageSize: Int64(getpagesize()), anon: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
                    wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
                    external: UInt64(stats.external_page_count), total: Int64(total),
                    swapUsed: Int64(sw.xsu_used), swapTotal: Int64(sw.xsu_total), pressure: Int(level))
    }
}

final class NWMemoryModel: ObservableObject {
    static let shared = NWMemoryModel()
    @Published private(set) var info: NWMemoryInfo?
    private lazy var sampler = NWSampler(interval: 5, tick: { [weak self] in self?.info = NWMemoryInfo.read() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    static let sample = NWMemoryInfo(total: 25_769_803_776, app: 11_200_000_000, wired: 2_900_000_000, compressed: 3_400_000_000,
                                     cached: 6_100_000_000, swapUsed: 1_200_000_000, swapTotal: 4_000_000_000, pressure: 1)
}

struct MemoryWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWMemoryModel.shared

    var body: some View {
        let s = ctx.size
        let i = ctx.interactive ? m.info : NWMemoryModel.sample
        let color = i?.pressureColor(ctx.accent) ?? ctx.accent
        VStack(spacing: s * 0.04) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: s * 0.065)
                Circle().trim(from: 0, to: max(0.001, i?.fraction ?? 0))
                    .stroke(color, style: StrokeStyle(lineWidth: s * 0.065, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "memorychip").font(.system(size: s * 0.13)).foregroundStyle(.secondary)
            }
            .frame(width: s * 0.4, height: s * 0.4)
            VStack(spacing: 0) {
                Text(i.map { NW.bytes($0.used) } ?? "–").font(.system(size: s * 0.17, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(i.map { $0.pressureText } ?? "memory").font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(i.map { "Memory used \(NW.bytes($0.used)) of \(NW.bytes($0.total)), pressure \($0.pressureText)" } ?? "Memory")
    }
}

struct MemoryWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Breakdown…") { ctx.openPopover() }
        Button("Open Activity Monitor") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
    }
}

struct MemoryWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWMemoryModel.shared

    var body: some View {
        let i = ctx.interactive ? m.info : NWMemoryModel.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Memory", symbol: "memorychip")
            if let i {
                nwRow("Memory pressure", i.pressureText, color: i.pressureColor(Color.primary))
                nwBar(i.fraction, color: i.pressureColor(ctx.accent), height: 6)
                nwRow("Used", NW.bytes(i.used) + " of " + NW.bytes(i.total))
                Divider()
                nwRow("App memory", NW.bytes(i.app))
                nwRow("Wired", NW.bytes(i.wired))
                nwRow("Compressed", NW.bytes(i.compressed))
                nwRow("Cached files", NW.bytes(i.cached))
                Divider()
                nwRow("Swap used", i.swapTotal > 0 ? NW.bytes(i.swapUsed) + " of " + NW.bytes(i.swapTotal) : "none")
            } else {
                Text("Reading…").foregroundStyle(.secondary)
            }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 4. Thermal state

enum NWThermal {
    static func label(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal: return "Cool"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "?"
        }
    }

    static func detail(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal: return "Running normally"
        case .fair: return "Slightly warm, fans may spin up"
        case .serious: return "Performance is being reduced"
        case .critical: return "Heavily throttled, let the Mac cool down"
        @unknown default: return ""
        }
    }

    static func symbol(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal: return "thermometer.low"
        case .fair: return "thermometer.medium"
        default: return "thermometer.high"
        }
    }

    static func color(_ s: ProcessInfo.ThermalState, base: Color) -> Color {
        switch s {
        case .nominal: return base
        case .fair: return .yellow
        case .serious: return .orange
        default: return .red
        }
    }
}

/// macOS publishes the thermal state and Low Power Mode as notifications, so this never polls.
final class NWThermalModel: ObservableObject {
    static let shared = NWThermalModel()
    @Published private(set) var state = ProcessInfo.processInfo.thermalState
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var users = 0
    private var tokens: [NSObjectProtocol] = []
    private init() {}

    func acquire() {
        users += 1
        guard users == 1 else { return }
        update()
        let nc = NotificationCenter.default
        for name in [ProcessInfo.thermalStateDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.update() })
        }
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens = []
    }

    private func update() {
        state = ProcessInfo.processInfo.thermalState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

struct ThermalWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWThermalModel.shared

    var body: some View {
        let s = ctx.size
        let state = ctx.interactive ? m.state : .nominal
        let lowPower = ctx.interactive ? m.lowPower : false
        VStack(spacing: s * 0.03) {
            Image(systemName: NWThermal.symbol(state)).font(.system(size: s * 0.28, weight: .medium))
                .foregroundStyle(NWThermal.color(state, base: ctx.accent))
            Text(NWThermal.label(state)).font(.system(size: s * 0.19, weight: .semibold, design: .rounded))
            if lowPower {
                Text("Low Power").font(.system(size: s * 0.12, weight: .semibold)).foregroundStyle(.yellow)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .nwTile(ctx)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("Thermal state: \(NWThermal.label(state)). \(NWThermal.detail(state))")
    }
}

struct ThermalWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Details…") { ctx.openPopover() }
        Button("Open Battery Settings") { NW.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension") }
    }
}

struct ThermalWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWThermalModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Thermal State", symbol: NWThermal.symbol(m.state))
            nwRow("State", NWThermal.label(m.state), color: NWThermal.color(m.state, base: Color.primary))
            Text(NWThermal.detail(m.state)).font(.caption).foregroundStyle(.secondary)
            nwRow("Low Power Mode", m.lowPower ? "On" : "Off")
            Text("macOS reports a coarse state, not degrees. Exact temperatures need private sensors, so DockDock doesn't read them.")
                .font(.caption).foregroundStyle(.tertiary)
            nwAction("Open Battery Settings", symbol: "gearshape") {
                NW.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension")
            }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 5. Volumes

struct NWVolume: Identifiable, Equatable {
    var id: String { path }
    let path: String
    let name: String
    let total: Int64
    let free: Int64
    let removable: Bool

    var usedFraction: Double { total > 0 ? min(1, max(0, 1 - Double(free) / Double(total))) : 0 }
    /// Under 10 % or 10 GB free.
    var low: Bool { total > 0 && (Double(free) / Double(total) < 0.1 || free < 10_000_000_000) }

    static func read() -> [NWVolume] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeAvailableCapacityKey, .volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let free = v.volumeAvailableCapacityForImportantUsage ?? v.volumeAvailableCapacity.map(Int64.init) ?? 0
            return NWVolume(path: u.path, name: v.volumeName ?? u.lastPathComponent, total: Int64(total), free: free,
                            removable: v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false)
        }
        .sorted { ($0.path == "/" ? 0 : 1, $0.name) < ($1.path == "/" ? 0 : 1, $1.name) }
    }
}

final class NWVolumesModel: ObservableObject {
    static let shared = NWVolumesModel()
    @Published private(set) var volumes: [NWVolume] = []
    private var tokens: [NSObjectProtocol] = []
    private lazy var sampler = NWSampler(interval: 120, tick: { [weak self] in self?.refresh() })
    private var users = 0
    private init() {}

    func acquire() {
        users += 1
        if users == 1 {
            let nc = NSWorkspace.shared.notificationCenter
            for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
                tokens.append(nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.refresh() })
            }
        }
        sampler.acquire()
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        sampler.release()
        if users == 0 {
            tokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            tokens = []
        }
    }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let v = NWVolume.read()
            DispatchQueue.main.async { self.volumes = v }
        }
    }

    static let sample = [
        NWVolume(path: "/", name: "Macintosh HD", total: 494_000_000_000, free: 234_000_000_000, removable: false),
        NWVolume(path: "/Volumes/Backup", name: "Backup", total: 2_000_000_000_000, free: 120_000_000_000, removable: true),
        NWVolume(path: "/Volumes/USB", name: "USB", total: 64_000_000_000, free: 41_000_000_000, removable: true),
    ]
}

struct VolumesWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWVolumesModel.shared

    var body: some View {
        let s = ctx.size
        let all = ctx.interactive ? m.volumes : NWVolumesModel.sample
        let shown = Array(all.prefix(3))
        VStack(alignment: .leading, spacing: s * 0.06) {
            ForEach(shown) { v in
                VStack(alignment: .leading, spacing: s * 0.015) {
                    HStack(spacing: 2) {
                        Text(v.name).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(NW.bytes(v.free)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.system(size: s * 0.13, weight: .semibold, design: .rounded))
                    nwBar(v.usedFraction, color: v.low ? .red : ctx.accent, height: max(3, s * 0.05))
                }
            }
            if shown.isEmpty { Text("No volumes").font(.system(size: s * 0.15)).foregroundStyle(.secondary) }
        }
        .frame(maxHeight: .infinity)
        .nwTile(ctx, width: 1.7)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("Free space on each volume")
    }
}

struct VolumesWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Volumes…") { ctx.openPopover() }
        Button("Refresh") { NWVolumesModel.shared.refresh() }
        Button("Open Storage in System Settings") { NW.openURL("x-apple.systempreferences:com.apple.settings.Storage") }
    }
}

struct VolumesWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWVolumesModel.shared

    var body: some View {
        let all = ctx.interactive ? m.volumes : NWVolumesModel.sample
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Volumes", symbol: "externaldrive") { if ctx.interactive { m.refresh() } }
            if all.isEmpty { Text("No volumes found.").foregroundStyle(.secondary) }
            ForEach(all) { v in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: v.removable ? "externaldrive" : "internaldrive").foregroundStyle(.secondary)
                        Text(v.name).font(.system(size: 13)).lineLimit(1)
                        Spacer()
                        Button { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: v.path) } label: {
                            Image(systemName: "folder").font(.system(size: 11))
                        }
                        .buttonStyle(.plain).help("Show in Finder")
                    }
                    nwBar(v.usedFraction, color: v.low ? .red : ctx.accent)
                    Text("\(NW.bytes(v.free)) free of \(NW.bytes(v.total))").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .nwPopover(width: 300)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}
