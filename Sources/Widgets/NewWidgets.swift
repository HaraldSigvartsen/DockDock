import SwiftUI

/// Registration of the widgets in NewWidgets1.swift, NewWidgets2.swift and so on. WidgetRegistry hands everything it
/// doesn't know to this index, so adding a widget here doesn't touch the older registry switches.
/// A new widget needs: a `case` in `WidgetKind` (Models.swift), a line in `specs`, and a line in each of `view`, `menu`
/// and `popover` it takes part in.
enum NewWidgets {
    static let specs: [WidgetSpec] = [
        // Mac (system health)
        WidgetSpec(raw: "batteryHealth", title: "Battery Health", symbol: "heart.fill", category: "Mac", widthFactor: 1.2, hasPopover: true),
        WidgetSpec(raw: "cpuCores", title: "CPU Cores", symbol: "cpu", category: "Mac", widthFactor: 1.8, hasPopover: true),
        WidgetSpec(raw: "memory", title: "Memory", symbol: "memorychip", category: "Mac", hasPopover: true),
        WidgetSpec(raw: "thermal", title: "Thermal State", symbol: "thermometer.medium", category: "Mac", hasPopover: true),
        WidgetSpec(raw: "volumes", title: "Volumes", symbol: "externaldrive", category: "Mac", widthFactor: 1.7, hasPopover: true),
    ]

    @ViewBuilder static func view(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidget(ctx: ctx)
        case "cpuCores": CPUCoresWidget(ctx: ctx)
        case "memory": MemoryWidget(ctx: ctx)
        case "thermal": ThermalWidget(ctx: ctx)
        case "volumes": VolumesWidget(ctx: ctx)
        default: EmptyView()
        }
    }

    @ViewBuilder static func menu(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidgetMenu(ctx: ctx)
        case "cpuCores": CPUCoresWidgetMenu(ctx: ctx)
        case "memory": MemoryWidgetMenu(ctx: ctx)
        case "thermal": ThermalWidgetMenu(ctx: ctx)
        case "volumes": VolumesWidgetMenu(ctx: ctx)
        default: EmptyView()
        }
    }

    @ViewBuilder static func popover(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidgetPopover(ctx: ctx)
        case "cpuCores": CPUCoresWidgetPopover(ctx: ctx)
        case "memory": MemoryWidgetPopover(ctx: ctx)
        case "thermal": ThermalWidgetPopover(ctx: ctx)
        case "volumes": VolumesWidgetPopover(ctx: ctx)
        default: EmptyView()
        }
    }

    /// Widgets without a context menu of their own.
    static let noMenu: Set<String> = []

    /// Clean up per-instance state when a widget is removed from the dock.
    static func didRemove(_ raw: String, id: UUID) {
        switch raw {
        default: break
        }
    }
}
