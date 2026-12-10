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

    /// Set by `--menu-probe` (MenuProbe.swift): told about each menu just before it opens.
    static var settleEnabled = true
    static var probeHook: ((NSMenu, NSPoint, NSRect) -> Void)?

    /// The menu's top-left corner in screen coordinates, kept inside `bounds`.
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

    /// Once the menu's window exists, checks where it really landed and nudges it (and its glass backdrop) if the
    /// size estimate behind `origin` was off, so the gap to the icon is `gap` whatever the menu's real height is.
    /// Logged in category "menu" so a wrong placement shows up in `log show`.
    static func settle(anchor: NSRect, edge: DockEdge, bounds: NSRect?, requested: NSPoint, estimated: NSSize) {
        guard settleEnabled else { return }
        var tries = 0
        let timer = Timer(timeInterval: 0.015, repeats: true) { t in
            tries += 1
            let menuWindows = NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("PopupMenuWindow") }
            guard let main = menuWindows.max(by: { $0.frame.height < $1.frame.height }) ?? menuWindows.first else {
                if tries > 20 { t.invalidate() }
                return
            }
            t.invalidate()
            let f = main.frame
            let want = origin(anchor: anchor, size: f.size, edge: edge, bounds: bounds)
            let dx = want.x - f.minX, dy = (want.y - f.size.height) - f.minY
            Logger(subsystem: "app.dockdock.mac", category: "menu").info("menu requested \(NSStringFromPoint(requested)) estimated \(NSStringFromSize(estimated)) actual \(NSStringFromRect(f)) delta \(dx),\(dy)")
            guard abs(dx) > 3 || abs(dy) > 3, abs(dx) < 400, abs(dy) < 400 else { return }
            for w in NSApp.windows where w.isVisible {
                let n = String(describing: type(of: w))
                if n.contains("PopupMenuWindow") || n.contains("GlassEffectWindow") {
                    w.setFrameOrigin(NSPoint(x: w.frame.minX + dx, y: w.frame.minY + dy))
                }
            }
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

    static func insert(into menu: NSMenu, app: NSRunningApplication) {
        guard AXIsProcessTrusted(), let list = WPWindowSource.axWindows(pid: app.processIdentifier), !list.isEmpty else { return }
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
