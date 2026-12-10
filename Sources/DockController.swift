import AppKit
import Combine
import QuartzCore
import SwiftUI

// MARK: - Entries & geometry

enum EntryKind {
    case pinned(DockItem)
    case running(NSRunningApplication)
    case divider
    case addButton
    /// Handle for moving a floating dock.
    case grip
}

struct DockEntry: Identifiable {
    let id: String
    let kind: EntryKind
    /// Resting length along the bar (width in a horizontal dock, height in a vertical one).
    let baseWidth: CGFloat
    let magnifies: Bool
    /// Resting size across the bar (0 = the icon size). Wide widgets in a vertical dock are wider than the icons.
    var cross: CGFloat = 0
    /// Tile size the item is drawn at (nil = the icon size). Very wide widgets in a vertical dock shrink to fit.
    var tile: CGFloat? = nil

    var pinnedItem: DockItem? {
        if case .pinned(let i) = kind { return i }
        return nil
    }
}

/// The bar's geometry in panel coordinates. Items run along the *main axis* (left-to-right in a horizontal dock,
/// top-to-bottom in a vertical one); the *cross axis* points from the screen edge into the screen. Positions along
/// the main axis are measured from the panel's left edge, or from its top edge in a vertical dock.
struct DockGeometry: Equatable {
    var panelSize: CGSize = .zero
    /// Items run top-to-bottom (left and right docks).
    var vertical = false
    /// Where the resting bar starts along the main axis.
    var baseStart: CGFloat = 0
    /// The resting bar's length along the main axis.
    var baseLength: CGFloat = 0
    var size: CGFloat = 50
    /// Icon size under the pointer (Wave/Zoom), or icon size + lift height (Lift).
    var magSize: CGFloat = 50
    /// Vertical docks: the widest item's resting size across the bar (see `crossSize`).
    var cross: CGFloat = 0
    var pad: CGFloat = 8
    var spacing: CGFloat = 6
    var distance: CGFloat = 6
    /// How the bar is anchored while icons magnify (floating docks grow from the centre).
    var align: DockAlign = .center
    var effect: HoverEffect = .wave
    /// Reach of the wave around the pointer, in icon sizes.
    var waveWidth: CGFloat = 2.7
    /// Largest extra bar length while hovering (measured in `relayout`).
    var maxGrowth: CGFloat = 0

    /// Resting content size across the bar: one icon in a horizontal dock, the widest item (at least one icon)
    /// in a vertical one.
    var crossSize: CGFloat { vertical ? max(cross, size) : size }
    /// Thickness of the resting bar across the main axis.
    var barThickness: CGFloat { crossSize + pad * 2 }
    /// Panel size along the main axis.
    var panelLength: CGFloat { vertical ? panelSize.height : panelSize.width }
    var labelSpace: CGFloat { 30 }
    /// Number of profiles the strip shows (set in `relayout`); a vertical dock stacks them, so it needs this to size the strip.
    var profileCount = 0
    /// Length of the profile strip along the main axis. Horizontal docks: one row of pills. Vertical docks stack
    /// the pills (the panel is narrow), capped so the strip never outgrows the panel.
    var stripHeight: CGFloat { DockGeometry.stripLength(profiles: profileCount, vertical: vertical, panelLength: panelLength) }
    /// Widest the strip may be across the bar: a vertical dock's panel is narrow, so long names are cut to fit.
    var stripMaxWidth: CGFloat? { vertical ? max(40, panelSize.width - distance - 4) : nil }

    static let stripRow: CGFloat = 25
    static func stripLength(profiles: Int, vertical: Bool, panelLength: CGFloat) -> CGFloat {
        guard vertical else { return 30 }
        let stacked = CGFloat(max(1, profiles)) * stripRow + 6
        return max(30, min(stacked, panelLength - 12))
    }

    // Older names (from when every dock was horizontal); they mean the same main/cross-axis values.
    var baseLeft: CGFloat { get { baseStart } set { baseStart = newValue } }
    var baseBarWidth: CGFloat { get { baseLength } set { baseLength = newValue } }
    var barHeight: CGFloat { barThickness }
}

/// Per-frame magnification state, published once per display frame.
struct MagState: Equatable {
    var x: CGFloat = 0          // cursor position along the main axis, in panel coordinates (from the top in a vertical dock)
    var amount: CGFloat = 0     // 0 = flat, 1 = fully magnified (smoothed)
    var inBand = false          // cursor is over the icons
}

final class DockState: ObservableObject {
    let dockID: UUID
    @Published var entries: [DockEntry] = []
    @Published var geo = DockGeometry()
    @Published var visible = false
    @Published var mag = MagState()
    @Published var hovering = false
    @Published var bounces: [String: CGFloat] = [:]
    /// The popover open on this dock (`widget-<uuid>`, `folder-<uuid>`): one at a time across all docks. It closes on a
    /// click outside, Esc, a Space or display change and so on (see Transient.swift); a dock with one open stays out.
    @Published var openPopover: String? {
        didSet { if openPopover != oldValue { popoverChanges &+= 1 } }
    }
    /// Counts every open, close and switch of `openPopover`, so a click can tell whether the icon under it reacted.
    private(set) var popoverChanges = 0
    /// A floating dock is being dragged to a new position.
    @Published var moving = false
    var beginMove: () -> Void = {}
    var updateMove: () -> Void = {}
    var endMove: () -> Void = {}
    /// What each open folder lists, filled when it is opened.
    var folderContents: [String: StackListing] = [:]
    var draggingID: UUID?
    /// A right-click menu is open: the dock holds still (no magnification changes, no labels) until it closes.
    @Published var menuOpen = false
    /// Keyboard mode (see KeyboardAccess.swift): the entry id the selection ring is on, nil while the keyboard isn't on this dock.
    @Published var keyboardID: String?

    init(dockID: UUID) { self.dockID = dockID }

    /// Bounces an app icon away from the screen edge (`bounces` holds the current height, positive = away).
    func bounce(path: String, times: Int) {
        guard times > 0 else { return }
        let h = geo.size * 0.35
        withAnimation(.easeOut(duration: 0.18)) { bounces[path] = h }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.easeIn(duration: 0.18)) { self.bounces[path] = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.bounce(path: path, times: times - 1) }
        }
    }

    func popoverBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.openPopover == id },
                set: { if !$0 && self.openPopover == id { self.openPopover = nil } })
    }

    /// A click (or Return, in keyboard mode) on a folder: opens its stack, or closes it again.
    func toggleFolder(_ item: DockItem) {
        let pid = "folder-" + item.id.uuidString, path = item.path ?? ""
        // Listed on open, not ahead of time: a folder nobody clicks is never read.
        if openPopover != pid {
            folderContents[path] = StackLogic.list(path: path, sort: item.resolvedStackSort)
        }
        togglePopover(pid)
    }

    /// Opens the popover, or closes it when it is the one open. It does not activate DockDock: that pulled the
    /// keyboard away from the user's app on every widget click. A popover with a text field takes the keyboard itself
    /// once it is on screen (`DockController.focusPopoverIfTyping`).
    func togglePopover(_ id: String) {
        openPopover = openPopover == id ? nil : id
    }
}

extension DockItem {
    /// Apps this item keeps in the Dock: a pinned app, or the apps grouped in an AI Agents widget.
    /// While they run, these apps are not repeated in the running-apps section.
    var keptAppPaths: [String] {
        switch kind {
        case .app: return path.map { [$0] } ?? []
        case .widget where widget == .aiAgents: return AIAgentsWidgetModel.paths(config: config)
        default: return []
        }
    }
}

/// The items a dock shows, with their resting sizes. In a vertical dock, widgets keep their width across the bar
/// (the bar gets as thick as the widest one) up to twice the icon size; wider widgets are drawn smaller to fit.
func buildEntries(dock s: DockConfig, profile: Profile, running: [NSRunningApplication], size: CGFloat) -> [DockEntry] {
    let vertical = s.edge.isVertical
    let maxCross = size * 2
    func entry(_ item: DockItem) -> DockEntry {
        let id = item.id.uuidString
        let magnifies = item.kind == .app || item.kind == .folder || item.widget == .trash
        switch item.kind {
        case .app, .folder:
            return DockEntry(id: id, kind: .pinned(item), baseWidth: size, magnifies: magnifies, cross: size)
        case .separator:
            return DockEntry(id: id, kind: .pinned(item), baseWidth: 9, magnifies: false, cross: size)
        case .widget:
            let wf = max(0.2, (item.widget ?? .clock).widthFactor)
            guard vertical else {
                return DockEntry(id: id, kind: .pinned(item), baseWidth: size * wf, magnifies: magnifies, cross: size)
            }
            let tile = min(size, maxCross / wf)
            return DockEntry(id: id, kind: .pinned(item), baseWidth: tile, magnifies: magnifies, cross: tile * wf,
                             tile: tile < size ? tile : nil)
        }
    }
    var out: [DockEntry] = profile.items.map(entry)
    if s.showRunning {
        let pinnedPaths = Set(profile.items.flatMap(\.keptAppPaths).map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        let extra = running.filter { !pinnedPaths.contains($0.bundleURL?.standardizedFileURL.path ?? "") }
        if !extra.isEmpty {
            var insertAt = out.count
            if let last = out.last?.pinnedItem, last.widget == .trash { insertAt -= 1 }
            // No automatic divider when the pinned part already ends with the user's own separator.
            let endsWithSeparator = insertAt > 0 && out[insertAt - 1].pinnedItem?.kind == .separator
            var block: [DockEntry] = out.isEmpty || endsWithSeparator ? []
                : [DockEntry(id: "divider-running", kind: .divider, baseWidth: 9, magnifies: false, cross: size)]
            block += extra.map { DockEntry(id: "run-\($0.processIdentifier)", kind: .running($0), baseWidth: size, magnifies: true, cross: size) }
            if insertAt < out.count { block.append(DockEntry(id: "divider-trash", kind: .divider, baseWidth: 9, magnifies: false, cross: size)) }
            out.insert(contentsOf: block, at: insertAt)
        }
    }
    if s.showAddButton {
        out.append(DockEntry(id: "add-button", kind: .addButton, baseWidth: size * 0.62, magnifies: false, cross: size))
    }
    if s.edge == .floating {
        out.insert(DockEntry(id: "grip", kind: .grip, baseWidth: max(12, size * 0.26), magnifies: false, cross: size), at: 0)
    }
    return out
}

// MARK: - Panel

final class DockPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // isFloatingPanel resets the level to .floating, so set it first and the dock level after.
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Right-click or Control-click; returns true when it opened a menu.
    var onMenuClick: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        let menuClick = event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        if menuClick, onMenuClick?(event) == true { return }
        super.sendEvent(event)
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Controller (one per dock)

final class DockController: NSObject {
    let dockID: UUID
    let panel = DockPanel()
    let state: DockState
    private var cancellables = Set<AnyCancellable>()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var scrollMonitor: Any?
    private var pointerMonitors: [Any] = []
    private var displayLink: CADisplayLink?
    /// Idle stays idle: the frame loop sleeps once nothing has moved for a moment and wakes on a pointer event or a
    /// change of state (see `wake`). `quietSince` is when the current stretch without changes began.
    private var quietSince: CFTimeInterval?
    private var lastMouse = NSPoint(x: -1, y: -1)
    private var lastButtons = 0
    private var slowed = false
    private var lastFrame = CACurrentMediaTime()
    private var pendingSince: Date?
    private var pendingTarget: Bool?
    var hotkeyOverride = false { didSet { wake() } }
    private var scrollAccum: CGFloat = 0
    private var lastScrollSwitch = Date.distantPast
    private var currentScreen: NSScreen?
    /// The dock's chosen display isn't connected, so the panel is hidden.
    private(set) var offScreen = false
    private var peekUntil = Date.distantPast
    private var magAmount: CGFloat = 0
    private var magX: CGFloat = 0
    private var cached: DockConfig
    private var lastEdge: DockEdge?
    /// Watches for what closes an open popover (a click elsewhere, Esc, a Space change …), only while one is open.
    private lazy var popoverDismissal = TransientDismissal(
        label: "popover", dockClicks: .afterClick(changes: { [unowned state] in state.popoverChanges }),
        isOwned: { w in MainActor.assumeIsolated { StackFan.shared.owns(w) } },
        dismiss: { [weak self] reason in self?.closePopover(reason) })
    /// The app that had the keyboard before a popover took it for a text field, to hand it back afterwards.
    private var frontBeforePopover: NSRunningApplication?
    private var activatedForPopover = false
    private var restoreFocusOnClose = true

    init(dockID: UUID) {
        self.dockID = dockID
        self.state = DockState(dockID: dockID)
        self.cached = Store.shared.dock(dockID)
        super.init()
        let host = FirstMouseHostingView(rootView: DockRootView(state: state))
        host.sizingOptions = []
        panel.contentView = host
        panel.onMenuClick = { [weak self] e in self?.showContextMenu(e) ?? false }

        Store.shared.$config
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }
            .store(in: &cancellables)
        RunningApps.shared.$apps
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }
            .store(in: &cancellables)
        let nc = NotificationCenter.default
        observers.append((nc, nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                              object: nil, queue: .main) { [weak self] _ in
            self?.currentScreen = nil
            self?.relayout()
        }))
        let wnc = NSWorkspace.shared.notificationCenter
        observers.append((wnc, wnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.wake()
            guard !self.offScreen, !self.isHiddenForFullScreen else { return }
            self.panel.orderFrontRegardless()
        }))
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            self?.handleScroll(e) ?? e
        }
        // The frame loop sleeps when idle; anything that can make the dock move wakes it. Pointer events outside our
        // windows arrive through the global monitor (no permission needed for mouse events), inside through the local one.
        let pointerEvents: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                                    .otherMouseDown, .otherMouseUp, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: pointerEvents, handler: { [weak self] _ in self?.wake() }) {
            pointerMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: pointerEvents, handler: { [weak self] e in self?.wake(); return e }) {
            pointerMonitors.append(m)
        }
        // Any published change of the dock's own state (visible, hovering, menu, popover …) needs a frame to react to.
        state.objectWillChange.sink { [weak self] _ in self?.wake() }.store(in: &cancellables)
        state.$visible.sink { [weak self] v in if let self { DockPresence.set(self.dockID, visible: v) } }.store(in: &cancellables)
        JiggleMode.shared.objectWillChange.sink { [weak self] _ in self?.wake() }.store(in: &cancellables)
        state.$openPopover.removeDuplicates().sink { [weak self] id in self?.popoverChanged(id) }.store(in: &cancellables)
        // A dock that goes away takes what hangs off it along (hidden by a hotkey, its display unplugged, full screen …).
        state.$visible.removeDuplicates().dropFirst().sink { [weak self] v in
            if !v { self?.closeTransients(.dockHidden) }
        }.store(in: &cancellables)
        observers.append((nc, nc.addObserver(forName: FullScreenWatch.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyFullScreenPresence()
            self?.wake()
        }))

        relayout()
        state.visible = dock.effectiveVisibility.startsVisible
        if !offScreen { panel.orderFrontRegardless() }
        applyFullScreenPresence()
        state.beginMove = { [weak self] in self?.beginMove() }
        state.updateMove = { [weak self] in self?.updateMove() }
        state.endMove = { [weak self] in self?.endMove() }

        // Drive everything from the display's refresh (60/120 Hz ProMotion) for smooth motion.
        let link = host.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Stops the frame loop and observers and removes the panel. Called when the dock is deleted or turned off.
    func teardown() {
        if KeyboardAccess.shared.controller === self { KeyboardAccess.shared.end(restoreFocus: false) }
        closeTransients(.dockGone)
        popoverDismissal.stop()
        displayLink?.invalidate()
        displayLink = nil
        DockPresence.set(dockID, visible: false)
        cancellables.removeAll()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        if let m = scrollMonitor { NSEvent.removeMonitor(m) }
        scrollMonitor = nil
        for m in pointerMonitors { NSEvent.removeMonitor(m) }
        pointerMonitors.removeAll()
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    /// This dock's own config (kept from the last lookup if the dock was just deleted).
    var dock: DockConfig {
        if let d = Store.shared.dockConfig(dockID) { cached = d }
        return cached
    }

    var settings: DockSettings { Store.shared.settings }

    // MARK: Screen & layout

    func relayout() {
        defer { WindowClearance.shared.docksChanged() }
        wake()
        let d = dock
        let store = Store.shared
        let target = d.screenMode == .pointer ? (currentScreen ?? Displays.screen(for: d)) : Displays.screen(for: d)
        guard let screen = target else {
            // Chosen display is unplugged: keep the dock out of the way until it returns.
            currentScreen = nil
            if !offScreen {
                offScreen = true
                state.visible = false
                panel.ignoresMouseEvents = true
                panel.orderOut(nil)
            }
            return
        }
        if offScreen {
            offScreen = false
            state.visible = d.effectiveVisibility.startsVisible
            panel.orderFrontRegardless()
            orderedOutForFullScreen = false
        }
        currentScreen = screen
        let frame = screen.frame, vf = screen.visibleFrame

        let floating = d.edge == .floating
        let vertical = d.edge.isVertical
        let effect = d.effectiveHoverEffect
        var g = DockGeometry()
        g.vertical = vertical
        g.spacing = CGFloat(d.spacing)
        g.distance = floating ? 8 : CGFloat(d.distance)
        g.align = floating ? .center : d.align
        g.effect = effect
        g.waveWidth = CGFloat(min(6, max(1, d.waveWidth)))
        // Room along the edge: the screen width, or the visible height (below the menu bar) for a vertical dock.
        let mainRoom = vertical ? vf.height : frame.width
        let magRatio = effect == .none ? 1 : max(1, CGFloat(d.magnifiedSize / max(1, d.iconSize)))
        // Adapt size: shrink icons until the bar fits on screen.
        var size = CGFloat(d.iconSize)
        var entries: [DockEntry] = []
        let profile = store.profile(forDock: dockID)
        for _ in 0..<6 {
            entries = buildEntries(dock: d, profile: profile, running: RunningApps.shared.apps, size: size)
            let pad = max(6, size * 0.14)
            let w = entries.reduce(0) { $0 + $1.baseWidth } + g.spacing * CGFloat(max(0, entries.count - 1)) + pad * 2
            // Leave room for the bar to grow while hovering, so it never gets pushed against a screen edge.
            let growth: CGFloat
            switch effect {
            case .wave: growth = (magRatio - 1) * size * 2
            case .zoom: growth = (magRatio - 1) * size
            case .lift, .none: growth = 0
            }
            let avail = mainRoom - 24 - growth
            if w <= avail || size <= 20 { break }
            let fixed = g.spacing * CGFloat(max(0, entries.count - 1)) + CGFloat(entries.filter { $0.baseWidth < 10 }.count) * 9
            size = max(20, floor(size * (avail - fixed) / max(1, w - fixed)))
        }
        g.size = size
        g.magSize = size * magRatio
        g.cross = vertical ? max(size, entries.map(\.cross).max() ?? size) : 0
        g.pad = max(6, (g.size * 0.14).rounded())
        let content = entries.reduce(0) { $0 + $1.baseWidth } + g.spacing * CGFloat(max(0, entries.count - 1))
        g.baseLength = content + g.pad * 2
        g.maxGrowth = DockController.maxGrowth(entries: entries, g: g)
        g.profileCount = Store.shared.config.profiles.count

        let extra = (g.magSize - g.size) * 3.2 + 140
        let length = min(mainRoom, (g.baseLength + extra).rounded())
        // Across the bar: the bar, room for magnified/lifted icons, then the hover labels (beside the icons in
        // a vertical dock) and the profile strip (above or below the bar in a vertical dock).
        let depth = vertical
            ? (g.distance + g.barThickness + (g.magSize - g.size) + 10 + (d.showLabels ? 260 : 24)).rounded()
            : (g.distance + g.barThickness + (g.magSize - g.size) + g.labelSpace + g.stripHeight + 10).rounded()
        g.panelSize = vertical ? CGSize(width: depth, height: length) : CGSize(width: length, height: depth)

        let newFrame: NSRect
        if floating {
            newFrame = placeFloating(&g, at: livePos ?? d.floatPos(on: screen), on: screen)
        } else {
            // Along the edge: aligned within the screen width, or within the visible height for a vertical dock.
            let lo = vertical ? vf.minY : frame.minX, hi = vertical ? vf.maxY : frame.maxX
            let start: CGFloat   // panel origin along the main axis, in screen coordinates
            switch d.align {
            case .center:
                start = (lo + hi) / 2 - length / 2
                g.baseStart = ((length - g.baseLength) / 2).rounded()
            case .leading:
                // Left end of a horizontal dock, top end of a vertical one (main-axis positions run downwards there).
                start = vertical ? hi - length : lo
                g.baseStart = 8
            case .trailing:
                start = vertical ? lo : hi - length
                g.baseStart = (length - g.baseLength - 8).rounded()
            }
            switch d.edge {
            case .bottom, .floating: newFrame = NSRect(x: start, y: frame.minY, width: length, height: depth).integral
            case .top: newFrame = NSRect(x: start, y: vf.maxY - depth, width: length, height: depth).integral
            case .left: newFrame = NSRect(x: frame.minX, y: start, width: depth, height: length).integral
            case .right: newFrame = NSRect(x: frame.maxX - depth, y: start, width: depth, height: length).integral
            }
        }

        state.entries = entries
        if state.geo != g { state.geo = g }
        if panel.frame != newFrame { panel.setFrame(newFrame, display: true) }
        // A popover whose tile is gone (removed, another profile) or whose dock moved to another edge has nothing to
        // hang from any more; left set it would keep the dock out for good.
        if let open = state.openPopover,
           !TransientRules.popoverStillValid(open, entryIDs: entries.map(\.id)) || (lastEdge != nil && lastEdge != d.edge) {
            closePopover(.edited)
        }
        lastEdge = d.edge
    }

    /// The most the bar gets longer while hovering anywhere along it (pointer swept across the whole bar).
    static func maxGrowth(entries: [DockEntry], g: DockGeometry) -> CGFloat {
        guard g.effect == .wave || g.effect == .zoom, g.magSize > g.size + 0.5, !entries.isEmpty else { return 0 }
        let n = CGFloat(max(0, entries.count - 1))
        var most: CGFloat = 0
        for x in stride(from: g.baseStart, through: g.baseStart + g.baseLength, by: max(1, g.size / 8)) {
            let lay = computeLayout(entries: entries, g: g, mag: MagState(x: x, amount: 1, inBand: true))
            let len = zip(entries, lay.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 } + g.spacing * n + g.pad * 2
            most = max(most, len - g.baseLength)
        }
        return most.rounded(.up)
    }

    // MARK: Floating

    /// Live position while the user drags a floating dock (saved to the config on release).
    private var livePos: FloatPos?
    private var moveStart: (mouse: NSPoint, center: NSPoint)?

    /// Positions the panel so the bar sits at `pos` (fractions of the visible frame), kept fully on screen
    /// with room above for magnified icons. Sets `g.baseStart` and returns the panel frame.
    private func placeFloating(_ g: inout DockGeometry, at pos: FloatPos, on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame, frame = screen.frame, m: CGFloat = 4
        let width = g.panelSize.width, height = g.panelSize.height
        var barLeft = vf.minX + CGFloat(pos.x) * vf.width - g.baseLength / 2
        barLeft = g.baseLength > vf.width - m * 2 ? vf.minX + m : min(max(barLeft, vf.minX + m), vf.maxX - m - g.baseLength)
        var barBottom = vf.minY + CGFloat(pos.y) * vf.height
        barBottom = min(max(barBottom, vf.minY + m), max(vf.minY + m, vf.maxY - m - g.barThickness - (g.magSize - g.size)))
        let panelX = min(max(barLeft - (width - g.baseLength) / 2, frame.minX), frame.maxX - width)
        g.baseStart = (barLeft - panelX).rounded()
        return NSRect(x: panelX, y: barBottom - g.distance, width: width, height: height).integral
    }

    private func beginMove() {
        guard dock.edge == .floating else { return }
        let bar = barRect()
        moveStart = (NSEvent.mouseLocation, NSPoint(x: bar.midX, y: bar.minY))
        state.moving = true
    }

    private func updateMove() {
        guard let start = moveStart, let screen = currentScreen else { return }
        let vf = screen.visibleFrame
        let mouse = NSEvent.mouseLocation
        var cx = start.center.x + mouse.x - start.mouse.x
        let by = start.center.y + mouse.y - start.mouse.y
        if abs(cx - vf.midX) < 10 { cx = vf.midX }   // snap to the horizontal centre
        livePos = FloatPos(x: Double((cx - vf.minX) / max(1, vf.width)), y: Double((by - vf.minY) / max(1, vf.height)))
        var g = state.geo
        let f = placeFloating(&g, at: livePos!, on: screen)
        if g != state.geo { state.geo = g }
        if panel.frame != f { panel.setFrame(f, display: true) }
    }

    private func endMove() {
        defer { moveStart = nil; livePos = nil; state.moving = false }
        guard moveStart != nil, let screen = currentScreen else { return }
        // Save what is actually on screen (after clamping).
        let vf = screen.visibleFrame, bar = barRect()
        let pos = FloatPos(x: Double((bar.midX - vf.minX) / max(1, vf.width)), y: Double((bar.minY - vf.minY) / max(1, vf.height)))
        let key = Displays.uuid(screen) ?? "default"
        Store.shared.updateDock(dockID) { $0.floatPositions[key] = pos }
    }

    // MARK: Hit areas (screen coordinates)

    /// The resting bar's main-axis range in screen coordinates (x for horizontal docks, y for vertical ones).
    private func barRange() -> (lo: CGFloat, hi: CGFloat) {
        let g = state.geo, f = panel.frame
        if g.vertical { return (f.maxY - g.baseStart - g.baseLength, f.maxY - g.baseStart) }
        return (f.minX + g.baseStart, f.minX + g.baseStart + g.baseLength)
    }

    /// A rect `from`…`from + depth` points out from the panel's screen-edge side, spanning `lo`…`hi` along the bar.
    private func edgeRect(from: CGFloat, depth: CGFloat, lo: CGFloat, hi: CGFloat) -> NSRect {
        let f = panel.frame
        switch dock.edge {
        case .bottom, .floating: return NSRect(x: lo, y: f.minY + from, width: hi - lo, height: depth)
        case .top: return NSRect(x: lo, y: f.maxY - from - depth, width: hi - lo, height: depth)
        case .left: return NSRect(x: f.minX + from, y: lo, width: depth, height: hi - lo)
        case .right: return NSRect(x: f.maxX - from - depth, y: lo, width: depth, height: hi - lo)
        }
    }

    /// Main-axis range covered while hovering: the bar plus room for it to grow (and, in a vertical dock,
    /// the profile strip at its ends), kept within the panel.
    private func hoverRange(withStrip: Bool) -> (lo: CGFloat, hi: CGFloat) {
        let g = state.geo, f = panel.frame, bar = barRange()
        // At least the measured growth, so a big magnification on an end-aligned bar stays inside the area.
        let grow = max((g.magSize - g.size) * 1.6, g.maxGrowth) + 20 + (withStrip && g.vertical ? g.stripHeight + 12 : 0)
        let pLo = g.vertical ? f.minY : f.minX, pHi = g.vertical ? f.maxY : f.maxX
        return (max(pLo, bar.lo - grow), min(pHi, bar.hi + grow))
    }

    /// The resting bar on screen (where it sits even while hidden).
    func barRect() -> NSRect {
        let g = state.geo, r = barRange()
        return edgeRect(from: g.distance, depth: g.barThickness, lo: r.lo, hi: r.hi)
    }

    /// Where windows should stop for this dock: only while it is always visible at a screen edge.
    var clearanceZone: ClearanceZone? {
        let d = dock
        guard d.keepWindowsClear, d.effectiveVisibility == .always, d.edge != .floating, !offScreen,
              let screen = currentScreen else { return nil }
        return ClearanceZone.reserving(bar: barRect(), edge: d.edge, screen: screen.frame, visible: screen.visibleFrame)
    }

    /// The profile buttons can appear over this dock (the same test DockRoot uses, minus the hover state).
    var showsProfileStrip: Bool {
        settings.showProfileSwitcher && dock.allowProfileSwitch && Store.shared.config.profiles.count > 1
    }

    /// The area that keeps the dock open while hovering: bar, magnified icons, labels and the profile strip.
    func expandedRect() -> NSRect {
        let strip = showsProfileStrip
        let g = state.geo, r = hoverRange(withStrip: strip)
        let depth = g.vertical
            ? g.distance + g.barThickness + (g.magSize - g.size) + 20
            : g.distance + g.barThickness + (g.magSize - g.size) + g.labelSpace + (strip ? g.stripHeight : 0)
        return edgeRect(from: 0, depth: depth, lo: r.lo, hi: r.hi)
    }

    /// True when the dock is showing and the cursor is over it.
    func containsMouse(_ p: NSPoint = NSEvent.mouseLocation) -> Bool {
        !offScreen && state.visible && (state.hovering ? expandedRect() : barRect()).contains(p)
    }

    /// The strip where moving the cursor magnifies icons.
    private func bandRect() -> NSRect {
        let g = state.geo, r = hoverRange(withStrip: false)
        let depth = g.distance + g.barThickness + (g.magSize - g.size) * state.mag.amount + 4
        return edgeRect(from: 0, depth: depth, lo: r.lo, hi: r.hi)
    }

    /// In full screen the pointer has to rest against the very edge for a moment, like with the macOS Dock, so
    /// reaching for a video's controls doesn't bring the dock over them. Never while a mouse button is held.
    private var edgeSince: Date?
    static let fullScreenEdgeDelay: TimeInterval = 0.5

    private func pushedAgainstEdge(_ mouse: NSPoint, buttons: Int) -> Bool {
        guard buttons == 0, triggerRect(thickness: 2).contains(mouse) else { edgeSince = nil; return false }
        let since = edgeSince ?? Date()
        edgeSince = since
        return Date().timeIntervalSince(since) >= Self.fullScreenEdgeDelay
    }

    /// Intellihide: a window covers the resting bar, with the short wait before the dock comes back.
    private var coverDebounce = IntellihideLogic.Debounce()
    private func windowCovers() -> Bool {
        coverDebounce.update(raw: IntellihideWatch.shared.covered(barRect()))
    }

    /// The thin zone at the screen edge that reveals an auto-hidden dock (`thickness` defaults to the dock's setting).
    private func triggerRect(thickness: CGFloat? = nil) -> NSRect {
        let d = dock
        guard let screen = currentScreen, d.edge != .floating else { return .zero }
        let bar = barRect(), sf = screen.frame
        let t = thickness ?? CGFloat(max(1, d.triggerSize))
        switch d.edge {
        case .bottom, .floating: return NSRect(x: bar.minX - 20, y: sf.minY - 1, width: bar.width + 40, height: t + 1)
        case .top: return NSRect(x: bar.minX - 20, y: screen.visibleFrame.maxY - t, width: bar.width + 40, height: t + 1)
        case .left: return NSRect(x: sf.minX - 1, y: bar.minY - 20, width: t + 1, height: bar.height + 40)
        case .right: return NSRect(x: sf.maxX - t, y: bar.minY - 20, width: t + 1, height: bar.height + 40)
        }
    }

    /// Where the cursor is along the bar, in the panel's main-axis coordinates (see `MagState.x`).
    private func mainAxisPosition(_ p: NSPoint) -> CGFloat {
        state.geo.vertical ? panel.frame.maxY - p.y : p.x - panel.frame.minX
    }

    // MARK: Frame step

    /// Starts the frame loop again (or keeps it going) after something that can make the dock move.
    func wake() {
        // The pointer, the keyboard mode or a hotkey may have changed whether this dock belongs on a full-screen display;
        // look once the change has landed (this runs before it for published properties).
        if orderedOutForFullScreen || FullScreenWatch.shared.covers(currentScreen) {
            DispatchQueue.main.async { [weak self] in self?.applyFullScreenPresence() }
        }
        if orderedOutForFullScreen { return }
        resumeLoop()
    }

    private func resumeLoop() {
        quietSince = nil
        guard let link = displayLink else { return }
        if link.isPaused || slowed {
            lastFrame = CACurrentMediaTime() - 1.0 / 60
            if slowed { link.preferredFrameRateRange = .default; slowed = false }
            link.isPaused = false
        }
    }

    /// Nothing moved for a moment: stop the frame loop. Intellihide docks watch other apps' windows, which sends no
    /// events, so theirs slows to 4 Hz instead of stopping.
    private func rest() {
        guard let link = displayLink else { return }
        if dock.effectiveVisibility == .intellihide {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 4, preferred: 4)
            slowed = true
        } else {
            link.isPaused = true
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        SelfTestPerf.frameTicks &+= 1
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastFrame))
        lastFrame = now
        // Hidden because its display is gone: relayout wakes the loop when the display comes back.
        guard !offScreen else { link.isPaused = true; return }
        // Out of a full-screen display altogether (see `applyFullScreenPresence`): nothing to animate until it ends.
        applyFullScreenPresence()
        if orderedOutForFullScreen { link.isPaused = true; return }
        // A right-click menu is open: keep the dock as it is, visible and magnified, until the menu closes.
        if state.menuOpen { link.isPaused = true; return }

        let d = dock
        let s = settings
        let mouse = NSEvent.mouseLocation
        let buttons = NSEvent.pressedMouseButtons

        if d.screenMode == .pointer, !state.visible,
           let cur = currentScreen, !NSMouseInRect(mouse, cur.frame, false) {
            currentScreen = nil
            relayout()
        }

        // A move that lost its gesture end (e.g. cancelled) still finishes when the button is released.
        if state.moving, buttons == 0 { endMove() }

        // Internal drag finished? Dropping on another dock moves the item there instead of removing it.
        if let dragged = state.draggingID, buttons == 0 {
            state.draggingID = nil
            if s.dragOutToRemove, !expandedRect().insetBy(dx: -30, dy: -50).contains(mouse),
               AppDelegate.shared?.dock(under: mouse, except: dockID) == nil {
                withAnimation(.spring(duration: 0.3)) { Store.shared.remove(dragged) }
                NSSound(named: "Pop")?.play()
            }
        }

        let active = state.visible && (state.hovering ? expandedRect() : barRect()).contains(mouse)
        let jiggling = JiggleMode.shared.active
        // Keyboard mode keeps the dock out (even auto-hidden) and magnifies the selected item as if the pointer were on it.
        let keyboard = state.keyboardID != nil
        // An open popover keeps the dock out but needs no frames (nothing moves): the loop may rest under it.
        let inMotion = state.draggingID != nil || state.moving || WindowPreview.isVisible || jiggling || keyboard
        let busy = state.openPopover != nil || inMotion
        // Editing on screen or dragging an icon away ends a popover too (a drag session may never report the button coming up).
        if jiggling || state.draggingID != nil, state.openPopover != nil { closePopover(.edited) }

        // An app in full screen on this display: like the macOS Dock, an edge dock hides and slides in when the
        // pointer is pushed against the edge; a floating dock stays hidden.
        // (Only with 'Show docks in full screen' on, or after an explicit request, does a dock get this far on such a
        // display; the pointer-at-the-edge reveal is the former's.)
        let onFullScreenDisplay = FullScreenWatch.shared.covers(currentScreen)
        let fullScreen = onFullScreenDisplay && !fullScreenReveal
        func autoHideWant(forced: Bool) -> Bool {
            if forced || Date() < peekUntil { return true }
            if state.visible { return active || busy }
            return fullScreen ? pushedAgainstEdge(mouse, buttons: buttons) : triggerRect().contains(mouse)
        }
        var want: Bool
        switch d.effectiveVisibility {
        case .always: want = fullScreen ? !hotkeyOverride && autoHideWant(forced: false) : !hotkeyOverride
        case .manual: want = hotkeyOverride
        case .autoHide: want = autoHideWant(forced: hotkeyOverride)
        case .intellihide:
            if fullScreen { want = !hotkeyOverride && autoHideWant(forced: false) }
            else if windowCovers() { want = autoHideWant(forced: hotkeyOverride) }
            else { want = !hotkeyOverride }
        }
        if d.effectiveVisibility != .intellihide { coverDebounce.reset() }
        if fullScreen && d.edge == .floating && !hotkeyOverride { want = false }
        // Asked for with the hotkey while an app is in full screen: stays until asked again or full screen ends.
        if onFullScreenDisplay && fullScreenReveal { want = true }
        if busy && state.visible { want = true }
        // Editing on screen brings out every dock, auto-hidden or hidden with the hotkey.
        if jiggling || keyboard { want = true }

        if want != state.visible {
            if pendingTarget != want { pendingTarget = want; pendingSince = Date() }
            let delay = want ? d.showDelay : d.hideDelay
            if Date().timeIntervalSince(pendingSince ?? Date()) >= delay {
                let speed = min(4, max(0.2, d.showAnimationSpeed))
                withAnimation(.spring(duration: 0.3 / speed, bounce: d.showAnimation == .slide ? 0.12 : 0)) { state.visible = want }
                if want { panel.orderFrontRegardless() }
                pendingTarget = nil
            }
        } else {
            pendingTarget = nil
        }

        if active != state.hovering {
            if active { state.hovering = true } else { withAnimation(.easeOut(duration: 0.2)) { state.hovering = false } }
        }
        let ignore = !(state.visible && (active || busy))
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }

        // Smoothed magnification: ease the amount in/out instead of snapping.
        // No magnification while editing on screen, so the remove badges hold still under the pointer.
        let inBand = keyboard || (active && bandRect().contains(mouse) && state.draggingID == nil && !state.moving && !jiggling)
        // Smoothing rate: 18/s by default, scaled by the dock's animation speed.
        let k = 1 - exp(-dt * 18 * min(4, max(0.1, d.hoverSpeed)))
        if keyboard {
            // The selected item stands in for the pointer; the magnification glides to it as the selection moves.
            if let i = state.entries.firstIndex(where: { $0.id == state.keyboardID }) {
                let goal = KeyboardNav.restCenter(of: i, entries: state.entries, g: state.geo)
                magX = magAmount < 0.01 || abs(goal - magX) < 0.25 ? goal : magX + (goal - magX) * k
            }
        } else if inBand {
            magX = mainAxisPosition(mouse)
        }
        // Over an item that doesn't magnify (a widget) the wave eases away instead of leaving the widget flat
        // in the middle of a wave.
        var overPlain = false
        if inBand, !state.entries.isEmpty {
            var probe = MagState(); probe.x = magX; probe.amount = 1; probe.inBand = true
            if let i = computeLayout(entries: state.entries, g: state.geo, mag: probe).hoveredIndex, i < state.entries.count {
                let e = state.entries[i]
                if case .pinned(let item) = e.kind, item.kind == .widget, !e.magnifies { overPlain = true }
            }
        }
        let target: CGFloat = inBand && !overPlain ? 1 : 0
        magAmount += (target - magAmount) * k
        if abs(target - magAmount) < 0.003 { magAmount = target }

        var m = state.mag
        m.x = (magX * 2).rounded() / 2
        m.amount = (magAmount * 500).rounded() / 500
        m.inBand = inBand
        if m != state.mag { state.mag = m }

        // Idle stays idle: after a quiet stretch (pointer still and away from the dock, nothing pending, the wave at
        // rest) stop the frame loop. Pointer events and state changes wake it again.
        let quiet = mouse == lastMouse && buttons == 0 && lastButtons == 0 && !active && !inMotion && pendingTarget == nil
            && magAmount == target && Date() >= peekUntil && !(edgeSince != nil && !state.visible)
        lastMouse = mouse
        lastButtons = buttons
        if !quiet { quietSince = nil } else if let since = quietSince {
            if now - since > 0.3, !link.isPaused, !slowed { rest() }
        } else { quietSince = now }
    }

    // MARK: Full screen

    /// The hotkey asked for the dock over a full-screen app; lasts until asked again or the full screen ends.
    private var fullScreenReveal = false
    /// The panel is taken off screen because its display shows a full-screen app.
    private var orderedOutForFullScreen = false

    var screenForReport: NSScreen? { currentScreen }

    /// The dock has no business on this display right now: an app is in full screen (and the dock isn't set to
    /// show there, or asked for with the hotkey or keyboard mode, or being edited on screen).
    var isHiddenForFullScreen: Bool {
        !offScreen && FullScreenWatch.shared.covers(currentScreen) && !settings.showDocksInFullScreen
            && !fullScreenReveal && state.keyboardID == nil && !JiggleMode.shared.active
    }

    /// Keeps the panel out of a full-screen display. The panel joins every Space, so it is part of a full-screen Space
    /// too (measured: a panel with these flags is listed on screen over a full-screen app), and what hides the bar is
    /// only the SwiftUI state, the edge hint capsule and any menu or popover stay drawable. So the panel itself goes
    /// off screen, whatever else is wrong with the detection, and comes back when the display leaves full screen.
    func applyFullScreenPresence() {
        if !FullScreenWatch.shared.covers(currentScreen) { fullScreenReveal = false }
        guard !offScreen else { return }
        if isHiddenForFullScreen {
            guard !orderedOutForFullScreen else { return }
            orderedOutForFullScreen = true
            // What hangs off the dock goes with it.
            MainActor.assumeIsolated {
                StackFan.shared.hide()
                WindowPreview.hide()
            }
            state.openPopover = nil
            state.hovering = false
            state.visible = false
            panel.orderOut(nil)
        } else if orderedOutForFullScreen {
            orderedOutForFullScreen = false
            panel.orderFrontRegardless()
            resumeLoop()
        }
    }

    // MARK: Actions

    /// An app got a new badge: bounce its icon and briefly reveal the dock.
    func notify(_ paths: [String]) {
        guard !offScreen else { return }
        let visiblePaths = Set(state.entries.compactMap { e -> String? in
            switch e.kind {
            case .pinned(let i): return i.kind == .app ? URL(fileURLWithPath: i.path ?? "").standardizedFileURL.path : nil
            case .running(let a): return a.bundleURL?.standardizedFileURL.path
            default: return nil
            }
        })
        let hits = paths.filter { visiblePaths.contains($0) }
        guard !hits.isEmpty else { return }
        if settings.peekOnBadge, dock.effectiveVisibility.hidesAtEdge, !state.visible,
           !FullScreenWatch.shared.covers(currentScreen) {
            peekUntil = Date().addingTimeInterval(3)
            wake()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            for p in hits { self.state.bounce(path: p, times: 3) }
        }
    }

    func toggleVisibility() {
        closeTransients(.dockHidden)
        // On a display with a full-screen app the dock is out of the Space; the hotkey is an explicit request to bring
        // it over the app (and, the next time, to put it away again).
        if FullScreenWatch.shared.covers(currentScreen), !settings.showDocksInFullScreen {
            fullScreenReveal.toggle()
            pendingSince = Date.distantPast
            applyFullScreenPresence()
            wake()
            return
        }
        hotkeyOverride.toggle()
        pendingSince = Date.distantPast
    }

    // MARK: Transient surfaces (popovers, the folder fan, window previews)

    /// Closes this dock's popover. The folder fan follows on its own (it shows only while its folder is open).
    func closePopover(_ reason: TransientReason) {
        if reason != .escape { restoreFocusOnClose = false }
        state.openPopover = nil
    }

    /// Everything hanging off this dock: its popover (and fan) and the window preview.
    func closeTransients(_ reason: TransientReason) {
        let open = state.openPopover
        closePopover(reason)
        MainActor.assumeIsolated {
            if let open { StackFan.shared.hide(owner: StackFan.owner(dock: dockID, popover: open)) }
            WindowPreview.hide()
        }
    }

    /// `openPopover` changed: watch for dismissals while one is open, one popover at a time across docks, and give a
    /// popover with a text field the keyboard.
    private func popoverChanged(_ id: String?) {
        guard let id else {
            popoverDismissal.stop()
            endPopoverFocus()
            return
        }
        for other in AppDelegate.shared?.controllers.values.filter({ $0 !== self }) ?? [] where other.state.openPopover != nil {
            other.closePopover(.replaced)
        }
        restoreFocusOnClose = true
        popoverDismissal.start()
        let front = NSWorkspace.shared.frontmostApplication
        if frontBeforePopover == nil { frontBeforePopover = front?.processIdentifier == getpid() ? nil : front }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.focusPopoverIfTyping(id, attempt: 0) }
    }

    /// The window of the popover on screen (SwiftUI's popover is a child window of the dock's panel).
    var popoverWindow: NSWindow? {
        panel.childWindows?.first { TransientRules.isPopoverName(String(describing: type(of: $0))) }
    }

    /// Only a popover with a text field takes the keyboard (and so brings DockDock to the front); every other popover
    /// leaves the user's app where it is. Gives the popover a moment to appear.
    private func focusPopoverIfTyping(_ id: String, attempt: Int) {
        guard state.openPopover == id else { return }
        guard let window = popoverWindow else {
            if attempt < 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.focusPopoverIfTyping(id, attempt: attempt + 1) } }
            return
        }
        guard PopoverFocus.wantsKeyboard(window) else { return }
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            activatedForPopover = true
        }
        window.makeKey()
        transientLog.info("popover \(id, privacy: .public): took the keyboard for a text field")
    }

    /// The popover closed: if it had pulled DockDock to the front for typing and nothing else of ours wants the
    /// keyboard, the app the user was in gets it back (after Esc; a click elsewhere has chosen its own target).
    private func endPopoverFocus() {
        let prev = frontBeforePopover, restore = restoreFocusOnClose && activatedForPopover
        frontBeforePopover = nil
        activatedForPopover = false
        guard restore, let prev, !prev.isTerminated, NSApp.isActive,
              !NSApp.windows.contains(where: { $0.isVisible && $0.isKeyWindow && !($0 is NSPanel) }) else { return }
        DispatchQueue.main.async { prev.activate(options: []) }
    }

    // MARK: Right-click menus

    /// Opens SwiftUI's menu for the item under the pointer next to that item, on the side away from the screen
    /// edge (see `DockMenuPlacement`). Returns false when there's no menu there, so the click goes on as usual.
    func showContextMenu(_ event: NSEvent) -> Bool {
        guard !offScreen, !state.menuOpen, let host = panel.contentView,
              let menu = host.menu(for: event), !menu.items.isEmpty else { return false }
        let L = computeLayout(entries: state.entries, g: state.geo, mag: state.mag)
        let index = L.hoveredIndex.flatMap { $0 < state.entries.count ? $0 : nil }
        if let i = index, let app = runningApp(state.entries[i]) { DockMenuWindows.insert(into: menu, app: app) }
        if let i = index, let app = runningApp(state.entries[i]) {
            WindowLayoutMenu.insert(into: menu, app: app, enabled: settings.windowLayout)
        }
        if let i = index, let app = runningApp(state.entries[i]) {
            AppRecents.insert(into: menu, bundleID: app.bundleIdentifier, appURL: app.bundleURL)
        }
        // The menu sits on the item at rest, like the macOS Dock's: just above the bar, not above a magnified icon.
        let rest = computeLayout(entries: state.entries, g: state.geo, mag: MagState())

        let mouse = NSEvent.mouseLocation
        let anchor: NSRect
        if let i = index {
            anchor = itemRect(i, rest)
        } else {
            // The bar between items: at the pointer along the bar, just past the bar's outer edge.
            let bar = barRect()
            anchor = state.geo.vertical ? NSRect(x: bar.minX, y: mouse.y, width: bar.width, height: 0)
                                        : NSRect(x: mouse.x, y: bar.minY, width: 0, height: bar.height)
        }
        var bounds: NSRect?
        if let s = currentScreen {
            bounds = NSRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.width, height: s.visibleFrame.maxY - s.frame.minY)
        }
        let origin = DockMenuPlacement.origin(anchor: anchor, size: DockMenuPlacement.visibleSize(menu),
                                              edge: dock.edge, bounds: bounds)
        // The dock holds still at rest while the menu is open.
        magAmount = 0
        state.mag = MagState()
        state.menuOpen = true
        // The menu follows the dock's look: a theme that fixes its text to light or dark gets a menu to match.
        switch dock.theme.text {
        case .auto: break
        case .light: menu.appearance = NSAppearance(named: .aqua)
        case .dark: menu.appearance = NSAppearance(named: .darkAqua)
        }
        DockMenuPlacement.settle(anchor: anchor, edge: dock.edge, bounds: bounds, requested: origin,
                                 estimated: DockMenuPlacement.visibleSize(menu))
        menu.popUp(positioning: nil, at: origin, in: nil)
        state.menuOpen = false
        return true
    }

    /// Item `i` at rest on screen: from the screen edge to the bar's outer edge, along the item's own slot.
    private func itemRect(_ i: Int, _ L: BarLayout) -> NSRect {
        let g = state.geo, f = panel.frame
        var start = L.left + g.pad
        for j in 0..<i { start += state.entries[j].baseWidth + g.spacing }
        let length = state.entries[i].baseWidth
        let depth = g.distance + g.barThickness
        let lo: CGFloat, hi: CGFloat
        if g.vertical { hi = f.maxY - start; lo = hi - length } else { lo = f.minX + start; hi = lo + length }
        return edgeRect(from: 0, depth: depth, lo: lo, hi: hi)
    }

    private func runningApp(_ e: DockEntry) -> NSRunningApplication? {
        switch e.kind {
        case .running(let a): return a
        case .pinned(let item) where item.kind == .app: return RunningApps.shared.app(forPath: item.path ?? "")
        default: return nil
        }
    }

    private func hoveredEntry() -> DockEntry? {
        let L = computeLayout(entries: state.entries, g: state.geo, mag: state.mag)
        guard let i = L.hoveredIndex, i < state.entries.count else { return nil }
        return state.entries[i]
    }

    private func handleScroll(_ e: NSEvent) -> NSEvent? {
        guard e.window === panel else { return e }
        // Vertical scroll over the volume widget changes the volume.
        if abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX), let entry = hoveredEntry(),
           entry.pinnedItem?.widget == .volume {
            VolumeModel.shared.nudge(by: e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.004 : 0.04))
            return nil
        }
        guard settings.scrollToSwitchProfile, dock.allowProfileSwitch, Store.shared.config.profiles.count > 1 else { return e }
        if e.phase == .began || e.phase == .mayBegin { scrollAccum = 0 }
        let dx = e.scrollingDeltaX
        guard abs(dx) > abs(e.scrollingDeltaY) else { return e }
        scrollAccum += dx
        if abs(scrollAccum) > 60, Date().timeIntervalSince(lastScrollSwitch) > 0.45 {
            let dir = scrollAccum > 0 ? -1 : 1
            withAnimation(.spring(duration: 0.3)) { Store.shared.switchProfile(dock: dockID, offset: dir) }
            scrollAccum = 0
            lastScrollSwitch = Date()
        }
        return nil
    }
}
