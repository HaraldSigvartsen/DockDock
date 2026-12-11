import AppKit
import ApplicationServices
import os

private let layoutLog = Logger(subsystem: "app.dockdock.mac", category: "layout")

// MARK: - Window layout actions (Move & Resize)
//
// macOS 15 added "Move & Resize" to the Window menu and the green button's hover menu: left or right half, top or
// bottom half, quarters, Fill, Center and Return to Previous Size. Apps like Rectangle do the same through
// Accessibility and take the room the Dock reserves out of `NSScreen.visibleFrame`. This is that, for DockDock:
// the same actions from an app's right-click menu and from its window previews, working inside the area that is
// free of the macOS Dock, the menu bar *and* any always-visible DockDock bar (the same strip "keep windows clear"
// guards). It needs Accessibility; without it the actions simply aren't offered.

enum WindowLayoutAction: String, CaseIterable, Identifiable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case fill, center, restore

    var id: String { rawValue }

    /// The names macOS uses in its Window ▸ Move & Resize menu.
    var title: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Top"
        case .bottom: return "Bottom"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        case .fill: return "Fill"
        case .center: return "Center"
        case .restore: return "Return to Previous Size"
        }
    }

    var symbol: String {
        switch self {
        case .left: return "rectangle.lefthalf.filled"
        case .right: return "rectangle.righthalf.filled"
        case .top: return "rectangle.tophalf.filled"
        case .bottom: return "rectangle.bottomhalf.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .fill: return "rectangle.inset.filled"
        case .center: return "rectangle.center.inset.filled"
        case .restore: return "arrow.uturn.backward"
        }
    }

    /// Groups as macOS lists them (separated by a divider in the menu).
    static let menuGroups: [[WindowLayoutAction]] = [
        [.fill, .center],
        [.left, .right, .top, .bottom],
        [.topLeft, .topRight, .bottomLeft, .bottomRight],
        [.restore],
    ]

    /// The few actions a window preview card offers on hover (the rest are in the app's menu).
    static let previewStrip: [WindowLayoutAction] = [.left, .right, .fill, .topLeft, .topRight, .bottomLeft, .bottomRight]
}

/// The geometry, as plain data so it can be self-tested. Rects are AppKit screen coordinates (origin bottom left).
enum WindowLayoutMath {
    /// What "Tiled windows have margins" adds around and between tiled windows (System Settings ▸ Desktop & Dock).
    static let tileMargin: CGFloat = 8
    /// Below this a window is not shrunk into a tile: apps refuse smaller sizes anyway.
    static let minSide: CGFloat = 120

    /// The room windows may use on one display: its visibleFrame (menu bar and the macOS Dock already left out) minus
    /// the strip of each always-visible DockDock bar on that display (`ClearanceZone.boundary`).
    static func usableArea(visible: CGRect, screen: CGRect, zones: [ClearanceZone]) -> CGRect {
        var r = visible
        for z in zones where z.screen == screen {
            switch z.edge {
            case .bottom: if z.boundary > r.minY { r = CGRect(x: r.minX, y: z.boundary, width: r.width, height: r.maxY - z.boundary) }
            case .top: if z.boundary < r.maxY { r = CGRect(x: r.minX, y: r.minY, width: r.width, height: z.boundary - r.minY) }
            case .left: if z.boundary > r.minX { r = CGRect(x: z.boundary, y: r.minY, width: r.maxX - z.boundary, height: r.height) }
            case .right: if z.boundary < r.maxX { r = CGRect(x: r.minX, y: r.minY, width: z.boundary - r.minX, height: r.height) }
            case .floating: break
            }
        }
        return r
    }

    /// The frame a window gets for an action, or nil for `.restore` (which needs the remembered frame).
    static func frame(_ action: WindowLayoutAction, in area: CGRect, current: CGRect, margin: CGFloat) -> CGRect? {
        let inner = area.insetBy(dx: margin, dy: margin)
        guard inner.width > 0, inner.height > 0 else { return nil }
        let halfW = ((inner.width - margin) / 2).rounded(.down), halfH = ((inner.height - margin) / 2).rounded(.down)
        let rightX = inner.maxX - halfW, topY = inner.maxY - halfH
        switch action {
        case .fill: return inner
        case .left: return CGRect(x: inner.minX, y: inner.minY, width: halfW, height: inner.height)
        case .right: return CGRect(x: rightX, y: inner.minY, width: halfW, height: inner.height)
        case .top: return CGRect(x: inner.minX, y: topY, width: inner.width, height: halfH)
        case .bottom: return CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: halfH)
        case .topLeft: return CGRect(x: inner.minX, y: topY, width: halfW, height: halfH)
        case .topRight: return CGRect(x: rightX, y: topY, width: halfW, height: halfH)
        case .bottomLeft: return CGRect(x: inner.minX, y: inner.minY, width: halfW, height: halfH)
        case .bottomRight: return CGRect(x: rightX, y: inner.minY, width: halfW, height: halfH)
        case .center:
            // Keeps the window's size (shrunk to fit), like macOS's Center.
            let w = min(current.width, inner.width), h = min(current.height, inner.height)
            return CGRect(x: (inner.midX - w / 2).rounded(), y: (inner.midY - h / 2).rounded(), width: w, height: h)
        case .restore: return nil
        }
    }

    /// When an app refuses to get as small as the tile (its minimum size), keep the window inside the area and
    /// anchored to the side of the tile it was meant for, instead of letting it hang off the screen.
    static func settled(target: CGRect, actual: CGSize, in area: CGRect) -> CGRect {
        var r = CGRect(origin: target.origin, size: actual)
        if actual.width > target.width + 0.5 {
            // The tile was on the right half: grow leftwards; otherwise grow rightwards.
            if target.midX > area.midX { r.origin.x = target.maxX - actual.width }
        }
        if actual.height > target.height + 0.5 {
            // The tile was the top half: the top edge stays (growing downwards); a bottom tile grows upwards.
            r.origin.y = target.midY > area.midY ? target.maxY - actual.height : target.minY
        }
        r.origin.x = min(max(r.origin.x, area.minX), max(area.minX, area.maxX - r.width))
        r.origin.y = min(max(r.origin.y, area.minY), max(area.minY, area.maxY - r.height))
        return r
    }

    /// The index of the display a window mostly sits on (largest overlap), or the nearest one's.
    static func screenIndex(for window: CGRect, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let overlaps = screens.map { s -> CGFloat in let i = s.intersection(window); return i.isNull ? 0 : i.width * i.height }
        if let best = overlaps.max(), best > 0 { return overlaps.firstIndex(of: best) }
        let c = CGPoint(x: window.midX, y: window.midY)
        return screens.indices.min { dist(c, screens[$0]) < dist(c, screens[$1]) }
    }

    private static func dist(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    /// True when a window already fills a tile (within a couple of points): used to mark the active action.
    static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }
}

/// Frames a window had before an action moved it (for Return to Previous Size). Bounded; the newest wins.
struct WindowLayoutHistory {
    private(set) var entries: [(id: Int, frame: CGRect)] = []
    static let limit = 32

    mutating func remember(id: Int, frame: CGRect) {
        entries.removeAll { $0.id == id }
        entries.append((id, frame))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    mutating func take(id: Int) -> CGRect? {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return entries.remove(at: i).frame
    }

    func has(id: Int) -> Bool { entries.contains { $0.id == id } }
}

// MARK: - Applying an action to a real window

enum WindowLayout {
    private static var history = WindowLayoutHistory()

    /// Whether the actions are offered at all: Accessibility is needed to move another app's window.
    static var available: Bool { AXIsProcessTrusted() }

    /// Whether tiled windows get gaps: follows System Settings ▸ Desktop & Dock ▸ "Tiled windows have margins",
    /// which macOS stores in com.apple.WindowManager (on when the key was never written).
    static var tileMargin: CGFloat {
        let v = UserDefaults(suiteName: "com.apple.WindowManager")?.object(forKey: "EnableTiledWindowMargins") as? Bool
        return (v ?? true) ? WindowLayoutMath.tileMargin : 0
    }

    /// The window an app's menu acts on: the focused one, else the main one, else the first open standard window.
    /// `listed` is the window list the menu already fetched (DockMenuWindows), so it isn't asked for again. The first
    /// answer of "can't complete" (a hung app, 0.6 s each) ends the search: the right-click menu runs on the main thread.
    static func targetWindow(of app: NSRunningApplication, listed: [WPWindow]? = nil) -> AXUIElement? {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.6)
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            let (w, err) = attrResult(ax, name)
            if err == .cannotComplete { return nil }
            if let w, CFGetTypeID(w) == AXUIElementGetTypeID() {
                let el = w as! AXUIElement
                if isLayoutWindow(el) { return el }
            }
        }
        let all: [AXUIElement]
        if let listed { all = listed.compactMap(\.ax) } else {
            let (v, err) = attrResult(ax, kAXWindowsAttribute)
            if err == .cannotComplete { return nil }
            all = (v as? [AXUIElement]) ?? []
        }
        for el in all where isLayoutWindow(el) { return el }
        return nil
    }

    /// An open, standard, resizable window (dialogs, sheets and full-screen windows are left alone).
    static func isLayoutWindow(_ el: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(el, 0.6)
        guard attr(el, kAXRoleAttribute) as? String == kAXWindowRole,
              attr(el, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              (attr(el, kAXMinimizedAttribute) as? Bool) != true,
              (attr(el, "AXFullScreen") as? Bool) != true else { return false }
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(el, kAXSizeAttribute as CFString, &settable) == .success && settable.boolValue
    }

    /// True when the app has a window these actions can move.
    static func canArrange(_ app: NSRunningApplication) -> Bool { available && targetWindow(of: app) != nil }

    @discardableResult
    static func perform(_ action: WindowLayoutAction, on window: AXUIElement, activate app: NSRunningApplication? = nil) -> Bool {
        guard available, let current = frame(of: window) else { return false }
        let id = Int(truncatingIfNeeded: CFHash(window))
        let screens = NSScreen.screens
        guard let si = WindowLayoutMath.screenIndex(for: current, screens: screens.map(\.frame)) else { return false }
        let screen = screens[si]
        let zones = (AppDelegate.shared?.orderedControllers ?? []).compactMap(\.clearanceZone)
        // A display showing full screen has no dock bar; use the plain visible frame.
        let live = zones.filter { z in !FullScreenWatch.shared.covers(NSScreen.screens.first { $0.frame == z.screen }) }
        let area = WindowLayoutMath.usableArea(visible: screen.visibleFrame, screen: screen.frame, zones: live)

        var target: CGRect
        if action == .restore {
            guard let before = history.take(id: id) else { layoutLog.info("restore: nothing remembered"); return false }
            target = before
        } else {
            guard let t = WindowLayoutMath.frame(action, in: area, current: current, margin: tileMargin),
                  t.width >= WindowLayoutMath.minSide || action == .center,
                  t.height >= WindowLayoutMath.minSide || action == .center else { return false }
            // Asking for what the window already has leaves the remembered size alone.
            if !WindowLayoutMath.matches(current, t) { history.remember(id: id, frame: current) }
            target = t
        }
        if let app { if app.isHidden { app.unhide() }; app.activate(options: []) }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        place(window, target, area: action == .restore ? nil : area)
        layoutLog.info("\(action.rawValue, privacy: .public) \(NSStringFromRect(current), privacy: .public) -> \(NSStringFromRect(target), privacy: .public) area=\(NSStringFromRect(area), privacy: .public)")
        return true
    }

    /// Size, position, size again: an app that clamps to its minimum size reports the real one the second time,
    /// and a window moved across displays first gets room to take the new size.
    private static func place(_ window: AXUIElement, _ target: CGRect, area: CGRect?) {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func setSize(_ s: CGSize) {
            var v = s
            if let value = AXValueCreate(.cgSize, &v) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) }
        }
        func setPos(_ r: CGRect) {
            var v = WindowClearanceMath.axPosition(of: r, primaryTop: top)
            if let value = AXValueCreate(.cgPoint, &v) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) }
        }
        setSize(target.size)
        setPos(target)
        setSize(target.size)
        guard let area, let actual = frame(of: window) else { return }
        if actual.width > target.width + 0.5 || actual.height > target.height + 0.5 {
            setPos(WindowLayoutMath.settled(target: target, actual: actual.size, in: area))
        }
    }

    /// The window's frame in AppKit coordinates.
    static func frame(of window: AXUIElement) -> CGRect? {
        guard let p = attr(window, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attr(window, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return WindowClearanceMath.appKitFrame(axPosition: pt, size: sz, primaryTop: top)
    }

    static func hasPreviousSize(_ window: AXUIElement) -> Bool { history.has(id: Int(truncatingIfNeeded: CFHash(window))) }

    private static func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    private static func attrResult(_ el: AXUIElement, _ name: String) -> (CFTypeRef?, AXError) {
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, name as CFString, &v)
        return (err == .success ? v : nil, err)
    }
}

// MARK: - Right-click menu

/// "Move & Resize ▸" in a running app's menu, after its window list. Hidden without Accessibility, when the app
/// has no window to move, or with the setting off (Settings ▸ General ▸ Window layout).
enum WindowLayoutMenu {
    /// `listed`: the windows DockMenuWindows already read for this menu, reused instead of asking the app again.
    static func insert(into menu: NSMenu, app: NSRunningApplication, enabled: Bool, listed: [WPWindow]? = nil) {
        guard enabled, WindowLayout.available, let window = WindowLayout.targetWindow(of: app, listed: listed) else { return }
        let sub = NSMenu(title: "Move & Resize")
        for (gi, group) in WindowLayoutAction.menuGroups.enumerated() {
            if gi > 0 { sub.addItem(.separator()) }
            for action in group {
                if action == .restore, !WindowLayout.hasPreviousSize(window) { continue }
                let item = ClosureMenuItem(title: action.title) {
                    WindowLayout.perform(action, on: window, activate: app)
                }
                item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.title)
                sub.addItem(item)
            }
        }
        if sub.items.last?.isSeparatorItem == true { sub.removeItem(at: sub.items.count - 1) }
        let parent = NSMenuItem(title: "Move & Resize", action: nil, keyEquivalent: "")
        parent.submenu = sub
        let at = insertionIndex(in: menu, appName: app.localizedName ?? "")
        menu.insertItem(parent, at: at)
        menu.insertItem(.separator(), at: min(at + 1, menu.items.count))
    }

    /// Just after the window list at the top of the menu (below the app-name header when there is one): the first
    /// slot after the first separator that follows the header. Like macOS, window items come first.
    static func insertionIndex(in menu: NSMenu, appName: String) -> Int {
        var at = menu.items.count > 1 && menu.items[0].title == appName && menu.items[1].isSeparatorItem ? 2 : 0
        while at < menu.items.count, !menu.items[at].isSeparatorItem { at += 1 }
        return min(at + 1, menu.items.count)
    }
}
