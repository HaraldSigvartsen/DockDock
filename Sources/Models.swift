import AppKit
import Foundation

// MARK: - Dock items

enum DockItemKind: String, Codable { case app, folder, widget, separator }

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case clock, analogClock, worldClock, date, nextEvent, weather
    case pomodoro, stopwatch, water
    case battery, stats, volume, darkMode, screenshot, clipboard, nowPlaying
    case trash
    // Add-on widgets in Sources/Widgets/ (metadata lives in WidgetRegistry)
    case flipClock, timer, progress, countdown
    case reminders, notes, bookmarks
    case colorPicker, keepAwake, quickActions, network, disk
    case fileShelf, recentFile, emoji, converter
    case outlook, aiAgents, askAI
    case monthCalendar, timeZones, sunTimes, todo, quoteOfDay, cryptoTicker, shortcuts, uptime, btBatteries
    case micMute, soundDevices, showDesktop, eject, inputSource, calculator, snippets, qrCode, speedTest, minimised
    // Widgets in NewWidgets*.swift (registered in NewWidgets.swift)
    case batteryHealth, cpuCores, memory, thermal, volumes
    case wifi, vpn, localIP, topProcesses, aboutMac, timeMachine, powerActions
    case hiddenFiles, desktopIcons, dice, generator, textTools
    case weekNumber, moonPhase, macTips, counter, eyeBreak, focus
    // Widgets in NewWidgets5-7.swift (registered in NewWidgets5.swift)
    case ringClock, pixelClock, overlapClock, yearDots, forecast, binaryClock, weekStrip, wind, agenda
    case cpuGraph, memGraph, netGraph
    case posture, breathe, habits, metronome, soundscape, quickSearch
    // Widgets for the apps people use (Sources/Widgets/AppWidgets*.swift, registered in AppWidgets.swift)
    case appBadge, unreadHub, appGrid, workday
    case appTime, appMemory, devPorts, onAir
    case screenshotShelf, downloads, recentDocs, timesheet
    var id: String { rawValue }

    /// Registry entry for add-on widgets (nil for the built-in ones).
    var spec: WidgetSpec? { WidgetRegistry.spec(rawValue) }

    var title: String {
        if let spec { return spec.title }
        switch self {
        case .clock: return "Clock"
        case .analogClock: return "Analog Clock"
        case .worldClock: return "World Clock"
        case .date: return "Date"
        case .nextEvent: return "Next Meeting"
        case .weather: return "Weather"
        case .pomodoro: return "Pomodoro"
        case .stopwatch: return "Stopwatch"
        case .water: return "Drink Water"
        case .battery: return "Battery"
        case .stats: return "CPU & RAM"
        case .volume: return "Volume"
        case .darkMode: return "Dark Mode"
        case .screenshot: return "Screenshot"
        case .clipboard: return "Clipboard"
        case .nowPlaying: return "Now Playing"
        case .trash: return "Trash"
        default: return rawValue
        }
    }

    var symbol: String {
        if let spec { return spec.symbol }
        switch self {
        case .clock: return "clock"
        case .analogClock: return "clock.circle"
        case .worldClock: return "globe"
        case .date: return "calendar"
        case .nextEvent: return "calendar.badge.clock"
        case .weather: return "cloud.sun"
        case .pomodoro: return "timer"
        case .stopwatch: return "stopwatch"
        case .water: return "drop"
        case .battery: return "battery.75percent"
        case .stats: return "cpu"
        case .volume: return "speaker.wave.2"
        case .darkMode: return "circle.lefthalf.filled"
        case .screenshot: return "camera.viewfinder"
        case .clipboard: return "doc.on.clipboard"
        case .nowPlaying: return "play.circle"
        case .trash: return "trash"
        default: return "square"
        }
    }

    var category: String {
        if let spec { return spec.category }
        switch self {
        case .clock, .analogClock, .worldClock, .date, .nextEvent, .weather: return "Time & Calendar"
        case .pomodoro, .stopwatch, .water: return "Productivity"
        case .volume, .darkMode: return "Controls"
        case .battery, .stats, .screenshot, .nowPlaying: return "Mac"
        case .clipboard, .trash: return "Files & Content"
        default: return "Other"
        }
    }

    static var categories: [String] { ["Work & AI", "Time & Calendar", "Productivity", "Controls", "Mac", "Files & Content"] }

    var widthFactor: CGFloat {
        if let spec { return spec.widthFactor }
        switch self {
        case .clock, .worldClock: return 1.6
        case .nextEvent: return 2.6
        case .nowPlaying: return 3
        case .weather: return 1.4
        case .stats: return 1.3
        default: return 1
        }
    }
}

struct DockItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: DockItemKind
    var path: String?
    var widget: WidgetKind?
    var config: [String: String]?
    /// Folders only: how the folder opens and how it is sorted (nil = Automatic, Date Added). Optional so a
    /// config.json from before stacks still decodes, and so untouched folders stay as they were in the file.
    var stackStyle: StackStyle?
    var stackSort: StackSort?

    enum CodingKeys: String, CodingKey { case id, kind, path, widget, config, stackStyle, stackSort }

    static func app(_ path: String) -> DockItem { DockItem(kind: .app, path: path) }
    static func folder(_ path: String) -> DockItem { DockItem(kind: .folder, path: path) }
    static func widget(_ w: WidgetKind) -> DockItem { DockItem(kind: .widget, widget: w) }
    static var separator: DockItem { DockItem(kind: .separator) }
    /// A separator drawn as an empty gap instead of a line (`config["gap"] = "1"`), for grouping items.
    static var space: DockItem { DockItem(kind: .separator, config: ["gap": "1"]) }

    var isBlankSpace: Bool { kind == .separator && config?["gap"] == "1" }
    /// The slot a separator takes along the bar: a line's 9 pt, or a gap of about half an icon.
    static func separatorLength(blank: Bool, size: CGFloat) -> CGFloat { blank ? max(14, (size * 0.5).rounded()) : 9 }

    var displayName: String {
        switch kind {
        case .app, .folder:
            guard let path else { return "?" }
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            return name
        case .widget: return widget?.title ?? "Widget"
        case .separator: return isBlankSpace ? "Space" : "Separator"
        }
    }

    // Per-item appearance, written by the visual editor into `config`.

    /// `config["label"]`: replaces the hover label (nil when unset or blank).
    var customLabel: String? {
        guard let s = config?["label"]?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// `config["tint"]` ("#RRGGBB"): tints this icon (keeps its shading). Widgets use it as their accent colour.
    var tint: RGBA? { config?["tint"].flatMap { RGBA(hexString: $0) } }

    /// `config["saturation"]` (0…2, 1 = unchanged) and `config["brightness"]` (-0.5…0.5, 0 = unchanged):
    /// this icon's colours on top of its theme.
    var iconSaturation: Double { config?["saturation"].flatMap(Double.init).map { min(2, max(0, $0)) } ?? 1 }
    var iconBrightness: Double { config?["brightness"].flatMap(Double.init).map { min(0.5, max(-0.5, $0)) } ?? 0 }

    var iconStyle: IconStyle { IconStyle(tint: tint, saturation: iconSaturation, brightness: iconBrightness) }
}

struct Profile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [DockItem]
    enum CodingKeys: String, CodingKey { case id, name, items }
}

// Tolerant decoding for the file: an item this version can't read (a widget or kind from a newer release) is left
// out instead of failing the whole config, a missing id is made up, and wrong-typed optional fields count as unset.
extension DockItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(DockItemKind.self, forKey: .kind)
        self.init(kind: kind)
        id = c.lenient(.id, UUID())
        path = c.lenient(.path, nil)
        // A widget item whose widget this version doesn't know can't be shown: it is dropped (and the file backed up).
        widget = kind == .widget ? try c.decode(WidgetKind.self, forKey: .widget) : c.lenient(.widget, nil)
        config = c.lenient(.config, nil)
        stackStyle = c.lenient(.stackStyle, nil)
        stackSort = c.lenient(.stackSort, nil)
    }
}

extension Profile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.lenient(.name, "Profile"), items: c.lossyArray(.items, []))
        id = c.lenient(.id, UUID())
    }
}


// MARK: - Placement enums

/// Where a dock sits. The layout helpers that turn this into axes and directions
/// (`side`, `away`, `offset(main:away:)` …) live next to the views in DockViews.swift.
enum DockEdge: String, Codable, CaseIterable, Identifiable {
    case bottom, top, left, right, floating
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bottom: return "Bottom"
        case .top: return "Top"
        case .left: return "Left"
        case .right: return "Right"
        case .floating: return "Floating"
        }
    }
    /// Items run top-to-bottom (left and right docks) instead of left-to-right.
    var isVertical: Bool { self == .left || self == .right }
    /// Older name: true when icons grow upwards (bottom and floating docks). Vertical docks grow
    /// sideways, so new code should use `away` instead.
    var growsUp: Bool { self == .bottom || self == .floating }
    /// The edge a duplicate goes to so it doesn't cover the original.
    var opposite: DockEdge {
        switch self {
        case .bottom: return .top
        case .top: return .bottom
        case .left: return .right
        case .right: return .left
        case .floating: return .floating
        }
    }
}

/// What hovering over the icons does.
enum HoverEffect: String, Codable, CaseIterable, Identifiable {
    /// macOS-style cosine magnification of the icons around the pointer.
    case wave
    /// Only the icon under the pointer grows.
    case zoom
    /// Icons rise away from the edge without growing, the one under the pointer most.
    case lift
    case none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wave: return "Wave"
        case .zoom: return "Zoom"
        case .lift: return "Lift"
        case .none: return "None"
        }
    }
}

/// How a running app is marked.
enum IndicatorStyle: String, Codable, CaseIterable, Identifiable {
    case dot, line, glow, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dot: return "Dot"
        case .line: return "Line"
        case .glow: return "Glow"
        case .none: return "None"
        }
    }
}

/// How the dock appears and disappears.
enum ShowAnimation: String, Codable, CaseIterable, Identifiable {
    case slide, fade, scale
    var id: String { rawValue }
    var title: String {
        switch self {
        case .slide: return "Slide"
        case .fade: return "Fade"
        case .scale: return "Scale"
        }
    }
}

/// Icon size, magnified size and spacing in one go (Settings → Dock → Size).
enum DockSizePreset: String, CaseIterable, Identifiable {
    case small, medium, large, huge, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .huge: return "Huge"
        case .custom: return "Custom"
        }
    }
    /// (icon size, magnified size, spacing); nil for Custom.
    var values: (icon: Double, magnified: Double, spacing: Double)? {
        switch self {
        case .small: return (36, 56, 4)
        case .medium: return (50, 76, 6)
        case .large: return (64, 96, 8)
        case .huge: return (80, 120, 10)
        case .custom: return nil
        }
    }
    static var presets: [DockSizePreset] { [.small, .medium, .large, .huge] }

    /// The preset the dock's sliders match, or Custom.
    static func matching(_ d: DockConfig) -> DockSizePreset {
        presets.first { p in
            guard let v = p.values else { return false }
            return d.iconSize.rounded() == v.icon && d.magnifiedSize.rounded() == v.magnified && d.spacing.rounded() == v.spacing
        } ?? .custom
    }
}

/// Where a floating dock sits on one display: the bar's centre x and bottom y as fractions
/// of the display's visible frame, so it survives resolution changes.
struct FloatPos: Codable, Equatable {
    var x: Double
    var y: Double
    static let standard = FloatPos(x: 0.5, y: 0.12)
}

enum DockAlign: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }
    /// Left/Center/Right, or Top/Center/Bottom along a vertical (left or right) dock.
    func title(for edge: DockEdge) -> String {
        guard edge.isVertical else { return title }
        switch self {
        case .leading: return "Top"
        case .center: return "Center"
        case .trailing: return "Bottom"
        }
    }
}

enum VisibilityMode: String, Codable, CaseIterable, Identifiable {
    case always, autoHide, intellihide, manual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: return "Always visible"
        case .autoHide: return "Auto-hide (show at screen edge)"
        case .intellihide: return "Hide when a window covers it"
        case .manual: return "Hotkey only"
        }
    }
    var shortTitle: String {
        switch self {
        case .always: return "Always visible"
        case .autoHide: return "Auto-hide"
        case .intellihide: return "Hide when covered"
        case .manual: return "Hotkey only"
        }
    }
    /// Slides away and comes back when the pointer rests at the screen edge (so it needs an edge to rest at).
    var hidesAtEdge: Bool { self == .autoHide || self == .intellihide }
    /// Shown from the start (hide-when-covered hides once a window is seen over it).
    var startsVisible: Bool { self == .always || self == .intellihide }
}

enum ScreenMode: String, Codable, CaseIterable, Identifiable {
    case main, pointer, builtin, specific
    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: return "Main display (with menu bar)"
        case .pointer: return "Display with the pointer"
        case .builtin: return "Built-in Display"
        case .specific: return "Specific display"
        }
    }
}

/// Helpers for finding displays. Specific displays are remembered by their stable UUID.
enum Displays {
    static func displayID(_ s: NSScreen) -> CGDirectDisplayID {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func uuid(_ s: NSScreen) -> String? {
        guard let u = CGDisplayCreateUUIDFromDisplayID(displayID(s))?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String
    }

    static func screen(uuid: String) -> NSScreen? {
        NSScreen.screens.first { self.uuid($0) == uuid }
    }

    static var builtin: NSScreen? {
        NSScreen.screens.first { CGDisplayIsBuiltin(displayID($0)) != 0 }
    }

    static func name(_ s: NSScreen) -> String {
        if CGDisplayIsBuiltin(displayID(s)) != 0 { return "Built-in Display" }
        return s.localizedName
    }

    /// The screen a dock lives on right now; nil when its chosen display isn't connected.
    static func screen(for d: DockConfig, pointerFallback: NSScreen? = nil) -> NSScreen? {
        let screens = NSScreen.screens
        guard let first = screens.first else { return nil }
        switch d.screenMode {
        case .main: return first
        case .builtin: return builtin ?? first
        case .pointer:
            let m = NSEvent.mouseLocation
            return screens.first { NSMouseInRect(m, $0.frame, false) } ?? pointerFallback ?? first
        case .specific:
            return d.screenID.flatMap { screen(uuid: $0) }
        }
    }

    /// Short human description of where a dock lives.
    static func describe(_ d: DockConfig) -> String {
        switch d.screenMode {
        case .main: return "Main Display"
        case .pointer: return "Follows the pointer"
        case .builtin: return "Built-in Display"
        case .specific:
            if let id = d.screenID, let s = screen(uuid: id) { return name(s) }
            return (d.screenName ?? "Display") + " (not connected)"
        }
    }
}

// MARK: - One dock

/// Everything that can differ between docks: where it sits, how it looks and what it shows.
struct DockConfig: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String = "Dock"
    var enabled: Bool = true
    /// The profile (item list) this dock shows.
    var profileID: UUID?
    /// Profile strip, sideways swipe and ⌃⌥⌘1–9 may change this dock's profile.
    var allowProfileSwitch: Bool = true

    // Placement
    var screenMode: ScreenMode = .main
    var screenID: String?
    var screenName: String?
    var edge: DockEdge = .bottom
    var align: DockAlign = .center
    var distance: Double = 6
    /// Floating docks: saved position per display (display UUID -> position).
    var floatPositions: [String: FloatPos] = [:]

    // Visibility
    var visibility: VisibilityMode = .autoHide
    var showDelay: Double = 0
    var hideDelay: Double = 0.35
    var triggerSize: Double = 3
    var showEdgeHint: Bool = false
    /// While always visible at a screen edge, windows that fill or snap to that edge end just before the
    /// Dock, like with the macOS Dock (see WindowClearance.swift).
    var keepWindowsClear: Bool = true

    // Appearance
    var theme: Theme = Theme.presets[0]
    var iconSize: Double = 50
    var spacing: Double = 6
    /// Extra room around widgets, on top of `spacing` (Compact / Normal / Roomy).
    var widgetSpacing: WidgetSpacing = .normal
    var magnification: Bool = true
    var magnifiedSize: Double = 76
    var showLabels: Bool = true
    /// Off by default: widgets and settings live in the menu bar icon instead.
    var showAddButton: Bool = false
    var showRunning: Bool = true

    // Hover
    /// Wave / Zoom / Lift / None. `magnification == false` (older configs) means None.
    var hoverEffect: HoverEffect = .wave
    /// Reach of the wave around the pointer, in icon sizes.
    var waveWidth: Double = 2.7
    /// How fast icons grow and settle (1 = default).
    var hoverSpeed: Double = 1

    // Indicators & animation
    var indicatorStyle: IndicatorStyle = .dot
    var bounceOnLaunch: Bool = true
    var showAnimation: ShowAnimation = .slide
    /// Speed of the show/hide animation (1 = default).
    var showAnimationSpeed: Double = 1

    init() {}

    // Tolerant decoding. The key names match the old single-dock `settings` block,
    // so the old settings decode straight into the first dock during migration.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { c.lenient(k, d) }
        let d = DockConfig()
        id = v(.id, d.id); name = v(.name, d.name); enabled = v(.enabled, d.enabled)
        profileID = v(.profileID, d.profileID); allowProfileSwitch = v(.allowProfileSwitch, d.allowProfileSwitch)
        screenMode = v(.screenMode, d.screenMode); screenID = v(.screenID, d.screenID); screenName = v(.screenName, d.screenName)
        edge = v(.edge, d.edge); align = v(.align, d.align); distance = v(.distance, d.distance)
        floatPositions = v(.floatPositions, d.floatPositions)
        visibility = v(.visibility, d.visibility); showDelay = v(.showDelay, d.showDelay)
        hideDelay = v(.hideDelay, d.hideDelay); triggerSize = v(.triggerSize, d.triggerSize)
        showEdgeHint = v(.showEdgeHint, d.showEdgeHint); keepWindowsClear = v(.keepWindowsClear, d.keepWindowsClear)
        theme = v(.theme, d.theme); iconSize = v(.iconSize, d.iconSize); spacing = v(.spacing, d.spacing)
        widgetSpacing = v(.widgetSpacing, d.widgetSpacing)
        magnification = v(.magnification, d.magnification); magnifiedSize = v(.magnifiedSize, d.magnifiedSize)
        showLabels = v(.showLabels, d.showLabels); showAddButton = v(.showAddButton, d.showAddButton)
        showRunning = v(.showRunning, d.showRunning)
        hoverEffect = v(.hoverEffect, d.hoverEffect); waveWidth = v(.waveWidth, d.waveWidth)
        hoverSpeed = v(.hoverSpeed, d.hoverSpeed)
        indicatorStyle = v(.indicatorStyle, d.indicatorStyle); bounceOnLaunch = v(.bounceOnLaunch, d.bounceOnLaunch)
        showAnimation = v(.showAnimation, d.showAnimation); showAnimationSpeed = v(.showAnimationSpeed, d.showAnimationSpeed)
    }

    var placementSummary: String {
        edge == .floating ? "\(edge.title) · \(Displays.describe(self))"
            : "\(edge.title) · \(align.title(for: edge)) · \(Displays.describe(self))"
    }

    /// The hover effect actually used (magnification switched off = None).
    var effectiveHoverEffect: HoverEffect { magnification ? hoverEffect : .none }

    /// Sets icon size, magnified size and spacing from a preset (Custom changes nothing).
    mutating func apply(_ preset: DockSizePreset) {
        guard let v = preset.values else { return }
        iconSize = v.icon
        magnifiedSize = v.magnified
        spacing = v.spacing
    }

    /// Floating docks don't hide at a screen edge, so auto-hide and hide-when-covered behave as always visible.
    var effectiveVisibility: VisibilityMode {
        edge == .floating && visibility.hidesAtEdge ? .always : visibility
    }

    /// The saved floating position on a display (or the default near the bottom centre).
    func floatPos(on screen: NSScreen?) -> FloatPos {
        floatPositions[screen.flatMap(Displays.uuid) ?? "default"] ?? .standard
    }
}

// MARK: - App context menu

/// The items a right-click on an app may show. Users pick which ones in Settings → Behavior.
enum AppMenuItem: String, Codable, CaseIterable, Identifiable {
    case title, open, closeWindows, hide, quit, forceQuit, reveal, keepRemove, dockMenu
    var id: String { rawValue }
    var title: String {
        switch self {
        case .title: return "App Name at Top"
        case .open: return "Show / Open"
        case .closeWindows: return "Close All Windows"
        case .hide: return "Hide"
        case .quit: return "Quit"
        case .forceQuit: return "Force Quit"
        case .reveal: return "Show in Finder"
        case .keepRemove: return "Keep in Dock"
        case .dockMenu: return "DockDock Menu (Profile, Theme, Widgets …)"
        }
    }
    var subtitle: String? {
        switch self {
        case .open: return "A regular click does the same"
        case .closeWindows: return "Closes the windows without quitting the app – handy for Finder"
        case .hide: return "Hold ⌥ for Hide Others"
        case .quit: return "Not shown for Finder, which can't be quit"
        case .forceQuit: return "Appears in place of Quit while you hold ⌥"
        case .reveal, .keepRemove: return "Under Options, like in the macOS Dock"
        case .dockMenu: return "Also available from the menu bar icon and by right-clicking the Dock"
        default: return nil
        }
    }
    static let defaults: [AppMenuItem] = [.closeWindows, .hide, .quit, .keepRemove]
}

// MARK: - Global settings

/// Settings shared by all docks.
struct DockSettings: Codable, Equatable {
    var customThemes: [Theme] = []
    var clickActiveToHide: Bool = false
    /// Off by default since 2.1: profiles switch from the right-click menu, ⌃⌥⌘1–9 or a sideways swipe.
    var showProfileSwitcher: Bool = false
    var scrollToSwitchProfile: Bool = true
    var dragOutToRemove: Bool = true
    var hotkeysEnabled: Bool = true
    /// Keyboard access: a global shortcut focuses a dock so arrows, Return and type-to-select work it (KeyboardAccess.swift).
    var keyboardAccess: Bool = true
    var keyboardShortcut: KeyShortcut = .default
    var replaceSystemDock: Bool = false
    var showBadges: Bool = true
    var peekOnBadge: Bool = true
    /// Off (default): a display showing a full-screen app has no dock at all, like the macOS Dock stays out of a
    /// game. On: the dock hides but slides in when the pointer rests against its screen edge.
    var showDocksInFullScreen: Bool = false
    var showMenuBarIcon: Bool = true
    /// Which items a right-click on an app shows (order is fixed by `AppMenuItem.allCases`).
    var appMenu: [AppMenuItem] = AppMenuItem.defaults
    /// Hovering over a running app shows its windows (the preview itself lives in WindowPreview.swift).
    var windowPreviews: Bool = true
    /// Seconds of hovering before the window preview appears.
    var windowPreviewDelay: Double = 1.0
    /// "Move & Resize" for a running app's windows (halves, quarters, fill, center) from its right-click menu and its
    /// window previews, inside the area the docks leave free (WindowLayout.swift). Needs Accessibility.
    var windowLayout: Bool = true
    /// ⌘-click shows an app in Finder, ⌥-click hides the app you came from, ⌘⌥-click hides all others, as on the macOS Dock.
    var modifierClicks: Bool = true
    /// Keeps the docks and their previews out of screen sharing, recordings and screenshots (NSWindow.sharingType).
    var hideFromScreenSharing: Bool = false
    /// dockdock://profile/<name> and dockdock://toggle from Shortcuts, Focus automations and scripts (URLCommands.swift).
    var allowURLCommands: Bool = true
    /// Bumped when a release changes defaults that existing configs should pick up once.
    var uiRevision: Int = DockSettings.currentRevision
    static let currentRevision = 3

    init() {}

    func appMenuHas(_ i: AppMenuItem) -> Bool { appMenu.contains(i) }

    // Tolerant decoding: missing keys keep their default, so new settings never wipe the config.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { c.lenient(k, d) }
        let d = DockSettings()
        customThemes = c.lossyArray(.customThemes, d.customThemes)
        clickActiveToHide = v(.clickActiveToHide, d.clickActiveToHide)
        showProfileSwitcher = v(.showProfileSwitcher, d.showProfileSwitcher)
        scrollToSwitchProfile = v(.scrollToSwitchProfile, d.scrollToSwitchProfile)
        dragOutToRemove = v(.dragOutToRemove, d.dragOutToRemove); hotkeysEnabled = v(.hotkeysEnabled, d.hotkeysEnabled)
        keyboardAccess = v(.keyboardAccess, d.keyboardAccess); keyboardShortcut = v(.keyboardShortcut, d.keyboardShortcut)
        replaceSystemDock = v(.replaceSystemDock, d.replaceSystemDock)
        showBadges = v(.showBadges, d.showBadges); peekOnBadge = v(.peekOnBadge, d.peekOnBadge)
        showDocksInFullScreen = v(.showDocksInFullScreen, d.showDocksInFullScreen)
        showMenuBarIcon = v(.showMenuBarIcon, d.showMenuBarIcon)
        appMenu = c.lossyArray(.appMenu, d.appMenu)
        windowPreviews = v(.windowPreviews, d.windowPreviews)
        windowPreviewDelay = v(.windowPreviewDelay, d.windowPreviewDelay)
        windowLayout = v(.windowLayout, d.windowLayout)
        modifierClicks = v(.modifierClicks, d.modifierClicks)
        hideFromScreenSharing = v(.hideFromScreenSharing, d.hideFromScreenSharing)
        allowURLCommands = v(.allowURLCommands, d.allowURLCommands)
        uiRevision = v(.uiRevision, 0)
    }
}

/// The user's own com.apple.dock values, kept while "Replace the macOS Dock" is on. A nil optional means the key was
/// not set (restoring deletes it). Every field after `launchanim` is optional so older config files still load.
struct SavedSystemDock: Codable, Equatable {
    var autohide: Bool
    var delay: Double?
    var noBouncing: Bool?
    var launchanim: Bool?
    /// Which key set was captured: nil/1 = the first four above, 2 = also the size keys below (so a nil there is a real "not set").
    var captured: Int?
    var tilesize: Double?
    var magnification: Bool?
    var showRecents: Bool?
    var showIndicators: Bool?
}

struct Config: Codable {
    var settings = DockSettings()
    var docks: [DockConfig] = []
    var profiles: [Profile]
    var savedSystemDock: SavedSystemDock?
    /// Set when this config was converted from the single-dock format (not saved).
    var migratedFromSingleDock = false

    enum CodingKeys: String, CodingKey { case settings, docks, profiles, savedSystemDock }
    private enum LegacyKeys: String, CodingKey { case activeProfile }

    init(settings: DockSettings = DockSettings(), docks: [DockConfig], profiles: [Profile], savedSystemDock: SavedSystemDock? = nil) {
        self.settings = settings
        self.docks = docks
        self.profiles = profiles
        self.savedSystemDock = savedSystemDock
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Lenient everywhere: one unreadable profile, item or dock is dropped (and counted, so the file is backed up
        // before it is rewritten) instead of failing the whole config.
        profiles = c.lossyArray(.profiles, [])
        settings = c.lenient(.settings, DockSettings())
        savedSystemDock = c.lenient(.savedSystemDock, nil)
        let d = c.lossyArray(.docks, [DockConfig]())
        if !d.isEmpty {
            docks = d
        } else {
            // Single-dock config: its placement/appearance lived in `settings` and the
            // shown profile in `activeProfile`. Turn that into the first dock.
            var dock = (try? c.decodeIfPresent(DockConfig.self, forKey: .settings)) ?? DockConfig()
            dock.id = UUID()
            dock.name = "Main Dock"
            let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
            dock.profileID = (try? legacy?.decodeIfPresent(UUID.self, forKey: .activeProfile)) ?? profiles.first?.id
            docks = [dock]
            migratedFromSingleDock = true
        }
    }
}

// MARK: - Store

final class Store: ObservableObject {
    static let shared = Store()

    @Published var config: Config {
        didSet {
            // Everything below indexes docks[0] and profiles[0]: no assignment may leave either list empty.
            if config.docks.isEmpty || config.profiles.isEmpty { config = Store.normalized(config) }
            scheduleSave()
        }
    }

    private var saveWork: DispatchWorkItem?
    /// When the first change that has not been written yet happened: a steady stream of changes (a slider drag) still saves every few seconds.
    private var pendingSince: Date?
    /// What is on disk, so an unchanged config (every quit) writes nothing.
    private var lastWritten: Data?
    private let ioLock = NSLock()
    /// Why the last save failed (disk full, folder not writable …); nil while saving works.
    @Published private(set) var saveFailure: String?
    /// Told once per launch when saving fails, so the person knows changes would be lost (main.swift shows it).
    var saveFailureHandler: ((String) -> Void)?
    private var toldAboutFailure = false

    /// `DOCKDOCK_SUPPORT_DIR` (or the older `HAVN_SUPPORT_DIR`) lets a test run use its own config folder.
    static let supportDir: URL = {
        let env = ProcessInfo.processInfo.environment
        let fm = FileManager.default
        let dir: URL
        if let custom = [env["DOCKDOCK_SUPPORT_DIR"], env["HAVN_SUPPORT_DIR"]].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            dir = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            dir = base.appendingPathComponent("DockDock", isDirectory: true)
            // Migrate data from the app's previous name (Havn) once: the config and the Note widget's notes.
            // The old folder is left in place as a backup.
            let old = base.appendingPathComponent("Havn", isDirectory: true)
            for name in ["config.json", "notes"] {
                let from = old.appendingPathComponent(name), to = dir.appendingPathComponent(name)
                if !fm.fileExists(atPath: to.path), fm.fileExists(atPath: from.path) {
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? fm.copyItem(at: from, to: to)
                }
            }
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static var configURL: URL { supportDir.appendingPathComponent("config.json") }

    private init() {
        ConfigFiles.keepBeforeVersion(Store.configURL, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        let loaded = Store.loadConfig(at: Store.configURL)
        config = loaded.config
        if loaded.needsSave { save() }
    }

    /// Fills in what a file may lack or get wrong, so nothing downstream has to cope with it: at least one enabled dock,
    /// at least one profile, every dock on an existing profile, unique ids, names of sane length, numbers inside the
    /// range the Settings sliders offer (a hand-edited or damaged file can't make an invisible, enormous or NaN-sized bar).
    static func normalized(_ cfg: Config) -> Config {
        var c = cfg
        if c.profiles.isEmpty {
            let finder = "/System/Library/CoreServices/Finder.app"
            c.profiles = [Profile(name: "Main", items: [.app(finder)])]
        }
        if c.docks.isEmpty {
            var d = DockConfig()
            d.name = "Main Dock"
            c.docks = [d]
        }
        c.makeIDsUnique()
        c.clampValues()
        for i in c.docks.indices where !c.profiles.contains(where: { $0.id == c.docks[i].profileID }) {
            c.docks[i].profileID = c.profiles[0].id
        }
        if !c.docks.contains(where: \.enabled) { c.docks[0].enabled = true }
        return c
    }

    /// Changes older configs need once, when a release moved a default (see `DockSettings.currentRevision`).
    /// True when it changed anything.
    static func applyRevisions(_ config: inout Config) -> Bool {
        if config.settings.uiRevision < 1 {
            // 1.4: settings and widgets moved from the + button to the menu bar icon.
            config.settings.showMenuBarIcon = true
            for i in config.docks.indices { config.docks[i].showAddButton = false }
        }
        if config.settings.uiRevision < 2 {
            // 2.0 (DockDock): the default names the app created in Norwegian become English.
            let names = ["Hoved": "Main", "Fokus": "Focus", "Hoveddock": "Main Dock"]
            for i in config.profiles.indices { if let n = names[config.profiles[i].name] { config.profiles[i].name = n } }
            for i in config.docks.indices { if let n = names[config.docks[i].name] { config.docks[i].name = n } }
            // Edited copies of built-in themes keep their own name, e.g. "Midnatt (endret)".
            let themeWords = ["Midnatt": "Midnight", "Solnedgang": "Sunset", "Papir": "Paper",
                              "Gjennomsiktig": "Transparent", "Monokrom": "Monochrome", "Frost lys": "Frost Light",
                              "Frost mørk": "Frost Dark", "Flytende glass": "Liquid Glass", "Mitt tema": "Custom Theme",
                              " (endret)": " (edited)"]
            func english(_ name: String) -> String {
                themeWords.reduce(name) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
            }
            for i in config.docks.indices { config.docks[i].theme.name = english(config.docks[i].theme.name) }
            for i in config.settings.customThemes.indices {
                config.settings.customThemes[i].name = english(config.settings.customThemes[i].name)
            }
        }
        if config.settings.uiRevision < 3 {
            // 2.1: the profile buttons above the Dock are hidden; the switch in Settings brings them back.
            config.settings.showProfileSwitcher = false
        }
        guard config.settings.uiRevision < DockSettings.currentRevision else { return false }
        config.settings.uiRevision = DockSettings.currentRevision
        return true
    }

    /// Reads config.json. Whatever is wrong with it, this returns a usable config, and the file as it was is kept as
    /// `config.json.bak-<date>` before anything rewrites it (damaged, partly unreadable, from a newer version, or
    /// about to be migrated).
    static func loadConfig(at url: URL, now: Date = Date()) -> ConfigLoad {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return ConfigLoad(config: defaultConfig(), needsSave: false, outcome: .fresh) }
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        if size > ConfigFiles.maxBytes {
            ConfigFiles.backUp(url, move: true, now: now)
            return ConfigLoad(config: defaultConfig(), needsSave: true, outcome: .replaced("it was far too large"))
        }
        guard let data = try? Data(contentsOf: url) else {
            if ConfigFiles.backUp(url, now: now) == nil { ConfigFiles.backUp(url, move: true, now: now) }
            return ConfigLoad(config: defaultConfig(), needsSave: true, outcome: .replaced("it couldn't be read"))
        }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            return ConfigLoad(config: defaultConfig(), needsSave: true, outcome: .replaced("it was empty"))
        }
        let (decoded, issues) = DecodeIssues.measure { try? JSONDecoder().decode(Config.self, from: data) }
        guard var cfg = decoded else {
            ConfigFiles.backUp(url, now: now)
            return ConfigLoad(config: defaultConfig(), needsSave: true, outcome: .replaced("it wasn't valid"))
        }
        var lossy = issues > 0
        if cfg.profiles.isEmpty { cfg.profiles = defaultConfig().profiles; lossy = true }
        let migrated = cfg.migratedFromSingleDock
        var out = normalized(cfg)
        let revised = applyRevisions(&out)
        if lossy || migrated || revised { ConfigFiles.backUp(url, now: now) } else { ConfigFiles.snapshotOncePerDay(url, now: now) }
        if migrated {
            // Keep the old single-dock file next to the new one, then write the new format right away.
            let old = url.deletingLastPathComponent().appendingPathComponent("config-before-docks.json")
            if !fm.fileExists(atPath: old.path) { try? fm.copyItem(at: url, to: old) }
        }
        return ConfigLoad(config: out, needsSave: lossy || migrated || revised, outcome: lossy ? .repaired : .loaded)
    }

    var settings: DockSettings {
        get { config.settings }
        set { config.settings = newValue }
    }

    static func encode(_ c: Config) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(c)
    }

    /// Writes the config now (also when a change is still waiting out its delay). Safe from any path: one write at a
    /// time, the file is replaced atomically (a crash or a full disk leaves the old one), and an unchanged config
    /// writes nothing.
    func save() {
        saveWork?.cancel()
        saveWork = nil
        pendingSince = nil
        guard let data = Store.encode(config) else { return }
        ioLock.lock()
        defer { ioLock.unlock() }
        let url = Store.configURL
        if data == lastWritten, FileManager.default.fileExists(atPath: url.path) { return }
        if let problem = ConfigFiles.write(data, to: url) {
            if saveFailure != problem { saveFailure = problem }
            if !toldAboutFailure { toldAboutFailure = true; saveFailureHandler?(problem) }
            scheduleSave(after: 60)   // keeps trying: the disk may free up, the folder may come back
        } else {
            lastWritten = data
            if saveFailure != nil { saveFailure = nil }
        }
    }

    private func scheduleSave(after delay: TimeInterval = 0.6) {
        if pendingSince == nil { pendingSince = Date() }
        saveWork?.cancel()
        // Changes that keep coming (a slider drag) still reach the disk every few seconds.
        let overdue = pendingSince.map { Date().timeIntervalSince($0) > 5 } ?? false
        let w = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (overdue ? 0 : delay), execute: w)
    }

    // MARK: Docks

    func dockConfig(_ id: UUID?) -> DockConfig? {
        guard let id else { return nil }
        return config.docks.first { $0.id == id }
    }

    func dockIndex(_ id: UUID?) -> Int {
        config.docks.firstIndex { $0.id == id } ?? 0
    }

    /// The dock with this id, or the first dock if it no longer exists.
    func dock(_ id: UUID?) -> DockConfig { config.docks[dockIndex(id)] }

    func updateDock(_ id: UUID?, _ change: (inout DockConfig) -> Void) {
        let i = dockIndex(id)
        var d = config.docks[i]
        change(&d)
        if d != config.docks[i] { config.docks[i] = d }
    }

    /// Adds a dock at a free spot (top of the main display, then other displays) with its own widget profile.
    @discardableResult
    func addDock() -> UUID {
        var c = config
        let base = c.docks.first ?? DockConfig()
        var d = DockConfig()
        d.name = uniqueDockName("Dock \(c.docks.count + 1)", in: c)
        d.theme = base.theme
        d.iconSize = 44
        d.magnifiedSize = 64
        d.showRunning = false

        // Free spot: top of the main display, then a display without a dock, then a free corner.
        let main = NSScreen.screens.first.map(Displays.displayID)
        func onMain(_ x: DockConfig) -> Bool {
            guard let main, let s = Displays.screen(for: x) else { return false }
            return Displays.displayID(s) == main
        }
        func taken(_ edge: DockEdge, _ align: DockAlign) -> Bool {
            c.docks.contains { onMain($0) && $0.edge == edge && ($0.align == align || $0.align == .center || align == .center) }
        }
        let others = NSScreen.screens.dropFirst()
        if !taken(.top, .center) {
            d.edge = .top
        } else if let s = others.first(where: { s in !c.docks.contains { $0.screenMode == .specific && $0.screenID == Displays.uuid(s) } }) {
            d.screenMode = .specific
            d.screenID = Displays.uuid(s)
            d.screenName = Displays.name(s)
        } else if let spot = [(DockEdge.bottom, DockAlign.leading), (.bottom, .trailing), (.top, .leading), (.top, .trailing),
                              (.left, .center), (.right, .center)]
                    .first(where: { !taken($0.0, $0.1) }) {
            d.edge = spot.0
            d.align = spot.1
        } else {
            d.edge = .top
            d.align = .trailing
        }

        if c.profiles.count < 9 {
            let p = Profile(name: d.name, items: [.widget(.clock), .widget(.date), .widget(.nextEvent), .separator,
                                                  .widget(.stats), .widget(.battery)])
            c.profiles.append(p)
            d.profileID = p.id
        } else {
            d.profileID = base.profileID
        }
        c.docks.append(d)
        config = c
        return d.id
    }

    /// Copies a dock (same profile and look) onto the opposite edge (or higher up, if floating) so the copy is visible.
    @discardableResult
    func duplicateDock(_ id: UUID) -> UUID {
        var d = dock(id)
        d.id = UUID()
        d.name = uniqueDockName(String((d.name + " Copy").prefix(24)), in: config)
        if d.edge == .floating {
            for (k, p) in d.floatPositions { d.floatPositions[k] = FloatPos(x: p.x, y: p.y > 0.6 ? p.y - 0.2 : p.y + 0.2) }
            if d.floatPositions.isEmpty { d.floatPositions["default"] = FloatPos(x: 0.5, y: 0.32) }
        } else {
            d.edge = d.edge.opposite
        }
        d.enabled = true
        config.docks.insert(d, at: dockIndex(id) + 1)
        return d.id
    }

    func deleteDock(_ id: UUID) {
        guard config.docks.count > 1 else { return }
        var c = config
        c.docks.removeAll { $0.id == id }
        config = Store.normalized(c)
    }

    var enabledDockCount: Int { config.docks.filter(\.enabled).count }

    private func uniqueDockName(_ name: String, in c: Config) -> String {
        var n = name, i = 2
        while c.docks.contains(where: { $0.name == n }) { n = "\(name) \(i)"; i += 1 }
        return n
    }

    // MARK: Profiles (per dock)

    func profileIndex(forDock id: UUID?) -> Int {
        let pid = dock(id).profileID
        return config.profiles.firstIndex { $0.id == pid } ?? 0
    }

    func profile(forDock id: UUID?) -> Profile { config.profiles[profileIndex(forDock: id)] }

    func setProfile(_ pid: UUID, forDock id: UUID?) {
        guard config.profiles.contains(where: { $0.id == pid }) else { return }
        updateDock(id) { $0.profileID = pid }
    }

    func switchProfile(dock id: UUID?, offset: Int) {
        let n = config.profiles.count
        guard n > 1 else { return }
        let i = (profileIndex(forDock: id) + offset + n) % n
        setProfile(config.profiles[i].id, forDock: id)
    }

    func switchProfile(dock id: UUID?, number: Int) {
        guard number >= 0, number < config.profiles.count else { return }
        setProfile(config.profiles[number].id, forDock: id)
    }

    /// Adds a profile and (optionally) shows it in a dock. Returns nil when the 9-profile limit is reached.
    @discardableResult
    func addProfile(name: String, items: [DockItem]? = nil, showIn dockID: UUID? = nil) -> UUID? {
        guard config.profiles.count < 9 else { return nil }
        var c = config
        let p = Profile(name: name, items: items ?? [.app("/System/Library/CoreServices/Finder.app")])
        c.profiles.append(p)
        if let dockID, let i = c.docks.firstIndex(where: { $0.id == dockID }) { c.docks[i].profileID = p.id }
        config = c
        return p.id
    }

    func duplicateProfile(forDock id: UUID?) {
        let src = profile(forDock: id)
        let items = src.items.map { var c = $0; c.id = UUID(); return c }
        addProfile(name: String((src.name + " Copy").prefix(24)), items: items, showIn: id)
    }

    /// Deletes the profile shown in a dock; docks that showed it fall back to a neighbour.
    func deleteProfile(forDock id: UUID?) {
        guard config.profiles.count > 1 else { return }
        var c = config
        let i = profileIndex(forDock: id)
        let removed = c.profiles.remove(at: i).id
        let fallback = c.profiles[max(0, i - 1)].id
        for j in c.docks.indices where c.docks[j].profileID == removed { c.docks[j].profileID = fallback }
        config = c
    }

    // MARK: Item ops

    func contains(appPath: String, inDock id: UUID?) -> Bool {
        let p = URL(fileURLWithPath: appPath).standardizedFileURL.path
        return profile(forDock: id).items.contains {
            $0.kind == .app && URL(fileURLWithPath: $0.path ?? "").standardizedFileURL.path == p
        }
    }

    func add(_ item: DockItem, toDock id: UUID?, before target: UUID? = nil) {
        let pi = profileIndex(forDock: id)
        var items = config.profiles[pi].items
        if let target, let i = items.firstIndex(where: { $0.id == target }) {
            items.insert(item, at: i)
        } else if let trashIdx = items.lastIndex(where: { $0.widget == .trash }), trashIdx == items.count - 1 {
            items.insert(item, at: trashIdx)
        } else {
            items.append(item)
        }
        config.profiles[pi].items = items
    }

    func addPaths(_ urls: [URL], toDock id: UUID?, before target: UUID? = nil) {
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if url.pathExtension == "app" {
                if !contains(appPath: url.path, inDock: id) { add(.app(url.path), toDock: id, before: target) }
            } else if isDir.boolValue {
                add(.folder(url.path), toDock: id, before: target)
            }
        }
    }

    /// Item ids are unique across profiles, so these find the item wherever it lives.
    func locate(_ id: UUID) -> (profile: Int, item: Int)? {
        for (p, prof) in config.profiles.enumerated() {
            if let i = prof.items.firstIndex(where: { $0.id == id }) { return (p, i) }
        }
        return nil
    }

    func updateItem(_ id: UUID, _ change: (inout DockItem) -> Void) {
        guard let loc = locate(id) else { return }
        change(&config.profiles[loc.profile].items[loc.item])
    }

    func remove(_ id: UUID) {
        guard let loc = locate(id) else { return }
        let removed = config.profiles[loc.profile].items.remove(at: loc.item)
        if let w = removed.widget { WidgetRegistry.didRemove(w.rawValue, id: removed.id) }
    }

    func move(_ id: UUID, onto target: UUID) {
        guard let from = locate(id), let to = locate(target), from.profile == to.profile, from.item != to.item else { return }
        var items = config.profiles[from.profile].items
        let item = items.remove(at: from.item)
        items.insert(item, at: to.item)
        config.profiles[from.profile].items = items
    }

    /// Moves an item dragged from another dock into this dock's profile.
    func moveItem(_ id: UUID, toDock dockID: UUID?, before target: UUID?) {
        guard let from = locate(id) else { return }
        let dest = profileIndex(forDock: dockID)
        if from.profile == dest {
            if let target { move(id, onto: target) }
            return
        }
        var c = config
        let item = c.profiles[from.profile].items.remove(at: from.item)
        var items = c.profiles[dest].items
        if let target, let i = items.firstIndex(where: { $0.id == target }) {
            items.insert(item, at: i)
        } else if let t = items.lastIndex(where: { $0.widget == .trash }), t == items.count - 1 {
            items.insert(item, at: t)
        } else {
            items.append(item)
        }
        c.profiles[dest].items = items
        config = c
    }

    // MARK: Defaults

    static func systemDockItems() -> [DockItem] {
        guard let d = UserDefaults(suiteName: "com.apple.dock") else { return [] }
        func paths(_ key: String) -> [String] {
            guard let arr = d.array(forKey: key) as? [[String: Any]] else { return [] }
            return arr.compactMap { tile -> String? in
                guard let td = tile["tile-data"] as? [String: Any],
                      let fd = td["file-data"] as? [String: Any],
                      let s = fd["_CFURLString"] as? String else { return nil }
                let url = s.hasPrefix("file://") ? URL(string: s) : URL(fileURLWithPath: s)
                guard let path = url?.path, FileManager.default.fileExists(atPath: path) else { return nil }
                return path
            }
        }
        var items = paths("persistent-apps").map { DockItem.app($0) }
        let others = paths("persistent-others").map { DockItem.folder($0) }
        if !others.isEmpty { items.append(.separator); items += others }
        return items
    }

    static func defaultConfig() -> Config {
        var apps = systemDockItems().filter { $0.kind == .app }
        if apps.isEmpty {
            apps = ["/System/Library/CoreServices/Finder.app", "/Applications/Safari.app",
                    "/System/Applications/Mail.app", "/System/Applications/Calendar.app",
                    "/System/Applications/Notes.app", "/System/Applications/Music.app",
                    "/System/Applications/System Settings.app"]
                .filter { FileManager.default.fileExists(atPath: $0) }
                .map { DockItem.app($0) }
        }
        let finder = "/System/Library/CoreServices/Finder.app"
        if !apps.contains(where: { $0.path == finder }) { apps.insert(.app(finder), at: 0) }

        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory() + "/Downloads"
        var main = apps
        main += [.separator, .widget(.clock), .widget(.date), .widget(.stats), .widget(.battery),
                 .separator, .folder(downloads), .widget(.trash)]

        let focus: [DockItem] = [.app(finder), .widget(.pomodoro), .widget(.clock), .separator, .widget(.trash)]

        let p1 = Profile(name: "Main", items: main)
        let p2 = Profile(name: "Focus", items: focus)
        var dock = DockConfig()
        dock.name = "Main Dock"
        dock.profileID = p1.id
        return Config(docks: [dock], profiles: [p1, p2])
    }
}
