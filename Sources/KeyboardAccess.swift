import AppKit
import Carbon
import SwiftUI

// MARK: - Shortcut

/// A global shortcut as the user records it: a Carbon key code and Carbon modifier bits (what `RegisterEventHotKey`
/// takes, so no Accessibility permission), plus the key's label for the Settings page.
struct KeyShortcut: Codable, Equatable {
    var keyCode: Int
    var modifiers: Int
    var key: String

    static let `default` = KeyShortcut(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey, key: "D")

    /// Needs ⌃, ⌥ or ⌘, or it would swallow ordinary typing everywhere.
    var isValid: Bool { modifiers & (controlKey | optionKey | cmdKey) != 0 }

    /// Already taken by DockDock's own ⌃⌥⌘ shortcuts.
    var isReserved: Bool {
        modifiers == (controlKey | optionKey | cmdKey)
            && ([kVK_ANSI_D, kVK_ANSI_E] + HotKeys.numberKeys).contains(keyCode)
    }

    /// The caps drawn on the Settings page, in the order macOS writes them.
    var caps: [String] {
        var out: [String] = []
        if modifiers & controlKey != 0 { out.append("⌃") }
        if modifiers & optionKey != 0 { out.append("⌥") }
        if modifiers & shiftKey != 0 { out.append("⇧") }
        if modifiers & cmdKey != 0 { out.append("⌘") }
        return out + [key]
    }

    static func carbonModifiers(_ f: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if f.contains(.control) { m |= controlKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.shift) { m |= shiftKey }
        if f.contains(.command) { m |= cmdKey }
        return m
    }

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// The shortcut a key press makes, nil for one without a usable modifier.
    static func from(keyCode: Int, flags: NSEvent.ModifierFlags, characters: String?) -> KeyShortcut? {
        let label = specialKeys[keyCode] ?? (characters ?? "").uppercased()
        guard !label.isEmpty else { return nil }
        let s = KeyShortcut(keyCode: keyCode, modifiers: carbonModifiers(flags), key: label)
        return s.isValid ? s : nil
    }
}

// MARK: - Selection logic (pure, so the self-test can run it)

enum KeyboardNav {
    enum Action: Equatable { case previous, next, activate, menu, leave }

    /// What a key does in keyboard mode. ←/→ move along a horizontal dock, ↑/↓ along a vertical one; the arrow that
    /// points away from the screen edge opens the menu (↑ for a bottom dock, ↓ for a top dock), like the macOS Dock.
    static func action(keyCode: UInt16, edge: DockEdge) -> Action? {
        switch Int(keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: return .activate
        case kVK_Escape: return .leave
        default: break
        }
        let vertical = edge.isVertical
        switch Int(keyCode) {
        case kVK_LeftArrow: return vertical ? (edge == .right ? .menu : nil) : .previous
        case kVK_RightArrow: return vertical ? (edge == .left ? .menu : nil) : .next
        case kVK_UpArrow: return vertical ? .previous : (edge == .top ? nil : .menu)
        case kVK_DownArrow: return vertical ? .next : (edge == .top ? .menu : nil)
        default: return nil
        }
    }

    /// Items you can land on: everything but dividers, separators and the floating dock's grip.
    static func isSelectable(_ e: DockEntry) -> Bool {
        switch e.kind {
        case .divider, .grip: return false
        case .pinned(let i): return i.kind != .separator
        case .running, .addButton: return true
        }
    }

    /// The name type-to-select matches against (the same one the hover label shows).
    static func name(of e: DockEntry) -> String {
        switch e.kind {
        case .running(let app): return app.localizedName ?? ""
        case .addButton: return "Add"
        case .pinned(let item):
            if let l = item.customLabel, !l.isEmpty { return l }
            if item.kind == .app, let n = RunningApps.shared.app(forPath: item.path ?? "")?.localizedName { return n }
            return item.displayName
        default: return ""
        }
    }

    /// Next position after moving `delta` places in a list of `count`, wrapping at both ends. With nothing selected
    /// yet, a step forward lands on the first item and a step back on the last.
    static func move(from current: Int?, by delta: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let c = current else { return delta >= 0 ? 0 : count - 1 }
        return ((c + delta) % count + count) % count
    }

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// The item type-to-select lands on. One letter jumps to the *next* item starting with it (pressing it again
    /// cycles); a longer prefix stays on the current item while that still matches. Repeating one letter quickly
    /// ("ss") cycles too, as in the macOS Dock and Finder.
    static func match(_ typed: String, names: [String], current: Int?) -> Int? {
        let t = fold(typed), n = names.count
        guard !t.isEmpty, n > 0 else { return nil }
        func search(_ prefix: String, advance: Bool) -> Int? {
            let base = current.map { advance ? $0 + 1 : $0 } ?? 0
            for k in 0..<n {
                let i = ((base + k) % n + n) % n
                if fold(names[i]).hasPrefix(prefix) { return i }
            }
            return nil
        }
        if let hit = search(t, advance: t.count == 1) { return hit }
        if t.count > 1, t.allSatisfy({ $0 == t.first }) { return search(String(t.prefix(1)), advance: true) }
        return nil
    }

    /// Letters typed within a second of each other build one prefix.
    struct TypeAhead {
        static let timeout: TimeInterval = 1.0
        private(set) var text = ""
        private var last = Date.distantPast

        mutating func add(_ s: String, at now: Date = Date()) -> String {
            if now.timeIntervalSince(last) > Self.timeout { text = "" }
            text += s
            last = now
            return text
        }

        mutating func reset() { text = ""; last = .distantPast }
    }

    /// Item `index`'s centre along the bar's main axis with the bar at rest (what the pointer would be over).
    static func restCenter(of index: Int, entries: [DockEntry], g: DockGeometry) -> CGFloat {
        var x = g.baseStart + g.pad
        for e in entries.prefix(index) { x += e.baseWidth + g.spacing }
        return x + (index < entries.count ? entries[index].baseWidth / 2 : 0)
    }

    /// A point inside item `index` in the panel's own (window) coordinates, as the dock currently draws it.
    /// The menu's items come from the view under this point (`NSView.menu(for:)`), the same as for a right-click.
    static func windowPoint(ofItem index: Int, entries: [DockEntry], g: DockGeometry, mag: MagState, edge: DockEdge) -> NSPoint {
        let L = computeLayout(entries: entries, g: g, mag: mag)
        var main = L.left + g.pad
        for (j, e) in entries.enumerated().prefix(index) { main += e.baseWidth * (j < L.scales.count ? L.scales[j] : 1) + g.spacing }
        if index < entries.count { main += entries[index].baseWidth * (index < L.scales.count ? L.scales[index] : 1) / 2 }
        let cross = g.distance + g.pad + g.crossSize / 2
        let w = g.panelSize.width, h = g.panelSize.height
        switch edge {
        case .bottom, .floating: return NSPoint(x: main, y: cross)
        case .top: return NSPoint(x: main, y: h - cross)
        case .left: return NSPoint(x: cross, y: h - main)
        case .right: return NSPoint(x: w - cross, y: h - main)
        }
    }

    /// Which dock to focus: the first one on the display under the pointer, else the first one at all.
    /// `panelCentres` has one entry per dock (nil when it is off screen), in the order docks are listed.
    static func pickDock(panelCentres: [NSPoint?], mouse: NSPoint, screens: [NSRect]) -> Int? {
        let screen = screens.first { NSMouseInRect(mouse, $0, false) }
        if let screen, let i = panelCentres.firstIndex(where: { $0.map { NSMouseInRect($0, screen, false) } ?? false }) { return i }
        return panelCentres.firstIndex { $0 != nil }
    }
}

// MARK: - Keyboard mode

/// ⌃⌥D puts the keyboard on a dock, like ⌃Fn A on the macOS Dock.
///
/// How keys arrive: the dock's panel is non-activating, so clicking it never takes focus from the frontmost app.
/// For keyboard mode the panel does `makeKey()` anyway: a non-activating panel can be the key window without the
/// app becoming active, so the app you were in keeps its menu bar and its place when you leave with Esc. A local
/// `keyDown` monitor on top of that reads the keys. No event tap and no Accessibility permission. If macOS
/// refuses the key status (the panel isn't key after `makeKey`), DockDock activates itself for the duration.
///
/// Nothing is installed while keyboard mode is off, so it costs nothing at idle.
final class KeyboardAccess {
    static let shared = KeyboardAccess()

    private(set) weak var controller: DockController?
    private var keyMonitor: Any?
    private var mouseMonitors: [Any] = []
    private var resignObserver: NSObjectProtocol?
    private var typeAhead = KeyboardNav.TypeAhead()
    private var previousApp: NSRunningApplication?

    var isActive: Bool { controller != nil }

    func toggle() { isActive ? end() : begin() }

    // MARK: Enter and leave

    func begin() {
        guard controller == nil, Store.shared.settings.keyboardAccess, !JiggleMode.shared.active,
              let app = AppDelegate.shared else { return }
        let list = app.orderedControllers
        guard let i = KeyboardNav.pickDock(panelCentres: list.map { $0.offScreen ? nil : NSPoint(x: $0.panel.frame.midX, y: $0.panel.frame.midY) },
                                           mouse: NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame)) else { return }
        let c = list[i]
        guard let first = selectable(c).first else { return }
        controller = c
        typeAhead.reset()
        c.closeTransients(.edited)
        c.state.keyboardID = c.state.entries[first].id
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == getpid() ? nil : front

        c.panel.orderFrontRegardless()
        c.panel.makeKey()
        if !c.panel.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            c.panel.makeKey()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.handle(e) ?? e }
        // A click anywhere else leaves keyboard mode (and the click goes on as usual).
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in self?.end(restoreFocus: false) }) {
            mouseMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] e in
            if self?.controller?.state.menuOpen != true { self?.end(restoreFocus: false) }
            return e
        }) { mouseMonitors.append(m) }
        // Switching to another app or window ends it too.
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: c.panel,
                                                                queue: .main) { [weak self] _ in
            if self?.controller?.state.menuOpen != true { self?.end(restoreFocus: false) }
        }
    }

    /// Leaves keyboard mode. `restoreFocus` hands the keyboard back to the app that had it (Esc); after a click or
    /// an app launch the system has already moved focus on.
    func end(restoreFocus: Bool = true) {
        guard let c = controller else { return }
        controller = nil
        c.state.keyboardID = nil
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
        resignObserver = nil
        let prev = previousApp
        previousApp = nil
        if restoreFocus, c.panel.isKeyWindow {
            // Taking the panel off screen for a moment drops its key status; then the app that had focus gets it back.
            c.panel.orderOut(nil)
            c.panel.orderFrontRegardless()
            prev?.activate(options: [])
        }
    }

    // MARK: Keys

    private func selectable(_ c: DockController) -> [Int] {
        c.state.entries.indices.filter { KeyboardNav.isSelectable(c.state.entries[$0]) }
    }

    private func handle(_ e: NSEvent) -> NSEvent? {
        guard let c = controller else { return e }
        // Keys for other windows of ours (Settings) are none of our business.
        guard e.window === c.panel || e.window == nil else { return e }
        let list = selectable(c)
        guard !list.isEmpty else { end(); return nil }
        let current = c.state.keyboardID.flatMap { id in list.firstIndex { c.state.entries[$0].id == id } }

        switch KeyboardNav.action(keyCode: e.keyCode, edge: c.dock.edge) {
        case .leave: end()
        case .previous: select(KeyboardNav.move(from: current, by: -1, count: list.count), list, c)
        case .next: select(KeyboardNav.move(from: current, by: 1, count: list.count), list, c)
        case .activate:
            if let current { activate(c.state.entries[list[current]], in: c) }
        case .menu:
            if let current { openMenu(at: list[current], in: c) }
        case nil:
            let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
            if e.modifierFlags.intersection(blocked).isEmpty, let ch = e.charactersIgnoringModifiers, ch.count == 1,
               ch.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
                let typed = typeAhead.add(ch)
                let names = list.map { KeyboardNav.name(of: c.state.entries[$0]) }
                if let hit = KeyboardNav.match(typed, names: names, current: current) { select(hit, list, c) }
            }
        }
        // Everything is ours while the dock has the keyboard, so nothing beeps or types into the app behind.
        return nil
    }

    private func select(_ position: Int?, _ list: [Int], _ c: DockController) {
        guard let p = position, p < list.count else { return }
        c.state.keyboardID = c.state.entries[list[p]].id
    }

    // MARK: Actions

    /// Return or Space: what a click on the item does. Items that open a popover or another app give the keyboard up.
    private func activate(_ entry: DockEntry, in c: DockController) {
        let st = c.state
        let env = DockEnv(dock: c.dock, global: c.settings)
        switch entry.kind {
        case .running(let app):
            end(restoreFocus: false)
            AppActions.openFromDock(path: app.bundleURL?.path ?? "", app: app, state: st, settings: env)
        case .addButton:
            // Same as a click on it. (It used to open a popover id nothing draws, which kept the dock out for good.)
            end(restoreFocus: false)
            WidgetGalleryWindow.shared.show(dock: st.dockID)
        case .pinned(let item):
            let path = item.path ?? ""
            switch item.kind {
            case .app:
                end(restoreFocus: false)
                AppActions.openFromDock(path: path, app: RunningApps.shared.app(forPath: path), state: st, settings: env)
            case .folder:
                end(restoreFocus: false)
                st.toggleFolder(item)
            case .widget:
                let kind = item.widget ?? .clock
                if kind == .trash {
                    end(restoreFocus: false)
                    TrashWidget.openTrash()
                } else if kind == .clipboard || kind.spec?.hasPopover == true {
                    end(restoreFocus: false)
                    st.togglePopover("widget-" + item.id.uuidString)
                }
            case .separator: break
            }
        default: break
        }
    }

    /// ↑ (↓ on a top dock): the item's right-click menu, built by the same code as a real right-click. It opens
    /// from the next run-loop turn so it doesn't run inside the key monitor, and keyboard mode ends once it closes.
    private func openMenu(at index: Int, in c: DockController) {
        let st = c.state
        let p = KeyboardNav.windowPoint(ofItem: index, entries: st.entries, g: st.geo, mag: st.mag, edge: c.dock.edge)
        guard let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.controller === c else { return }
            _ = c.showContextMenu(ev)
            self.end(restoreFocus: false)
        }
    }
}

// MARK: - Recording a shortcut (Settings)

/// Listens for the next key press while Settings shows "Press the shortcut…". (A class, not @State: the build
/// compiles without SwiftUI's macro plugin.)
final class ShortcutRecording: ObservableObject {
    @Published var recording = false
    @Published var note: String?
    private var monitor: Any?

    func start(into set: @escaping (KeyShortcut) -> Void) {
        note = nil
        recording = true
        // The current shortcut would fire instead of being recorded, so the global ones rest meanwhile.
        HotKeys.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == UInt16(kVK_Escape) { self.stop(); return nil }
            let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard let s = KeyShortcut.from(keyCode: Int(e.keyCode), flags: flags, characters: e.charactersIgnoringModifiers) else {
                self.note = "Add ⌃ or ⌥ too"
                return nil
            }
            if s.isReserved { self.note = "Used by another DockDock shortcut"; return nil }
            if let why = s.problem { self.note = why; return nil }
            self.note = nil
            set(s)
            self.stop()
            return nil
        }
    }

    func stop() {
        guard recording else { return }
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        AppDelegate.shared.registerHotkeys()
    }
}

struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut
    @StateObject private var rec = ShortcutRecording()

    var body: some View {
        HStack(spacing: 10) {
            if let note = rec.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            if shortcut != .default && !rec.recording {
                Button("Reset") { shortcut = .default; AppDelegate.shared.registerHotkeys() }.buttonStyle(.link)
            }
            Button { rec.recording ? rec.stop() : rec.start { shortcut = $0 } } label: {
                if rec.recording {
                    Text("Press the shortcut…").font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor))
                } else {
                    KeyCaps(keys: shortcut.caps)
                }
            }
            .buttonStyle(.plain)
            .help("Click, then press the new shortcut with ⌃ or ⌥. Esc cancels.")
        }
        .onDisappear { rec.stop() }
    }
}
