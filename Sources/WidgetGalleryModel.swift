import SwiftUI

// What the widget gallery (WidgetGalleryWindow.swift) knows about each widget, and the pure logic behind it: sections,
// search, counts and the add flow. No views here, so SelfTestGallery.swift can test all of it headlessly.

/// What the sidebar lists.
enum GallerySection: Hashable {
    case all, added, new
    case category(String)

    var title: String {
        switch self {
        case .all: return "All Widgets"
        case .added: return "Added to this Dock"
        case .new: return "New"
        case .category(let c): return c
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .added: return "checkmark.circle"
        case .new: return "sparkles"
        case .category(let c):
            switch c {
            case "Work & AI": return "briefcase"
            case "Time & Calendar": return "clock"
            case "Productivity": return "checklist"
            case "Controls": return "switch.2"
            case "Mac": return "laptopcomputer"
            case "Files & Content": return "folder"
            default: return "square"
            }
        }
    }
}

/// Something a widget needs from macOS or the network, in words a person can act on.
struct WidgetNeed {
    enum Kind {
        /// macOS asks the first time (Calendars, Reminders, Automation, Full Disk Access).
        case permission
        /// Works without it; one detail needs it.
        case optional
        /// Not a macOS permission: the widget talks to a service.
        case internet
    }
    let kind: Kind
    let name: String
    let detail: String
}

struct WidgetGalleryEntry {
    /// One plain line: what it shows and what it needs.
    let blurb: String
    /// Extra words the search matches besides name and category.
    let keywords: [String]
    var need: WidgetNeed? = nil
}

enum WidgetGalleryCatalog {
    /// How many of the newest widgets "New" lists (the last cases of `WidgetKind`).
    static let newCount = 12

    // MARK: Needs (shared wording)

    private static let calendars = WidgetNeed(kind: .permission, name: "Calendars",
        detail: "macOS asks to read your calendars the first time you use it. Until you allow it, the tile says so.")
    private static let reminders = WidgetNeed(kind: .permission, name: "Reminders",
        detail: "macOS asks to read your reminders the first time you use it. Until you allow it, the tile says so.")
    private static let internet = WidgetNeed(kind: .internet, name: "Internet",
        detail: "Not a macOS permission: it fetches its data from the internet when it is on a Dock.")

    // MARK: Entries

    static let entries: [String: WidgetGalleryEntry] = [
        // Time & Calendar
        "clock": .init(blurb: "The time with the weekday and date.", keywords: ["time", "hour", "date", "digital"]),
        "analogClock": .init(blurb: "A round clock face with hour, minute and second hands.", keywords: ["time", "hands", "round"]),
        "worldClock": .init(blurb: "The time in one city you pick.", keywords: ["time zone", "city", "abroad"]),
        "date": .init(blurb: "Today's date as a calendar page.", keywords: ["day", "calendar", "today"]),
        "nextEvent": .init(blurb: "Your next meeting and how long until it starts, with a Join button for video calls.",
                           keywords: ["calendar", "meeting", "event", "zoom", "teams", "meet", "agenda"], need: calendars),
        "weather": .init(blurb: "Temperature and conditions for one city.", keywords: ["forecast", "temperature", "rain", "sun", "city"],
                         need: .init(kind: .internet, name: "Internet",
                                     detail: "Not a macOS permission: it looks the city up and fetches the weather from Open-Meteo.")),
        "flipClock": .init(blurb: "The time on flip cards that turn over.", keywords: ["clock", "time", "retro", "split-flap"]),
        "timer": .init(blurb: "A countdown timer: pick a time, start it and it counts down in the tile.", keywords: ["countdown", "alarm", "minutes", "kitchen"]),
        "progress": .init(blurb: "How far through the day, week, month or year you are.", keywords: ["percent", "year", "month", "day", "week"]),
        "countdown": .init(blurb: "The number of days left until a date you set.", keywords: ["days", "deadline", "holiday", "birthday", "event"]),
        "monthCalendar": .init(blurb: "A month grid with today marked. Click it for a bigger view.", keywords: ["calendar", "month", "dates", "week"]),
        "timeZones": .init(blurb: "The local time in several cities side by side.", keywords: ["world clock", "cities", "zones", "abroad"]),
        "sunTimes": .init(blurb: "Sunrise and sunset for one city.", keywords: ["sun", "daylight", "dawn", "dusk"],
                          need: .init(kind: .internet, name: "Internet",
                                      detail: "Not a macOS permission: it looks the city up once to find where it is.")),
        "weekNumber": .init(blurb: "The week number, day of the year and quarter.", keywords: ["iso", "calendar", "quarter"]),
        "moonPhase": .init(blurb: "Tonight's moon phase and how much of it is lit.", keywords: ["moon", "lunar", "night"]),
        // Productivity
        "pomodoro": .init(blurb: "Focus and break rounds with a ring that shows the time left.", keywords: ["focus", "work", "break", "timer", "study"]),
        "stopwatch": .init(blurb: "Start, stop and reset with a click.", keywords: ["timer", "lap", "seconds", "time"]),
        "water": .init(blurb: "Tap to log a glass of water; shows today's count against your goal.", keywords: ["drink", "hydration", "health", "glass"]),
        "reminders": .init(blurb: "Your Reminders lists in a popover, with tick boxes.", keywords: ["todo", "tasks", "lists", "apple"], need: reminders),
        "notes": .init(blurb: "A quick note that saves as you type. Stored on your Mac.", keywords: ["text", "scratch", "memo", "write"]),
        "bookmarks": .init(blurb: "Links you open often, one click each.", keywords: ["links", "websites", "urls", "favorites"]),
        "todo": .init(blurb: "A small to-do list kept in DockDock.", keywords: ["tasks", "checklist", "list", "reminders"]),
        "quoteOfDay": .init(blurb: "A new quote each day.", keywords: ["inspiration", "text", "wisdom"]),
        "cryptoTicker": .init(blurb: "The price of a coin such as Bitcoin, refreshed every couple of minutes.", keywords: ["bitcoin", "ethereum", "price", "coin", "market"],
                              need: .init(kind: .internet, name: "Internet",
                                          detail: "Not a macOS permission: it fetches prices from CoinGecko while it is on a Dock.")),
        "shortcuts": .init(blurb: "Run your Shortcuts from the Dock.", keywords: ["automation", "shortcut", "workflow", "run"]),
        "calculator": .init(blurb: "Type a sum and get the answer. Keeps a short history.", keywords: ["math", "percent", "arithmetic", "numbers"]),
        "snippets": .init(blurb: "Pieces of text you paste with one click.", keywords: ["text", "paste", "templates", "clipboard", "canned"]),
        "dice": .init(blurb: "Roll dice such as 2d6+3, or flip a coin.", keywords: ["random", "game", "coin", "d20"]),
        "generator": .init(blurb: "Makes a UUID, a password or lorem ipsum and copies it.", keywords: ["uuid", "password", "lorem", "random", "unix time"]),
        "macTips": .init(blurb: "A keyboard shortcut or tip, a new one each day.", keywords: ["learn", "shortcuts", "keyboard", "help"]),
        "counter": .init(blurb: "Tap to count up; starts again each day.", keywords: ["tally", "clicker", "number", "habit"]),
        "eyeBreak": .init(blurb: "Every 20 minutes it reminds you to look at something far away for 20 seconds.", keywords: ["20-20-20", "rest", "health", "eyes", "break"]),
        // Controls
        "volume": .init(blurb: "Shows the output volume; click to change it.", keywords: ["sound", "audio", "speaker", "mute"]),
        "darkMode": .init(blurb: "Switches the Mac between light and dark appearance.", keywords: ["appearance", "theme", "night", "light"],
                          need: .init(kind: .permission, name: "Automation",
                                      detail: "macOS asks to let DockDock control System Events the first time you click it.")),
        "keepAwake": .init(blurb: "Stops the Mac from sleeping while it is on.", keywords: ["caffeinate", "sleep", "awake", "presentation", "coffee"]),
        "quickActions": .init(blurb: "A panel of common actions: lock screen, screen saver, Mission Control and more.", keywords: ["lock", "toggle", "mission control", "display off"]),
        "micMute": .init(blurb: "Mute or unmute the microphone with one click.", keywords: ["microphone", "audio", "calls", "input"]),
        "soundDevices": .init(blurb: "Choose which speakers or headphones and which microphone the Mac uses.", keywords: ["audio", "output", "input", "headphones", "airpods"]),
        "showDesktop": .init(blurb: "Hides every window to show the desktop; click again to bring them back.", keywords: ["desktop", "hide", "windows", "minimise"]),
        "minimised": .init(blurb: "Lists minimised windows from every app; click one to bring it back. Needs Accessibility.", keywords: ["minimize", "minimised", "restore", "windows", "dock"],
                           need: .init(kind: .permission, name: "Accessibility",
                                       detail: "Needed to read other apps' windows. Without it the widget says so and nothing else happens.")),
        "eject": .init(blurb: "Lists external disks and ejects them.", keywords: ["usb", "disk", "drive", "unmount", "sd card"]),
        "inputSource": .init(blurb: "Shows the current keyboard layout; click to switch.", keywords: ["language", "keyboard", "layout", "input"]),
        "vpn": .init(blurb: "Shows the VPNs set up in System Settings and switches them on or off.", keywords: ["network", "privacy", "tunnel", "connect"]),
        "powerActions": .init(blurb: "Sleep the display or start the screen saver.", keywords: ["sleep", "screen saver", "display", "lock"]),
        "hiddenFiles": .init(blurb: "Shows or hides hidden files in Finder. Finder restarts when you switch.", keywords: ["finder", "dotfiles", "files", "invisible"]),
        "desktopIcons": .init(blurb: "Shows or hides the icons on the desktop. Finder restarts when you switch.", keywords: ["finder", "clean", "screenshot", "presentation"]),
        "focus": .init(blurb: "Shows which Focus is on; click to open its settings.", keywords: ["do not disturb", "dnd", "notifications", "work"],
                       need: .init(kind: .permission, name: "Full Disk Access",
                                   detail: "macOS keeps the Focus state in a protected folder. Without Full Disk Access the tile says so and links to the setting.")),
        // Mac
        "battery": .init(blurb: "Battery level and whether it is charging.", keywords: ["power", "charge", "percent", "laptop"]),
        "stats": .init(blurb: "CPU and memory use as two live bars.", keywords: ["cpu", "ram", "memory", "performance", "activity"]),
        "screenshot": .init(blurb: "Opens the macOS screenshot tool.", keywords: ["capture", "screen", "record", "image"]),
        "nowPlaying": .init(blurb: "The track playing in Music or Spotify, with artwork and play, next and previous.", keywords: ["music", "spotify", "song", "player", "artwork"],
                            need: .init(kind: .permission, name: "Automation",
                                        detail: "macOS asks to let DockDock control Music or Spotify the first time it reads the track.")),
        "colorPicker": .init(blurb: "Pick any colour on the screen and copy its code.", keywords: ["eyedropper", "hex", "rgb", "design", "palette"]),
        "network": .init(blurb: "Current upload and download speed.", keywords: ["bandwidth", "traffic", "wifi", "ethernet", "speed"]),
        "disk": .init(blurb: "Free space on the startup disk.", keywords: ["storage", "space", "drive", "ssd", "full"]),
        "uptime": .init(blurb: "How long the Mac has been running since the last restart.", keywords: ["restart", "boot", "running"]),
        "btBatteries": .init(blurb: "Battery level of Bluetooth mice, keyboards and headphones.", keywords: ["bluetooth", "battery", "airpods", "mouse", "keyboard", "trackpad"]),
        "speedTest": .init(blurb: "Measures your internet speed when you click it.", keywords: ["internet", "download", "upload", "bandwidth", "ping"],
                           need: .init(kind: .internet, name: "Internet",
                                       detail: "Not a macOS permission: it only runs the test when you start it.")),
        "batteryHealth": .init(blurb: "Battery health in percent, charge cycles and temperature.", keywords: ["battery", "cycles", "capacity", "laptop", "wear"]),
        "cpuCores": .init(blurb: "The load on each CPU core as small bars.", keywords: ["cpu", "processor", "performance", "cores"]),
        "memory": .init(blurb: "Memory pressure and what the memory is used for.", keywords: ["ram", "swap", "pressure", "performance"]),
        "thermal": .init(blurb: "The Mac's thermal state and whether Low Power Mode is on.", keywords: ["temperature", "heat", "fan", "low power"]),
        "volumes": .init(blurb: "Free space on every disk, side by side.", keywords: ["disks", "storage", "drives", "external"]),
        "wifi": .init(blurb: "Wi-Fi signal strength and link speed.", keywords: ["wireless", "network", "signal", "router", "ssid"],
                      need: .init(kind: .optional, name: "Location (optional)",
                                  detail: "macOS only gives the network name to apps with Location Services. DockDock doesn't ask for it, so the name stays out.")),
        "localIP": .init(blurb: "Your IP address on the local network; click to copy it.", keywords: ["address", "network", "lan", "copy"]),
        "topProcesses": .init(blurb: "The apps using the most CPU right now.", keywords: ["cpu", "activity monitor", "processes", "slow", "heavy"]),
        "aboutMac": .init(blurb: "Chip, memory, macOS version and serial number.", keywords: ["specs", "model", "serial", "system", "info"]),
        "timeMachine": .init(blurb: "When the last backup ran, with a Back Up Now button.", keywords: ["backup", "restore", "disk", "safety"]),
        // Files & Content
        "clipboard": .init(blurb: "The last 25 things you copied, one click to copy again.", keywords: ["history", "paste", "copy", "pasteboard"]),
        "trash": .init(blurb: "The Trash, full or empty. Drop files on it to delete them.", keywords: ["delete", "bin", "empty", "files"],
                       need: .init(kind: .optional, name: "Automation (optional)",
                                   detail: "Opening or emptying the Trash asks to let DockDock control Finder the first time.")),
        "fileShelf": .init(blurb: "A shelf for files in transit: drop them in, drag them out somewhere else.", keywords: ["drop", "temporary", "drag", "files", "stash"]),
        "recentFile": .init(blurb: "The newest file in a folder you choose; drag it out or click to open.", keywords: ["downloads", "screenshots", "latest", "folder"],
                            need: .init(kind: .permission, name: "Folder access",
                                        detail: "macOS asks before DockDock may look inside Desktop, Documents or Downloads, the first time you point it at one.")),
        "emoji": .init(blurb: "Search emoji by name and copy one.", keywords: ["smiley", "symbols", "picker", "face"]),
        "converter": .init(blurb: "Converts lengths, weights, temperatures and other units.", keywords: ["units", "metric", "imperial", "length", "weight", "temperature"]),
        "qrCode": .init(blurb: "Turns text or a link into a QR code you can copy or save.", keywords: ["link", "barcode", "share", "scan"]),
        "textTools": .init(blurb: "Cleans up the text on the clipboard: plain text, case, trim, sort lines.", keywords: ["clipboard", "uppercase", "lowercase", "format", "plain"]),
        // Work & AI
        "outlook": .init(blurb: "Today's and the coming days' meetings from your calendars, with an unread mail badge.", keywords: ["calendar", "meetings", "exchange", "mail", "agenda", "teams"],
                         need: .init(kind: .permission, name: "Calendars",
                                     detail: "macOS asks to read your calendars the first time you use it. The unread count also needs Accessibility, and is left out without it.")),
        "aiAgents": .init(blurb: "Opens your AI apps, such as ChatGPT, Claude and Perplexity, from one tile.", keywords: ["chatgpt", "claude", "assistant", "llm", "apps"]),
        "askAI": .init(blurb: "Type a question and send it to Claude, ChatGPT, Grok or Perplexity in your browser.", keywords: ["chatgpt", "claude", "grok", "perplexity", "assistant", "search"]),
    ].merging(NewWidgets5.gallery) { a, _ in a }   // NewWidgets5.swift
    .merging(AppWidgets.gallery) { a, _ in a }   // AppWidgets.swift

    static func entry(_ w: WidgetKind) -> WidgetGalleryEntry? { entries[w.rawValue] }
    static func blurb(_ w: WidgetKind) -> String { entries[w.rawValue]?.blurb ?? "" }
    static func need(_ w: WidgetKind) -> WidgetNeed? { entries[w.rawValue]?.need }

    /// The widgets whose previews would read the Mac (devices, clipboard): the detail pane doesn't draw their popover.
    static let popoverNotPreviewed: Set<String> = ["soundDevices", "eject"]

    // MARK: Suggested

    /// A short list for someone who doesn't know where to start (the Content page's first tab): the everyday ones,
    /// one of each kind (time, weather, calendar, music, Mac, notes, clipboard).
    static let suggested: [WidgetKind] = [.clock, .weather, .nextEvent, .nowPlaying, .battery, .notes, .timer, .stats, .clipboard]

    // MARK: Sections

    /// Newest first.
    static var newest: [WidgetKind] { Array(WidgetKind.allCases.suffix(newCount).reversed()) }

    static var sections: [GallerySection] {
        [.all, .added, .new] + DEModel.categories.map { .category($0) }
    }

    static func widgets(in section: GallerySection, added: Set<WidgetKind>) -> [WidgetKind] {
        switch section {
        case .all: return DEModel.categories.flatMap { c in WidgetKind.allCases.filter { $0.category == c } }
        case .added: return WidgetKind.allCases.filter { added.contains($0) }
        case .new: return newest
        case .category(let c): return WidgetKind.allCases.filter { $0.category == c }
        }
    }

    static func count(_ section: GallerySection, added: Set<WidgetKind>) -> Int { widgets(in: section, added: added).count }

    // MARK: Search

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Every word of the query has to appear in the name, the category or a keyword.
    static func matches(_ w: WidgetKind, query: String) -> Bool {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let hay = fold(([w.title, w.category] + (entry(w)?.keywords ?? [])).joined(separator: " | "))
        return words.allSatisfy { hay.contains($0) }
    }

    /// Search runs over all widgets (like the macOS widget picker); names that start with the query come first.
    static func search(_ query: String) -> [WidgetKind] {
        let q = fold(query).trimmingCharacters(in: .whitespaces)
        let hits = widgets(in: .all, added: []).filter { matches($0, query: query) }
        func rank(_ w: WidgetKind) -> Int {
            let t = fold(w.title)
            return t.hasPrefix(q) ? 0 : (t.split(separator: " ").contains { $0.hasPrefix(q) } ? 1 : (t.contains(q) ? 2 : 3))
        }
        return hits.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

/// The last list the gallery showed, as a short string.
enum GalleryMemory {
    static let key = "galleryLastSection"
    static func name(_ s: GallerySection) -> String {
        switch s {
        case .all: return "all"
        case .added: return "added"
        case .new: return "new"
        case .category(let c): return "cat:" + c
        }
    }
    static func section(named n: String) -> GallerySection? {
        switch n {
        case "all": return .all
        case "added": return .added
        case "new": return .new
        default: return n.hasPrefix("cat:") ? .category(String(n.dropFirst(4))) : nil
        }
    }
}

/// State of the gallery window: which dock it adds to, what is shown and selected. One model for the one window.
final class WidgetGalleryModel: ObservableObject {
    static let shared = WidgetGalleryModel()

    enum Direction { case left, right, up, down }

    @Published var dockID: UUID
    @Published var section: GallerySection = .all
    @Published var query = ""
    @Published var selected: WidgetKind?
    /// Bumped by ⌘F; the search field takes focus when it changes.
    @Published var focusSearch = 0
    /// Widgets just added (for the "Added" confirmation on the button), by kind.
    @Published private(set) var justAdded: [WidgetKind: Date] = [:]
    /// Cards per row as the window currently lays them out (set by the grid; arrow keys need it).
    var columns = 2

    private let store: Store

    init(store: Store = .shared) {
        self.store = store
        dockID = store.config.docks.first?.id ?? UUID()
    }

    /// The dock widgets go to: the chosen one, or the first if it has been deleted.
    var targetDock: UUID { store.dockConfig(dockID)?.id ?? store.config.docks[0].id }
    var targetDockName: String { store.dock(targetDock).name }
    var targetTheme: Theme { store.dock(targetDock).theme }

    /// How many of each widget the target dock's profile holds.
    var counts: [WidgetKind: Int] {
        var c: [WidgetKind: Int] = [:]
        for it in store.profile(forDock: targetDock).items { if let w = it.widget { c[w, default: 0] += 1 } }
        return c
    }
    var addedKinds: Set<WidgetKind> { Set(counts.keys) }

    var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Headline above the grid.
    var heading: String { searching ? "Results for “\(query.trimmingCharacters(in: .whitespaces))”" : section.title }

    /// What the grid lists, in order: a search result, or the section.
    var visible: [WidgetKind] {
        searching ? WidgetGalleryCatalog.search(query) : WidgetGalleryCatalog.widgets(in: section, added: addedKinds)
    }

    /// The grid's blocks: "All" shows a heading per category, everything else one block.
    var groups: [(title: String?, items: [WidgetKind])] {
        if !searching && section == .all {
            return DEModel.categories.map { c in (c, WidgetKind.allCases.filter { $0.category == c }) }
        }
        return [(nil, visible)]
    }

    func count(_ s: GallerySection) -> Int { WidgetGalleryCatalog.count(s, added: addedKinds) }

    func choose(_ s: GallerySection) {
        section = s
        query = ""
        selected = visible.first
        if !AppDelegate.isToolRun { UserDefaults.standard.set(GalleryMemory.name(s), forKey: GalleryMemory.key) }
    }

    /// The list the gallery was last left on (the window opens there next time).
    func restoreSection() {
        guard let name = UserDefaults.standard.string(forKey: GalleryMemory.key),
              let s = GalleryMemory.section(named: name), WidgetGalleryCatalog.sections.contains(s) else { return }
        section = s
        query = ""
    }

    /// Adds one widget to the target dock the way the Content page does (`Store.add`) and says so on the button.
    @discardableResult
    func add(_ w: WidgetKind, toDock dock: UUID? = nil) -> UUID {
        let item = DockItem.widget(w)
        withAnimation(.spring(duration: 0.3)) { store.add(item, toDock: dock ?? targetDock) }
        justAdded[w] = Date()
        let when = justAdded[w]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            if self?.justAdded[w] == when { self?.justAdded[w] = nil }
        }
        return item.id
    }

    func addSelected() { if let w = selected { add(w) } }

    /// Arrow keys: step through what's shown, `columns` per row, block by block ("All" has one block per category).
    /// Starts at the first card when nothing is selected.
    func move(_ d: Direction, columns: Int) {
        let blocks = groups.map(\.items).filter { !$0.isEmpty }
        guard !blocks.isEmpty else { return }
        guard let cur = selected, let g = blocks.firstIndex(where: { $0.contains(cur) }),
              let i = blocks[g].firstIndex(of: cur) else { selected = blocks[0][0]; return }
        let cols = max(1, columns), items = blocks[g]
        switch d {
        case .left:
            if i > 0 { selected = items[i - 1] } else if g > 0 { selected = blocks[g - 1].last }
        case .right:
            if i < items.count - 1 { selected = items[i + 1] } else if g < blocks.count - 1 { selected = blocks[g + 1][0] }
        case .up:
            if i >= cols { selected = items[i - cols] } else if g > 0 {
                let prev = blocks[g - 1]
                selected = prev[min(prev.count - 1, (prev.count - 1) / cols * cols + i % cols)]
            }
        case .down:
            if i + cols < items.count { selected = items[i + cols] }
            else if i / cols < (items.count - 1) / cols { selected = items.last }   // a shorter last row
            else if g < blocks.count - 1 { selected = blocks[g + 1][min(blocks[g + 1].count - 1, i % cols)] }
        }
    }

    /// Keeps the selection on something that is shown.
    func fixSelection() {
        let list = visible
        if let s = selected, list.contains(s) { return }
        selected = list.first
    }
}
