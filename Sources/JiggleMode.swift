import AppKit
import SwiftUI

/// On-screen edit mode for every dock at once ("jiggle mode"). Items wobble and get a remove badge (or a keep
/// badge on running apps that aren't in the Dock); clicking an item opens a small editor instead of the app;
/// magnification, hover labels and window previews pause; and auto-hidden docks stay out.
/// Ends with Done, Esc, ⌃⌥⌘E, or a click in another app.
final class JiggleMode: ObservableObject {
    static let shared = JiggleMode()

    @Published private(set) var active = false
    /// The item whose quick editor is open (one at a time across all docks).
    @Published var editing: UUID?
    private var monitors: [Any] = []

    func begin() {
        guard !active else { return }
        withAnimation(.spring(duration: 0.3)) { active = true }
        installMonitors()
    }

    func end() {
        guard active else { return }
        editing = nil
        removeMonitors()
        withAnimation(.spring(duration: 0.3)) { active = false }
    }

    func toggle() { active ? end() : begin() }

    /// Snapshots and tests: turn the mode on without event monitors.
    func beginWithoutMonitors() { active = true }

    var hasMonitors: Bool { !monitors.isEmpty }

    // MARK: Actions (also used by the self-test)

    func remove(_ id: UUID) {
        if editing == id { editing = nil }
        withAnimation(.spring(duration: 0.3)) { Store.shared.remove(id) }
        NSSound(named: "Pop")?.play()
    }

    /// Pins a running app that isn't in the Dock.
    func keep(path: String, inDock dockID: UUID) {
        guard !Store.shared.contains(appPath: path, inDock: dockID) else { return }
        withAnimation(.spring(duration: 0.3)) { Store.shared.add(.app(path), toDock: dockID) }
    }

    // MARK: Event monitors

    private func installMonitors() {
        removeMonitors()
        // Esc: a local monitor while DockDock is frontmost (unless a quick editor is open – Esc closes that first),
        // and a global one otherwise (global key events need Accessibility, which badges already use).
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard let self, e.keyCode == 53, self.active, self.editing == nil else { return e }
            self.end()
            return nil
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.keyCode == 53 else { return }
            DispatchQueue.main.async { self?.end() }
        }) { monitors.append(m) }
        // A click that lands in another app ends editing. Clicks on DockDock's own docks, popovers and Settings
        // never reach a global monitor.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            DispatchQueue.main.async { self?.end() }
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
    }
}

// MARK: - Item decoration

extension DockEdge {
    /// The item corner that carries the jiggle badge: top-left as seen from the screen edge.
    var jiggleCorner: Alignment {
        switch self {
        case .bottom, .floating: return .topLeading
        case .top: return .bottomLeading
        case .left: return .topTrailing
        case .right: return .topLeading
        }
    }

    /// Pushes the badge half out of the item, away from its corner.
    func jiggleBadgeOffset(_ d: CGFloat) -> CGSize {
        switch self {
        case .bottom, .floating: return CGSize(width: -d, height: -d)
        case .top: return CGSize(width: -d, height: d)
        case .left: return CGSize(width: d, height: -d)
        case .right: return CGSize(width: -d, height: -d)
        }
    }
}

/// What an item does in jiggle mode.
enum JiggleRole {
    /// A pinned item: wobbles, × removes it, a click opens the quick editor.
    case pinned(DockItem)
    /// A running app that isn't in the Dock: wobbles, + keeps it.
    case running(path: String)
}

struct JiggleItem: ViewModifier {
    let role: JiggleRole
    @ObservedObject var state: DockState
    let settings: DockEnv
    @ObservedObject var jiggle = JiggleMode.shared

    func body(content: Content) -> some View {
        if jiggle.active {
            let g = state.geo
            let badge = max(16, min(24, (g.size * 0.36).rounded()))
            Wobble(seed: seed) {
                content
                    // Swallow clicks so nothing opens; drags still reorder (the drag source sits on the parent).
                    .overlay {
                        Color.clear.contentShape(Rectangle()).onTapGesture { tapped() }
                    }
                    .overlay(alignment: isSeparator ? .center : settings.edge.jiggleCorner) {
                        // A separator is only 9 pt wide: a smaller badge sits on the line itself, clear of the
                        // neighbour's corner badge.
                        JiggleBadge(kind: isPinned ? .remove : .keep, size: isSeparator ? (badge * 0.8).rounded() : badge,
                                    action: badgeAction)
                            .offset(isSeparator ? .zero : settings.edge.jiggleBadgeOffset(badge * 0.3))
                    }
            }
            .popover(isPresented: editorBinding, arrowEdge: settings.edge.away) {
                if case .pinned(let item) = role {
                    JiggleItemEditor(itemID: item.id, dockID: state.dockID)
                }
            }
        } else {
            content
        }
    }

    private var isPinned: Bool { if case .pinned = role { return true } else { return false } }
    private var isSeparator: Bool { if case .pinned(let item) = role { return item.kind == .separator } else { return false } }

    private var seed: Int {
        switch role {
        case .pinned(let item): return abs(item.id.hashValue)
        case .running(let path): return abs(path.hashValue)
        }
    }

    private var editorBinding: Binding<Bool> {
        guard case .pinned(let item) = role else { return .constant(false) }
        return Binding(get: { jiggle.editing == item.id },
                       set: { if !$0 && jiggle.editing == item.id { jiggle.editing = nil } })
    }

    private func tapped() {
        guard case .pinned(let item) = role, item.kind != .separator else { return }
        NSApp.activate(ignoringOtherApps: true)   // so the editor's name field takes typing
        jiggle.editing = jiggle.editing == item.id ? nil : item.id
    }

    private func badgeAction() {
        switch role {
        case .pinned(let item): jiggle.remove(item.id)
        case .running(let path): jiggle.keep(path: path, inDock: state.dockID)
        }
    }
}

/// A gentle, out-of-phase rocking like the iPhone home screen's edit mode.
private struct Wobble<Content: View>: View {
    let seed: Int
    @ViewBuilder let content: () -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 40)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let phase = Double(seed % 997) / 997 * 2 * .pi
            let rate = 3.4 + Double(seed % 5) * 0.12   // rocks per second
            let a = t * 2 * .pi * rate + phase
            content()
                .rotationEffect(.degrees(sin(a) * 2.2))
                .offset(y: cos(a) * 0.4)
        }
    }
}

struct JiggleBadge: View {
    enum Kind { case remove, keep }
    let kind: Kind
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: kind == .remove ? "xmark" : "plus")
                .font(.system(size: size * 0.48, weight: .heavy))
                .foregroundStyle(kind == .remove ? Color.black.opacity(0.75) : Color.white)
                .frame(width: size, height: size)
                .background(Circle().fill(kind == .remove ? Color(white: 0.9) : Color.green))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(kind == .remove ? "Remove from Dock" : "Keep in Dock")
    }
}

// MARK: - Quick editor

/// Name, icon tint and remove for one item, in a popover over the item.
struct JiggleItemEditor: View {
    let itemID: UUID
    let dockID: UUID
    @ObservedObject var store = Store.shared

    private var item: DockItem? { store.profile(forDock: dockID).items.first { $0.id == itemID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item {
                HStack(spacing: 10) {
                    JiggleItemIcon(item: item)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.customLabel ?? jiggleItemName(item)).font(.headline).lineLimit(1)
                        Text(kindName(item)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Name on hover").font(.caption).foregroundStyle(.secondary)
                    TextField(jiggleItemName(item), text: Binding(
                        get: { item.config?["label"] ?? "" },
                        set: { deSetConfig(itemID, "label", String($0.prefix(40))) }))
                        .textFieldStyle(.roundedBorder)
                }
                if item.kind != .separator {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.kind == .widget ? "Accent color" : "Icon tint").font(.caption).foregroundStyle(.secondary)
                        DETintPicker(itemID: itemID, hex: item.config?["tint"], accent: store.dock(dockID).theme.accent.color)
                    }
                }
                if item.kind == .app || item.kind == .folder || item.widget == .trash {
                    ItemColorSliders(itemID: itemID)
                }
                HStack {
                    Button(role: .destructive) { JiggleMode.shared.remove(itemID) } label: {
                        Label("Remove from Dock", systemImage: "trash")
                    }
                    Spacer()
                    Button("Done") { JiggleMode.shared.editing = nil }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                Text("This item is no longer in the Dock.").foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 300)
        .appLocaleEnvironment()
    }

    private func kindName(_ item: DockItem) -> String {
        switch item.kind {
        case .app: return "App"
        case .folder: return "Folder"
        case .widget: return "Widget"
        case .separator: return "Separator"
        }
    }
}

private struct JiggleItemIcon: View {
    let item: DockItem
    var body: some View {
        Group {
            if let w = item.widget {
                Image(systemName: w.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.gradient))
            } else {
                Image(nsImage: IconCache.icon(forPath: item.path ?? "")).resizable().frame(width: 32, height: 32)
            }
        }
    }
}

func jiggleItemName(_ item: DockItem) -> String {
    switch item.kind {
    case .widget: return item.widget?.title ?? "Widget"
    case .separator: return "Separator"
    case .app, .folder:
        var n = FileManager.default.displayName(atPath: item.path ?? "")
        if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        return n.isEmpty ? "Item" : n
    }
}

// MARK: - Toolbar

/// Floats next to each dock while editing: add items, change theme, finish.
struct JiggleToolbar: View {
    @ObservedObject var state: DockState
    let settings: DockEnv
    @ObservedObject var store = Store.shared

    var body: some View {
        let vertical = state.geo.vertical
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        stack {
            Button { state.togglePopover("jiggle-add") } label: {
                toolLabel("Add", symbol: "plus", compact: vertical)
            }
            .buttonStyle(.plain)
            .help("Add a widget, app or folder")
            .popover(isPresented: state.popoverBinding("jiggle-add"), arrowEdge: settings.edge.away) {
                AddPanel(dockID: state.dockID) { state.openPopover = nil }
                    .appLocaleEnvironment()
            }

            Menu {
                ForEach(Theme.presets + store.settings.customThemes) { t in
                    Button {
                        withAnimation(.spring(duration: 0.3)) { store.updateDock(state.dockID) { $0.theme = t } }
                    } label: {
                        if settings.theme.id == t.id { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                    }
                }
            } label: {
                toolLabel("Theme", symbol: "paintpalette.fill", compact: vertical)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Theme for this Dock")

            Button { JiggleMode.shared.end() } label: {
                Text("Done")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, vertical ? 6 : 12)
                    .frame(height: 26)
                    .frame(minWidth: vertical ? 44 : nil)
                    .background(Capsule().fill(settings.theme.accent.color))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Finish editing (Esc)")
        }
        .padding(4)
        .background(Capsule(style: .continuous).fill(.regularMaterial))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .fixedSize()
    }

    private func toolLabel(_ title: String, symbol: String, compact: Bool) -> some View {
        Group {
            if compact {
                Image(systemName: symbol).frame(width: 26, height: 26)
            } else {
                Label(title, systemImage: symbol).padding(.horizontal, 10).frame(height: 26)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
        .contentShape(Capsule())
    }
}

/// "Edit Docks on Screen" / "Done Editing Docks" for the docks' right-click menus.
struct JiggleMenuButton: View {
    @ObservedObject var jiggle = JiggleMode.shared
    var body: some View {
        Button(jiggle.active ? "Done Editing Docks" : "Edit Docks on Screen  (⌃⌥⌘E)") {
            // Let the menu close first, so the click that picked the item isn't taken for a click elsewhere.
            DispatchQueue.main.async { JiggleMode.shared.toggle() }
        }
    }
}
