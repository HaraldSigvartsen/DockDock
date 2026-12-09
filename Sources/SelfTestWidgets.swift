import AppKit
import SwiftUI

/// Self-test checks for the widgets in Sources/Widgets/NewWidgets*.swift. Called from `SelfTest.run`; add checks here,
/// not in SelfTest.swift. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestWidgets {
    static func run(_ check: (Bool, String) -> Void) {
        registration(check)
        rendering(check)
        slice1(check)
    }

    /// Every new widget has a unique id, a name, a known category, a WidgetKind case and a view for each part it declares.
    private static func registration(_ check: (Bool, String) -> Void) {
        let specs = NewWidgets.specs
        let raws = specs.map(\.raw)
        check(Set(raws).count == raws.count && Set(raws).isDisjoint(with: Set(WidgetRegistry.specs.dropLast(specs.count).map(\.raw))),
              "the new widgets have unique ids (\(raws.count) of them)")
        check(specs.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty && WidgetKind.categories.contains($0.category) },
              "every new widget has a name, a symbol and one of the known categories")
        check(specs.allSatisfy { WidgetKind(rawValue: $0.raw) != nil && WidgetKind(rawValue: $0.raw)?.spec != nil },
              "every new widget has a WidgetKind case that finds its registry entry")
        check(Set(WidgetKind.allCases.map(\.rawValue)).count == WidgetKind.allCases.count, "widget kinds are unique")
        check(specs.allSatisfy { $0.widthFactor >= 1 && $0.widthFactor <= 3 }, "new widgets are between 1x and 3x the icon width")
    }

    /// Tile and popover of every new widget render in gallery-preview mode (no timers, no processes, no prompts).
    private static func rendering(_ check: (Bool, String) -> Void) {
        MainActor.assumeIsolated {
            var bad: [String] = []
            for spec in NewWidgets.specs {
                var item = DockItem(kind: .widget)
                item.widget = WidgetKind(rawValue: spec.raw)
                let ctx = WidgetContext(item: item, size: 56, tiles: true, accent: .blue, interactive: false, openPopover: {}, closePopover: {})
                let tile = ImageRenderer(content: WidgetRegistry.view(spec.raw, ctx: ctx).environment(\.colorScheme, .dark))
                let w = tile.nsImage?.size.width ?? 0
                if w < 20 { bad.append(spec.raw) }
                if spec.hasPopover {
                    let pop = ImageRenderer(content: WidgetRegistry.popover(spec.raw, ctx: ctx))
                    if (pop.nsImage?.size.height ?? 0) < 20 { bad.append(spec.raw + " popover") }
                }
            }
            check(bad.isEmpty, "every new widget renders its tile and popover without crashing \(bad)")
        }
    }

    // MARK: Slice 1: Battery Health, CPU Cores, Memory, Thermal State, Volumes

    private static func slice1(_ check: (Bool, String) -> Void) {
        let apple: [String: Any] = ["CycleCount": 214, "DesignCycleCount9C": 1000, "MaxCapacity": 100, "CurrentCapacity": 78,
                                    "ExternalConnected": true, "IsCharging": false,
                                    "BatteryData": ["DesignCapacity": 8579, "AppleRawMaxCapacity": 7980, "NominalChargeCapacity": 9047]]
        let a = NWBatteryInfo.parse(apple)
        check(a.cycles == 214 && a.designCycles == 1000 && a.healthPercent == 93 && a.percent == 78 && a.onAC && !a.charging,
              "battery health reads cycles and capacity from the Apple Silicon layout (\(a.healthPercent ?? -1) %)")
        let intel: [String: Any] = ["CycleCount": 500, "DesignCapacity": 6000, "MaxCapacity": 4500, "CurrentCapacity": 3000, "Temperature": 3120]
        let i = NWBatteryInfo.parse(intel)
        check(i.healthPercent == 75 && i.temperature == 31.2 && i.cycles == 500, "battery health reads the Intel layout and the temperature")
        let fresh: [String: Any] = ["BatteryData": ["DesignCapacity": 5000, "AppleRawMaxCapacity": 5200]]
        check(NWBatteryInfo.parse(fresh).healthPercent == 100 && NWBatteryInfo.parse([:]).healthPercent == nil,
              "battery health is capped at 100 % and missing data stays empty")
        check(NWBatteryInfo.healthColor(90, base: .blue) == .blue && NWBatteryInfo.healthColor(75, base: .blue) == .orange
              && NWBatteryInfo.healthColor(50, base: .blue) == .red, "battery health turns orange below 80 % and red below 60 %")

        let prev: [[UInt32]] = [[100, 50, 850, 0], [0, 0, 1000, 0], [UInt32.max - 9, 0, 0, 0]]
        let cur: [[UInt32]] = [[200, 100, 900, 0], [0, 0, 1100, 0], [10, 0, 0, 0]]
        let u = NWCores.usage(prev: prev, cur: cur)
        check(u.count == 3 && abs(u[0] - 0.75) < 1e-9 && u[1] == 0 && u[2] == 1, "per-core load comes from tick deltas, idle cores read 0 and wrapped counters still work")
        check(NWCores.usage(prev: prev, cur: [cur[0]]).isEmpty, "per-core load is empty when the core count changes between readings")
        let live = NWCores.read()
        check(!live.isEmpty && live.allSatisfy { $0.count == 4 }, "this Mac reports its CPU cores (\(live.count))")

        let mem = NWMemoryInfo.make(pageSize: 16384, anon: 1000, purgeable: 100, wired: 200, compressed: 300, external: 400,
                                    total: 16384 * 4000, swapUsed: 5, swapTotal: 10, pressure: 2)
        check(mem.app == 900 * 16384 && mem.used == 1400 * 16384 && mem.cached == 500 * 16384 && abs(mem.fraction - 0.35) < 1e-9
              && mem.pressureText == "Warning", "memory is split the way Activity Monitor does it")
        check(NWMemoryInfo.make(pageSize: 4096, anon: 10, purgeable: 50, wired: 0, compressed: 0, external: 0, total: 0, swapUsed: 0, swapTotal: 0, pressure: 4).app == 0
              && NWMemoryInfo().fraction == 0, "memory figures never go negative and an empty reading has no fraction")
        if let live = NWMemoryInfo.read() {
            check(live.total > 0 && live.used > 0 && live.used <= live.total, "this Mac's memory reading is plausible (\(NW.bytes(live.used)) of \(NW.bytes(live.total)))")
        } else {
            check(false, "this Mac's memory can be read")
        }

        check(NWThermal.label(.nominal) == "Cool" && NWThermal.label(.critical) == "Critical" && NWThermal.color(.serious, base: .blue) == .orange
              && NWThermal.symbol(.fair) == "thermometer.medium", "thermal states have labels, colours and symbols")

        let big = NWVolume(path: "/", name: "A", total: 1_000_000_000_000, free: 250_000_000_000, removable: false)
        let small = NWVolume(path: "/Volumes/B", name: "B", total: 64_000_000_000, free: 5_000_000_000, removable: true)
        check(abs(big.usedFraction - 0.75) < 1e-9 && !big.low && small.low && NWVolume(path: "x", name: "x", total: 0, free: 0, removable: false).usedFraction == 0,
              "volumes know their used share and warn below 10 % or 10 GB free")
        let vols = NWVolume.read()
        check(vols.contains { $0.path == "/" } && vols.first?.path == "/", "the startup volume is listed first (\(vols.count) volumes)")
        check(NW.bytes(512) == "512 B" && NW.bytes(1_500_000) == "2 MB" && NW.bytes(234_000_000_000) == "234 GB" && NW.bytes(1_200_000_000_000) == "1.2 TB"
              && NW.bytes(-5) == "0 B" && NW.percent(0.456) == "46 %" && NW.percent(2) == "100 %"
              && NW.ago(30) == "just now" && NW.ago(300) == "5 min ago" && NW.ago(7200) == "2 h ago" && NW.ago(3 * 86400) == "3 d ago",
              "byte, percent and time-ago formatters")
        let sampler = NWSampler(interval: 60, tick: {})
        sampler.acquire(); sampler.acquire(); sampler.release()
        let still = sampler.isRunning
        sampler.release(); sampler.release()
        check(still && !sampler.isRunning, "a shared sampler runs until the last widget leaves and then stops (idle stays idle)")
    }
}
