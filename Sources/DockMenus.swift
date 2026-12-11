import AppKit
import os
import ApplicationServices

/// Right-click menus on a dock open the way the macOS Dock's do: next to the item on the side away from the screen
/// edge, centred on it, instead of under the pointer where they cover the neighbouring icons.
///
/// SwiftUI still builds every menu from the `.contextMenu` on the item that was clicked (`NSView.menu(for:)` hands
/// it over); `DockController.showContextMenu` only decides where it opens, and adds the app's open windows at the top.
enum DockMenuPlacement {
    /// Gap between the item and the menu.
    static let gap: CGFloat = 6

    /// `popUp(positioning: nil, at: p)` puts the menu's TOP edge this far above `p.y`, not on it (the menu's own top
    /// padding; measured on macOS 26 and 27 for every menu height, item count and screen edge, x is exact). Aim
    /// `popUpPoint` at the wanted top-left and the menu's visible rect lands where `origin` says.
    static let popUpRise: CGFloat = 5
    /// Closer than this to the wanted spot is right.
    static let tolerance: CGFloat = 1.5

    /// `--menu-probe` only (MenuProbe.swift): told about each menu just before it opens; `settleEnabled` and
    /// `probeBias` let the probe watch the raw placement and prove that the correction works.
    static var settleEnabled = true
    static var probeBias: CGFloat = 0
    static var probeHook: ((NSMenu, NSPoint, NSRect) -> Void)?

    /// The visible menu's top-left corner in screen coordinates, kept inside `bounds`.
    static func origin(anchor: NSRect, size: NSSize, edge: DockEdge, bounds: NSRect?) -> NSPoint {
        var x: CGFloat, top: CGFloat
        switch edge {
        case .bottom, .floating: x = anchor.midX - size.width / 2; top = anchor.maxY + gap + size.height
        case .top: x = anchor.midX - size.width / 2; top = anchor.minY - gap
        case .left: x = anchor.maxX + gap; top = anchor.midY + size.height / 2
        case .right: x = anchor.minX - gap - size.width; top = anchor.midY + size.height / 2
        }
        if let b = bounds {
            x = min(max(x, b.minX + 4), b.maxX - size.width - 4)
            top = min(max(top, b.minY + size.height + 4), b.maxY - 4)
        }
        return NSPoint(x: x.rounded(), y: top.rounded())
    }

    /// The rect the visible menu should fill (screen coordinates, origin at the bottom-left).
    static func wantedFrame(anchor: NSRect, size: NSSize, edge: DockEdge, bounds: NSRect?) -> NSRect {
        let o = origin(anchor: anchor, size: size, edge: edge, bounds: bounds)
        return NSRect(x: o.x, y: o.y - size.height, width: size.width, height: size.height)
    }

    /// What to hand to `popUp` so the visible menu's top-left lands on `topLeft`.
    static func popUpPoint(forTopLeft topLeft: NSPoint) -> NSPoint {
        NSPoint(x: topLeft.x, y: topLeft.y - popUpRise)
    }

    /// How far to move a menu that is `actual` so it fills `wanted`; nil when it is close enough, or so far off
    /// (`limit`) that something else is going on and moving it would only make it worse.
    static func correction(actual: NSRect, wanted: NSRect, limit: CGFloat = 400) -> NSSize? {
        let dx = wanted.minX - actual.minX, dy = wanted.minY - actual.minY
        guard abs(dx) > tolerance || abs(dy) > tolerance, abs(dx) < limit, abs(dy) < limit else { return nil }
        return NSSize(width: dx, height: dy)
    }

    private static func className(_ w: NSWindow) -> String { String(describing: type(of: w)) }
    private static func popupWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && className($0).contains("PopupMenuWindow") }
    }
    private static func glassWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && className($0).contains("GlassEffectWindow") }
    }

    /// The part of a glass backdrop window that is the menu's visible background, in screen coordinates.
    private static func visibleRect(ofGlass g: NSWindow) -> NSRect {
        guard let c = g.contentView else { return g.frame }
        return NSRect(x: g.frame.minX + c.frame.minX, y: g.frame.minY + c.frame.minY, width: c.frame.width, height: c.frame.height)
    }

    /// Once the menu's window exists, checks where it really landed and moves it if it isn't where `wantedTopLeft`
    /// puts it for the size it really has (the estimate behind it can be off: other items, a menu that macOS
    /// shrank). The menu's glass backdrop is a second window that follows the first on its own, so only what is
    /// still off afterwards is moved (moving both by the full distance, as an earlier version did, put the menu
    /// twice as far off). Menus from before this one (still fading out) are left alone.
    /// Logged in category "menu" (public values) so a wrong placement shows up in `log show`.
    static func settle(anchor: NSRect, edge: DockEdge, bounds: NSRect?, requestedTopLeft: NSPoint, estimated: NSSize) {
        guard settleEnabled else { return }
        let before = Set((popupWindows() + glassWindows()).map(\.windowNumber))
        var tries = 0
        let timer = Timer(timeInterval: 0.015, repeats: true) { t in
            tries += 1
            let fresh = popupWindows().filter { !before.contains($0.windowNumber) }
            guard let menu = fresh.max(by: { $0.frame.height < $1.frame.height }) else {
                if tries > 20 {
                    t.invalidate()
                    Logger(subsystem: "app.dockdock.mac", category: "menu").info("menu: no menu window appeared (requested top-left \(NSStringFromPoint(requestedTopLeft), privacy: .public))")
                }
                return
            }
            t.invalidate()
            let f = menu.frame
            let wanted = wantedFrame(anchor: anchor, size: f.size, edge: edge, bounds: bounds)
            var note = "ok"
            if let d = correction(actual: f, wanted: wanted) {
                menu.setFrameOrigin(NSPoint(x: f.minX + d.width, y: f.minY + d.height))
                // The glass backdrop: whatever its own following left over.
                for g in glassWindows() where !before.contains(g.windowNumber) {
                    let v = visibleRect(ofGlass: g)
                    let rest = NSPoint(x: menu.frame.minX - v.minX, y: menu.frame.minY - v.minY)
                    if abs(rest.x) > 0.5 || abs(rest.y) > 0.5 { g.setFrameOrigin(NSPoint(x: g.frame.minX + rest.x, y: g.frame.minY + rest.y)) }
                }
                note = "moved by \(d.width),\(d.height)"
            }
            Logger(subsystem: "app.dockdock.mac", category: "menu").info("menu: edge \(edge.rawValue, privacy: .public) anchor \(NSStringFromRect(anchor), privacy: .public) bounds \(bounds.map { NSStringFromRect($0) } ?? "none", privacy: .public) estimated \(NSStringFromSize(estimated), privacy: .public) top-left asked \(NSStringFromPoint(requestedTopLeft), privacy: .public) appeared \(NSStringFromRect(f), privacy: .public) wanted \(NSStringFromRect(wanted), privacy: .public) \(note, privacy: .public)")
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// The menu's size without its Option-key alternates: they only show in place of another item while ⌥ is held,
    /// but `NSMenu.size` counts them.
    static func visibleSize(_ menu: NSMenu) -> NSSize {
        let alts = menu.items.enumerated().filter { $0.element.isAlternate }
        guard !alts.isEmpty else { return menu.size }
        for a in alts.reversed() { menu.removeItem(at: a.offset) }
        let size = menu.size
        for a in alts { menu.insertItem(a.element, at: a.offset) }
        return size
    }
}

/// The app's windows at the top of its menu, like the macOS Dock: click one to bring it forward, ◆ marks a minimised
/// one. Needs Accessibility; without it the menu simply has no window list.
enum DockMenuWindows {
    static let limit = 12

    /// Returns the windows it read (nil when it couldn't ask), so the Move & Resize entry can reuse them.
    @discardableResult
    static func insert(into menu: NSMenu, app: NSRunningApplication) -> [WPWindow]? {
        guard AXIsProcessTrusted(), let list = WPWindowSource.axWindows(pid: app.processIdentifier) else { return nil }
        guard !list.isEmpty else { return list }
        let name = app.localizedName ?? "Window"
        // Below the "App name" header when the menu shows one.
        var at = menu.items.count > 1 && menu.items[0].title == name && menu.items[1].isSeparatorItem ? 2 : 0
        let pid = app.processIdentifier
        for w in list.prefix(limit) {
            let item = ClosureMenuItem(title: title(w.title.isEmpty ? name : w.title, minimized: w.minimized)) {
                WPWindowSource.focus(w, pid: pid)
            }
            menu.insertItem(item, at: at)
            at += 1
        }
        menu.insertItem(.separator(), at: at)
        return list
    }

    static func title(_ t: String, minimized: Bool) -> String {
        let short = t.count > 60 ? String(t.prefix(57)) + "…" : t
        return minimized ? "◆ " + short : short
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}
