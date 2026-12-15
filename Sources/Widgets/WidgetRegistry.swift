import SwiftUI

/// Metadata for the widgets that live in Sources/Widgets/ (built against `WidgetContext`).
/// The host (`WidgetKind`, `WidgetContent`, `WidgetTile`) asks this registry instead of
/// growing its own switch statements for every new widget.
struct WidgetSpec {
    let raw: String
    let title: String
    let symbol: String
    let category: String
    var widthFactor: CGFloat = 1
    var hasPopover = false
    /// Show the regular hover label (icon-only widgets benefit, text widgets don't).
    var hoverLabel = false
}

enum WidgetRegistry {
    static let specs: [WidgetSpec] = [
        // Time & Calendar
        WidgetSpec(raw: "flipClock", title: "Flip Clock", symbol: "square.split.1x2", category: "Time & Calendar", widthFactor: 1.8),
        WidgetSpec(raw: "timer", title: "Timer", symbol: "hourglass", category: "Time & Calendar", hoverLabel: true),
        WidgetSpec(raw: "progress", title: "Progress", symbol: "percent", category: "Time & Calendar", widthFactor: 1.5),
        WidgetSpec(raw: "countdown", title: "Countdown", symbol: "flag.checkered", category: "Time & Calendar", widthFactor: 1.6),
        // Productivity
        WidgetSpec(raw: "reminders", title: "Reminders", symbol: "checklist", category: "Productivity", widthFactor: 1.4, hasPopover: true),
        WidgetSpec(raw: "notes", title: "Note", symbol: "note.text", category: "Productivity", widthFactor: 1.8, hasPopover: true),
        WidgetSpec(raw: "bookmarks", title: "Bookmarks", symbol: "bookmark", category: "Productivity", hasPopover: true, hoverLabel: true),
        // Mac
        WidgetSpec(raw: "colorPicker", title: "Color Picker", symbol: "eyedropper", category: "Mac", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "keepAwake", title: "Keep Awake", symbol: "cup.and.saucer", category: "Controls", hoverLabel: true),
        WidgetSpec(raw: "quickActions", title: "Quick Actions", symbol: "switch.2", category: "Controls", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "network", title: "Network", symbol: "arrow.up.arrow.down", category: "Mac", widthFactor: NetworkWidget.widthFactor),
        WidgetSpec(raw: "disk", title: "Storage", symbol: "internaldrive", category: "Mac"),
        // More widgets (MoreWidgets.swift, MoreWidgets2.swift)
        WidgetSpec(raw: "monthCalendar", title: "Month Calendar", symbol: "calendar", category: "Time & Calendar", widthFactor: 1.5, hasPopover: true),
        WidgetSpec(raw: "timeZones", title: "Time Zones", symbol: "globe.europe.africa", category: "Time & Calendar", widthFactor: 1.7),
        WidgetSpec(raw: "sunTimes", title: "Sun Times", symbol: "sunrise", category: "Time & Calendar", widthFactor: 1.5),
        WidgetSpec(raw: "todo", title: "To-Do List", symbol: "checklist.checked", category: "Productivity", widthFactor: 1.6, hasPopover: true),
        WidgetSpec(raw: "quoteOfDay", title: "Quote of the Day", symbol: "quote.opening", category: "Productivity", widthFactor: 2.4, hasPopover: true),
        WidgetSpec(raw: "cryptoTicker", title: "Crypto Ticker", symbol: "bitcoinsign.circle", category: "Productivity", widthFactor: 1.4),
        WidgetSpec(raw: "shortcuts", title: "Shortcuts", symbol: "bolt.fill", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "uptime", title: "Uptime", symbol: "power", category: "Mac", widthFactor: 1.3),
        WidgetSpec(raw: "btBatteries", title: "Bluetooth Batteries", symbol: "computermouse", category: "Mac", widthFactor: 1.2, hasPopover: true),
        // Files & Content
        WidgetSpec(raw: "fileShelf", title: "File Shelf", symbol: "tray", category: "Files & Content", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "recentFile", title: "Recent File", symbol: "photo.on.rectangle.angled", category: "Files & Content", hoverLabel: true),
        WidgetSpec(raw: "emoji", title: "Emoji", symbol: "face.smiling", category: "Files & Content", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "converter", title: "Converter", symbol: "arrow.left.arrow.right", category: "Files & Content", hasPopover: true, hoverLabel: true),
        // Work & AI
        WidgetSpec(raw: "outlook", title: "Outlook", symbol: "envelope.badge", category: "Work & AI", widthFactor: 2.6, hasPopover: true),
        WidgetSpec(raw: "aiAgents", title: "AI Agents", symbol: "square.grid.2x2", category: "Work & AI", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "askAI", title: "Ask AI", symbol: "sparkles", category: "Work & AI", hasPopover: true, hoverLabel: true),
        // Controls (ControlWidgets.swift)
        WidgetSpec(raw: "micMute", title: "Mic Mute", symbol: "mic.slash", category: "Controls", hoverLabel: true),
        WidgetSpec(raw: "soundDevices", title: "Sound Devices", symbol: "headphones", category: "Controls", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "showDesktop", title: "Show Desktop", symbol: "macwindow.on.rectangle", category: "Controls", hoverLabel: true),
        WidgetSpec(raw: "eject", title: "Eject", symbol: "eject", category: "Controls", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "inputSource", title: "Keyboard Layout", symbol: "keyboard", category: "Controls", hoverLabel: true),
        // Everyday helpers (EverydayWidgets.swift)
        WidgetSpec(raw: "calculator", title: "Calculator", symbol: "plus.forwardslash.minus", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "snippets", title: "Snippets", symbol: "text.quote", category: "Productivity", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "qrCode", title: "QR Code", symbol: "qrcode", category: "Files & Content", hasPopover: true, hoverLabel: true),
        WidgetSpec(raw: "speedTest", title: "Internet Speed", symbol: "gauge.with.dots.needle.67percent", category: "Mac", widthFactor: SpeedTestWidget.widthFactor),
        // Windows (MinimisedWidget.swift)
        WidgetSpec(raw: "minimised", title: "Minimised Windows", symbol: "dock.arrow.down.rectangle", category: "Controls", hasPopover: true, hoverLabel: true),
    ] + NewWidgets.specs   // NewWidgets*.swift

    private static let byRaw: [String: WidgetSpec] = Dictionary(specs.map { ($0.raw, $0) }, uniquingKeysWith: { first, _ in first })   // a duplicate raw name must not trap at launch
    static func spec(_ raw: String) -> WidgetSpec? { byRaw[raw] }
    static func has(_ raw: String) -> Bool { byRaw[raw] != nil }

    @ViewBuilder static func view(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "flipClock": FlipClockWidget(ctx: ctx)
        case "timer": TimerWidget(ctx: ctx)
        case "progress": ProgressWidget(ctx: ctx)
        case "countdown": CountdownWidget(ctx: ctx)
        case "reminders": RemindersWidget(ctx: ctx)
        case "notes": NotesWidget(ctx: ctx)
        case "bookmarks": BookmarksWidget(ctx: ctx)
        case "colorPicker": ColorPickerWidget(ctx: ctx)
        case "keepAwake": KeepAwakeWidget(ctx: ctx)
        case "quickActions": QuickActionsWidget(ctx: ctx)
        case "network": NetworkWidget(ctx: ctx)
        case "disk": DiskWidget(ctx: ctx)
        case "fileShelf": FileShelfWidget(ctx: ctx)
        case "recentFile": RecentFileWidget(ctx: ctx)
        case "emoji": EmojiWidget(ctx: ctx)
        case "converter": ConverterWidget(ctx: ctx)
        case "outlook": OutlookWidget(ctx: ctx)
        case "aiAgents": AIAgentsWidget(ctx: ctx)
        case "askAI": AskAIWidget(ctx: ctx)
        case "monthCalendar": MonthCalendarWidget(ctx: ctx)
        case "timeZones": TimeZonesWidget(ctx: ctx)
        case "sunTimes": SunTimesWidget(ctx: ctx)
        case "todo": TodoWidget(ctx: ctx)
        case "quoteOfDay": QuoteOfDayWidget(ctx: ctx)
        case "cryptoTicker": CryptoTickerWidget(ctx: ctx)
        case "shortcuts": ShortcutsWidget(ctx: ctx)
        case "uptime": UptimeWidget(ctx: ctx)
        case "btBatteries": BluetoothBatteriesWidget(ctx: ctx)
        case "micMute": MicMuteWidget(ctx: ctx)
        case "soundDevices": SoundDevicesWidget(ctx: ctx)
        case "showDesktop": ShowDesktopWidget(ctx: ctx)
        case "eject": EjectWidget(ctx: ctx)
        case "inputSource": InputSourceWidget(ctx: ctx)
        case "calculator": CalculatorWidget(ctx: ctx)
        case "snippets": SnippetsWidget(ctx: ctx)
        case "qrCode": QRCodeWidget(ctx: ctx)
        case "speedTest": SpeedTestWidget(ctx: ctx)
        case "minimised": MinimisedWidget(ctx: ctx)
        default: NewWidgets.view(raw, ctx: ctx)
        }
    }

    /// The widget's own context-menu items (no trailing divider).
    @ViewBuilder static func menu(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "timer": TimerWidgetMenu(ctx: ctx)
        case "progress": ProgressWidgetMenu(ctx: ctx)
        case "countdown": CountdownWidgetMenu(ctx: ctx)
        case "reminders": RemindersWidgetMenu(ctx: ctx)
        case "notes": NotesWidgetMenu(ctx: ctx)
        case "bookmarks": BookmarksWidgetMenu(ctx: ctx)
        case "colorPicker": ColorPickerWidgetMenu(ctx: ctx)
        case "keepAwake": KeepAwakeWidgetMenu(ctx: ctx)
        case "quickActions": QuickActionsWidgetMenu(ctx: ctx)
        case "network": NetworkWidgetMenu(ctx: ctx)
        case "disk": DiskWidgetMenu(ctx: ctx)
        case "fileShelf": FileShelfWidgetMenu(ctx: ctx)
        case "recentFile": RecentFileWidgetMenu(ctx: ctx)
        case "outlook": OutlookWidgetMenu(ctx: ctx)
        case "aiAgents": AIAgentsWidgetMenu(ctx: ctx)
        case "askAI": AskAIWidgetMenu(ctx: ctx)
        case "monthCalendar": MonthCalendarWidgetMenu(ctx: ctx)
        case "timeZones": TimeZonesWidgetMenu(ctx: ctx)
        case "sunTimes": SunTimesWidgetMenu(ctx: ctx)
        case "todo": TodoWidgetMenu(ctx: ctx)
        case "quoteOfDay": QuoteOfDayWidgetMenu(ctx: ctx)
        case "cryptoTicker": CryptoTickerWidgetMenu(ctx: ctx)
        case "shortcuts": ShortcutsWidgetMenu(ctx: ctx)
        case "btBatteries": BluetoothBatteriesWidgetMenu(ctx: ctx)
        case "micMute": MicMuteWidgetMenu(ctx: ctx)
        case "soundDevices": SoundDevicesWidgetMenu(ctx: ctx)
        case "showDesktop": ShowDesktopWidgetMenu(ctx: ctx)
        case "eject": EjectWidgetMenu(ctx: ctx)
        case "inputSource": InputSourceWidgetMenu(ctx: ctx)
        case "calculator": CalculatorWidgetMenu(ctx: ctx)
        case "snippets": SnippetsWidgetMenu(ctx: ctx)
        case "speedTest": SpeedTestWidgetMenu(ctx: ctx)
        case "minimised": MinimisedWidgetMenu(ctx: ctx)
        default: NewWidgets.menu(raw, ctx: ctx)
        }
    }

    private static let noMenu: Set<String> = ["flipClock", "emoji", "converter", "uptime", "qrCode"]
    static func hasMenu(_ raw: String) -> Bool { has(raw) && !noMenu.contains(raw) && !NewWidgets.noMenu.contains(raw) }

    /// Widgets that start their own drag (dragging a file out) and so can't be reordered by dragging.
    static func ownsDrag(_ raw: String) -> Bool { raw == "recentFile" || AppWidgets.ownsDrag.contains(raw) }

    @ViewBuilder static func popover(_ raw: String, ctx: WidgetContext) -> some View {
        switch raw {
        case "reminders": RemindersWidgetPopover(ctx: ctx)
        case "notes": NotesWidgetPopover(ctx: ctx)
        case "bookmarks": BookmarksWidgetPopover(ctx: ctx)
        case "colorPicker": ColorPickerWidgetPopover(ctx: ctx)
        case "quickActions": QuickActionsWidgetPopover(ctx: ctx)
        case "fileShelf": FileShelfWidgetPopover(ctx: ctx)
        case "emoji": EmojiWidgetPopover(ctx: ctx)
        case "converter": ConverterWidgetPopover(ctx: ctx)
        case "outlook": OutlookWidgetPopover(ctx: ctx)
        case "aiAgents": AIAgentsWidgetPopover(ctx: ctx)
        case "askAI": AskAIWidgetPopover(ctx: ctx)
        case "monthCalendar": MonthCalendarWidgetPopover(ctx: ctx)
        case "todo": TodoWidgetPopover(ctx: ctx)
        case "quoteOfDay": QuoteOfDayWidgetPopover(ctx: ctx)
        case "shortcuts": ShortcutsWidgetPopover(ctx: ctx)
        case "btBatteries": BluetoothBatteriesWidgetPopover(ctx: ctx)
        case "soundDevices": SoundDevicesWidgetPopover(ctx: ctx)
        case "eject": EjectWidgetPopover(ctx: ctx)
        case "calculator": CalculatorWidgetPopover(ctx: ctx)
        case "snippets": SnippetsWidgetPopover(ctx: ctx)
        case "qrCode": QRCodeWidgetPopover(ctx: ctx)
        case "minimised": MinimisedWidgetPopover(ctx: ctx)
        default: NewWidgets.popover(raw, ctx: ctx)
        }
    }

    /// Clean up per-instance state when a widget is removed from the dock.
    static func didRemove(_ raw: String, id: UUID) {
        switch raw {
        case "notes": NotesWidgetModel.shared.delete(id)
        case "askAI": AskAIWidgetModel.shared.forget(id)
        case "todo": MWTodoModel.shared.forget(id)
        case "btBatteries": MWBluetoothModel.shared.unwatch(id)
        case "cryptoTicker": MWCryptoModel.shared.unwatch(id)
        case "snippets": EWSnippetsModel.shared.forget(id)
        case "calculator": EWCalcModel.shared.input[id] = nil
        case "qrCode": EWQRModel.shared.text[id] = nil
        default: NewWidgets.didRemove(raw, id: id)
        }
    }
}
