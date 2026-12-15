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
        // Mac (network and info)
        WidgetSpec(raw: "wifi", title: "Wi-Fi", symbol: "wifi", category: "Mac", widthFactor: 1.3, hasPopover: true),
        WidgetSpec(raw: "vpn", title: "VPN", symbol: "lock.shield", category: "Controls", widthFactor: 1.3, hasPopover: true),
        WidgetSpec(raw: "localIP", title: "Local IP", symbol: "network", category: "Mac", widthFactor: 1.6, hasPopover: true),
        WidgetSpec(raw: "topProcesses", title: "Top Processes", symbol: "list.number", category: "Mac", widthFactor: 1.4, hasPopover: true),
        WidgetSpec(raw: "aboutMac", title: "About This Mac", symbol: "laptopcomputer", category: "Mac", widthFactor: 1.5, hasPopover: true),
        WidgetSpec(raw: "timeMachine", title: "Time Machine", symbol: "clock.arrow.circlepath", category: "Mac", widthFactor: 1.5, hasPopover: true),
        WidgetSpec(raw: "powerActions", title: "Sleep & Screen Saver", symbol: "moon.zzz", category: "Controls", hasPopover: true, hoverLabel: true),
        // Toggles and small tools
        WidgetSpec(raw: "hiddenFiles", title: "Hidden Files", symbol: "eye", category: "Controls", hoverLabel: true),
        WidgetSpec(raw: "desktopIcons", title: "Desktop Icons", symbol: "menubar.dock.rectangle", category: "Controls", hoverLabel: true),
        WidgetSpec(raw: "dice", title: "Dice & Coin", symbol: "dice", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "generator", title: "Generators", symbol: "wand.and.stars", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "textTools", title: "Text Tools", symbol: "textformat", category: "Files & Content", hasPopover: true, hoverLabel: true),
        // Time and everyday
        WidgetSpec(raw: "weekNumber", title: "Week Number", symbol: "calendar.badge.clock", category: "Time & Calendar"),
        WidgetSpec(raw: "moonPhase", title: "Moon Phase", symbol: "moonphase.waxing.gibbous", category: "Time & Calendar", widthFactor: 1.3, hasPopover: true),
        WidgetSpec(raw: "macTips", title: "Mac Tips", symbol: "lightbulb", category: "Productivity", widthFactor: 2, hasPopover: true),
        WidgetSpec(raw: "counter", title: "Counter", symbol: "plus.circle", category: "Productivity", hoverLabel: true),
        WidgetSpec(raw: "eyeBreak", title: "Eye Break", symbol: "eye", category: "Productivity", hoverLabel: true),
        WidgetSpec(raw: "focus", title: "Focus", symbol: "moon.fill", category: "Controls", widthFactor: 1.2),
    ] + NewWidgets5.specs + AppWidgets.specs   // NewWidgets5-7.swift, AppWidgets*.swift

    @ViewBuilder static func view(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidget(ctx: ctx)
        case "cpuCores": CPUCoresWidget(ctx: ctx)
        case "memory": MemoryWidget(ctx: ctx)
        case "thermal": ThermalWidget(ctx: ctx)
        case "volumes": VolumesWidget(ctx: ctx)
        case "powerActions": PowerActionsWidget(ctx: ctx)
        case "hiddenFiles": HiddenFilesWidget(ctx: ctx)
        case "desktopIcons": DesktopIconsWidget(ctx: ctx)
        case "dice": DiceWidget(ctx: ctx)
        case "generator": GeneratorWidget(ctx: ctx)
        case "textTools": TextToolsWidget(ctx: ctx)
        case "weekNumber": WeekNumberWidget(ctx: ctx)
        case "moonPhase": MoonPhaseWidget(ctx: ctx)
        case "macTips": MacTipsWidget(ctx: ctx)
        case "counter": CounterWidget(ctx: ctx)
        case "eyeBreak": EyeBreakWidget(ctx: ctx)
        case "focus": FocusWidget(ctx: ctx)
        case "timeMachine": TimeMachineWidget(ctx: ctx)
        case "aboutMac": AboutMacWidget(ctx: ctx)
        case "topProcesses": TopProcessesWidget(ctx: ctx)
        case "localIP": LocalIPWidget(ctx: ctx)
        case "vpn": VPNWidget(ctx: ctx)
        case "wifi": WifiWidget(ctx: ctx)
        default: NewWidgets5.view(raw, ctx: ctx)
        }
    }

    @ViewBuilder static func menu(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidgetMenu(ctx: ctx)
        case "cpuCores": CPUCoresWidgetMenu(ctx: ctx)
        case "memory": MemoryWidgetMenu(ctx: ctx)
        case "thermal": ThermalWidgetMenu(ctx: ctx)
        case "volumes": VolumesWidgetMenu(ctx: ctx)
        case "powerActions": PowerActionsWidgetMenu(ctx: ctx)
        case "hiddenFiles": HiddenFilesWidgetMenu(ctx: ctx)
        case "desktopIcons": DesktopIconsWidgetMenu(ctx: ctx)
        case "dice": DiceWidgetMenu(ctx: ctx)
        case "generator": GeneratorWidgetMenu(ctx: ctx)
        case "textTools": TextToolsWidgetMenu(ctx: ctx)
        case "weekNumber": WeekNumberWidgetMenu(ctx: ctx)
        case "macTips": MacTipsWidgetMenu(ctx: ctx)
        case "counter": CounterWidgetMenu(ctx: ctx)
        case "eyeBreak": EyeBreakWidgetMenu(ctx: ctx)
        case "focus": FocusWidgetMenu(ctx: ctx)
        case "timeMachine": TimeMachineWidgetMenu(ctx: ctx)
        case "aboutMac": AboutMacWidgetMenu(ctx: ctx)
        case "topProcesses": TopProcessesWidgetMenu(ctx: ctx)
        case "localIP": LocalIPWidgetMenu(ctx: ctx)
        case "vpn": VPNWidgetMenu(ctx: ctx)
        case "wifi": WifiWidgetMenu(ctx: ctx)
        default: NewWidgets5.menu(raw, ctx: ctx)
        }
    }

    @ViewBuilder static func popover(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "batteryHealth": BatteryHealthWidgetPopover(ctx: ctx)
        case "cpuCores": CPUCoresWidgetPopover(ctx: ctx)
        case "memory": MemoryWidgetPopover(ctx: ctx)
        case "thermal": ThermalWidgetPopover(ctx: ctx)
        case "volumes": VolumesWidgetPopover(ctx: ctx)
        case "powerActions": PowerActionsWidgetPopover(ctx: ctx)
        case "dice": DiceWidgetPopover(ctx: ctx)
        case "generator": GeneratorWidgetPopover(ctx: ctx)
        case "textTools": TextToolsWidgetPopover(ctx: ctx)
        case "moonPhase": MoonPhaseWidgetPopover(ctx: ctx)
        case "macTips": MacTipsWidgetPopover(ctx: ctx)
        case "timeMachine": TimeMachineWidgetPopover(ctx: ctx)
        case "aboutMac": AboutMacWidgetPopover(ctx: ctx)
        case "topProcesses": TopProcessesWidgetPopover(ctx: ctx)
        case "localIP": LocalIPWidgetPopover(ctx: ctx)
        case "vpn": VPNWidgetPopover(ctx: ctx)
        case "wifi": WifiWidgetPopover(ctx: ctx)
        default: NewWidgets5.popover(raw, ctx: ctx)
        }
    }

    /// Widgets without a context menu of their own.
    static let noMenu: Set<String> = NewWidgets5.noMenu

    /// Clean up per-instance state when a widget is removed from the dock.
    static func didRemove(_ raw: String, id: UUID) {
        switch raw {
        case "dice": NWDiceModel.shared.forget(id)
        case "macTips": NWTipsModel.shared.forget(id)
        default: NewWidgets5.didRemove(raw, id: id)
        }
    }
}
