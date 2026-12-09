import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Navigation

enum SettingsPage: String, CaseIterable, Identifiable {
    case docks, editor, theme, dock, content, widgets, behavior, shortcuts, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .docks: return "Docks"
        case .editor: return "Edit Dock"
        case .theme: return "Theme"
        case .dock: return "Dock"
        case .content: return "Content"
        case .widgets: return "Widgets"
        case .behavior: return "Behavior & Notifications"
        case .shortcuts: return "Shortcuts"
        case .about: return "About DockDock"
        }
    }
    var subtitle: String {
        switch self {
        case .docks: return "All your Docks on a map of your screens – drag them to another edge or display"
        case .editor: return "Drag, drop and click to edit the Dock – changes show up right away"
        case .theme: return "Colors, glass, icons and style"
        case .dock: return "Position, size and when the Dock appears"
        case .content: return "The Profile the Dock shows and what is in it"
        case .widgets: return "Click a widget to add it"
        case .behavior: return "Badges, the macOS Dock and startup"
        case .shortcuts: return "Keyboard, mouse and trackpad"
        case .about: return "Data, import and reset"
        }
    }
    var symbol: String {
        switch self {
        case .docks: return "rectangle.stack.fill"
        case .editor: return "hand.point.up.left.fill"
        case .theme: return "paintpalette.fill"
        case .dock: return "dock.rectangle"
        case .content: return "square.grid.2x2.fill"
        case .widgets: return "rectangle.3.group.fill"
        case .behavior: return "bell.badge.fill"
        case .shortcuts: return "command"
        case .about: return "info.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .docks: return .indigo
        case .editor: return .cyan
        case .theme: return .pink
        case .dock: return .blue
        case .content: return .orange
        case .widgets: return .purple
        case .behavior: return .red
        case .shortcuts: return .gray
        case .about: return .teal
        }
    }
    /// Pages that edit one dock and show the dock picker.
    var perDock: Bool { [.editor, .theme, .dock, .content, .widgets].contains(self) }
}

final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsPage = .docks
    @Published var selectedDock: UUID?

    /// The dock the per-dock pages edit (falls back to the first dock).
    var dock: UUID {
        let store = Store.shared
        return store.dockConfig(selectedDock)?.id ?? store.config.docks[0].id
    }
}

final class LoginModel: ObservableObject {
    static let shared = LoginModel()
    @Published var enabled = SMAppService.mainApp.status == .enabled
    @Published var error: String?
}

private extension Store {
    /// A setting shared by all docks.
    func binding<T>(_ kp: WritableKeyPath<DockSettings, T>) -> Binding<T> {
        Binding(get: { self.config.settings[keyPath: kp] },
                set: { self.config.settings[keyPath: kp] = $0 })
    }

    /// A setting of one dock.
    func dockBinding<T>(_ id: UUID, _ kp: WritableKeyPath<DockConfig, T>) -> Binding<T> {
        Binding(get: { self.dock(id)[keyPath: kp] },
                set: { v in self.updateDock(id) { $0[keyPath: kp] = v } })
    }

    /// Editing a theme field turns a preset into an "edited" copy so presets stay pristine.
    func themeBinding<T>(_ id: UUID, _ kp: WritableKeyPath<Theme, T>) -> Binding<T> {
        Binding(get: { self.dock(id).theme[keyPath: kp] },
                set: { v in
                    self.updateDock(id) { d in
                        var t = d.theme
                        if t.isPreset { t.id = "edited." + UUID().uuidString; t.name += " (edited)" }
                        t[keyPath: kp] = v
                        d.theme = t
                    }
                })
    }

    func themeColor(_ id: UUID, _ kp: WritableKeyPath<Theme, RGBA>) -> Binding<Color> {
        let b = themeBinding(id, kp)
        return Binding(get: { b.wrappedValue.color }, set: { b.wrappedValue = RGBA($0) })
    }
}

// MARK: - Shell

struct SettingsView: View {
    var snapshot = false
    @ObservedObject var nav = SettingsNav.shared
    @ObservedObject var store = Store.shared

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(nav.page.title).font(.system(size: 26, weight: .bold, design: .rounded))
                Text(nav.page.subtitle).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
            if nav.page.perDock { DockPicker() }
            page
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            if snapshot {
                content.frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView { content }.id(nav.page)
            }
        }
        .frame(width: 900, height: snapshot ? 2400 : 640)
        .tint(store.dock(nav.dock).theme.accent.color)
        .appLocaleEnvironment()
    }

    private var sidebar: some View {
        let dock = store.dock(nav.dock)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 0) {
                    Text("DockDock").font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("Version " + ((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.0")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 34)
            .padding(.bottom, 14)

            ForEach(SettingsPage.allCases) { p in
                let on = nav.page == p
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { nav.page = p }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(p.color.gradient))
                        Text(p.title).font(.system(size: 13, weight: on ? .semibold : .regular))
                        Spacer()
                        if p == .docks {
                            Text("\(store.config.docks.count)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? Color.primary.opacity(0.1) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if p == .docks {
                    Divider().padding(.horizontal, 8).padding(.vertical, 4)
                }
            }
            Spacer()
            VStack(spacing: 8) {
                DockPreview(theme: dock.theme, dockID: dock.id, height: 34, count: 4)
                Text(dock.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Wallpaper().clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
            .padding(10)
        }
        .frame(width: 220)
        .background(VisualEffectBlur(material: .sidebar, appearance: nil))
    }

    @ViewBuilder private var page: some View {
        switch nav.page {
        case .docks: DocksPage()
        case .editor: DockEditorView(dockID: nav.dock)
        case .theme: ThemePage()
        case .dock: DockPage()
        case .content: ContentPage()
        case .widgets: WidgetGallery()
        case .behavior: BehaviorPage()
        case .shortcuts: ShortcutsPage()
        case .about: AboutPage()
        }
    }
}

// MARK: - Building blocks

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold)).tracking(0.8)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}

struct Row<Control: View>: View {
    let title: String
    var subtitle: String?
    var last = false
    @ViewBuilder var control: Control
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                control
            }
            .padding(.vertical, 10)
            if !last { Divider().opacity(0.6) }
        }
    }
}

/// Visibility card: windows that fill or snap to the Dock's edge stop just before it (needs Accessibility).
struct KeepWindowsClearRow: View {
    let dockID: UUID
    let edge: DockEdge
    @ObservedObject var store = Store.shared
    @ObservedObject var access = BadgeMonitor.shared

    var body: some View {
        let on = store.dock(dockID).keepWindowsClear
        let place = edge == .bottom ? "above" : (edge == .top ? "below" : "beside")
        Row(title: "Keep windows \(place) the Dock",
            subtitle: on && !access.trusted
                ? "Needs Accessibility access to resize windows"
                : "Windows that fill the screen or snap to its edge stop just before the Dock, like with the macOS Dock",
            last: true) {
            HStack(spacing: 8) {
                if on && !access.trusted {
                    Button("Allow…") { access.requestAccess() }
                }
                Toggle("", isOn: store.dockBinding(dockID, \.keepWindowsClear)).labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var format: (Double) -> String = { "\(Int($0))" }
    var last = false
    var subtitle: String? = nil
    var body: some View {
        Row(title: title, subtitle: subtitle, last: last) {
            HStack {
                Slider(value: $value, in: range, step: step).frame(width: 220)
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            }
        }
    }
}

struct SectionHeader: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
    }
}

struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.35, green: 0.2, blue: 0.75), Color(red: 0.1, green: 0.45, blue: 0.85),
                                Color(red: 0.1, green: 0.75, blue: 0.7)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(
                Circle().fill(Color.orange.opacity(0.55)).frame(width: 140).blur(radius: 40).offset(x: 80, y: -30)
            )
    }
}

/// A small static picture of one dock item (app icon, widget symbol, separator).
struct ItemGlyph: View {
    let item: DockItem
    let size: CGFloat
    let theme: Theme
    /// Separators run across a vertical dock.
    var vertical = false

    var body: some View {
        switch item.kind {
        case .app, .folder:
            Image(nsImage: IconCache.icon(forPath: item.path ?? ""))
                .resizable().interpolation(.high)
                .frame(width: size, height: size)
                .themedIcon(theme, style: item.iconStyle)
        case .widget:
            if item.widget == .trash {
                Image(nsImage: IconCache.trashIcon(full: false))
                    .resizable().interpolation(.high)
                    .frame(width: size, height: size)
                    .themedIcon(theme, style: item.iconStyle)
            } else {
                Image(systemName: item.widget?.symbol ?? "square")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle((item.tint ?? theme.accent).color)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(Color.primary.opacity(theme.tileBackgrounds ? 0.09 : 0)))
            }
        case .separator:
            Rectangle().fill(Color.primary.opacity(0.25))
                .frame(width: vertical ? size * 0.7 : 1, height: vertical ? 1 : size * 0.7)
        }
    }
}

/// A static miniature of a dock using its real items and theme. `height` is the bar's thickness;
/// `edge` .left/.right draws it vertically with the indicators on that side.
struct DockPreview: View {
    let theme: Theme
    var dockID: UUID? = nil
    var height: CGFloat = 56
    var count = 7
    var edge: DockEdge = .bottom
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let id = dockID ?? nav.dock
        let style = store.dock(id).indicatorStyle
        let items = store.profile(forDock: id).items.filter { $0.kind != .separator }
        let shown = Array((items.isEmpty ? [DockItem.app("/System/Library/CoreServices/Finder.app")] : items).prefix(count))
        let icon = height - 14
        let vertical = edge.isVertical
        let stack = vertical ? AnyLayout(VStackLayout(spacing: height * 0.12)) : AnyLayout(HStackLayout(spacing: height * 0.12))
        stack {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, item in
                ItemGlyph(item: item, size: icon, theme: theme, vertical: vertical)
                    .overlay(alignment: edge.side.alignment) {
                        if i % 3 == 0 && item.kind == .app && style != .none {
                            RunningIndicator(style: style,
                                             color: theme.autoIndicator ? Color.primary.opacity(0.8) : theme.indicatorColor.color,
                                             size: icon * 0.8, vertical: vertical)
                                .scaleEffect(style == .dot ? 0.75 : 0.8)
                                .offset(edge.awayOffset(-5))
                        }
                    }
            }
        }
        .padding(vertical ? .vertical : .horizontal, 8)
        .frame(width: vertical ? height : nil, height: vertical ? nil : height)
        .background(ThemedBackground(theme: theme, radius: height * min(0.5, theme.cornerRadius), withinWindow: true, vertical: vertical))
        .themeScheme(theme)
    }
}

/// A tiny screen with the dock's bar on its edge and alignment.
struct DockGlyph: View {
    let edge: DockEdge
    let align: DockAlign
    var color: Color = .accentColor
    /// Where the little bar sits in the screen glyph.
    private var barAlignment: Alignment {
        let along: (HorizontalAlignment, VerticalAlignment) = align == .leading ? (.leading, .top)
            : (align == .center ? (.center, .center) : (.trailing, .bottom))
        switch edge {
        case .floating: return .center
        case .bottom: return Alignment(horizontal: along.0, vertical: .bottom)
        case .top: return Alignment(horizontal: along.0, vertical: .top)
        case .left: return Alignment(horizontal: .leading, vertical: along.1)
        case .right: return Alignment(horizontal: .trailing, vertical: along.1)
        }
    }

    var body: some View {
        let w: CGFloat = 18, h: CGFloat = 13
        ZStack(alignment: barAlignment) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .strokeBorder(color.opacity(0.9), lineWidth: 1.2)
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(color)
                .frame(width: edge.isVertical ? 2.6 : 9, height: edge.isVertical ? 6 : 2.6)
                .padding(.horizontal, 2.5).padding(.vertical, 2.5)
        }
        .frame(width: w, height: h)
    }
}

/// Chips at the top of the per-dock pages: which dock the page edits.
struct DockPicker: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let sel = nav.dock
        HStack(spacing: 8) {
            Text("Applies to")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            ForEach(store.config.docks) { d in
                let on = d.id == sel
                let accent = d.theme.accent.color
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { nav.selectedDock = d.id }
                } label: {
                    HStack(spacing: 7) {
                        DockGlyph(edge: d.edge, align: d.align, color: on ? .white : accent)
                        Text(d.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        if !d.enabled {
                            Text("off").font(.system(size: 10, weight: .bold)).opacity(0.7)
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(Capsule().fill(on ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(on ? 0 : 0.1)))
                    .opacity(d.enabled || on ? 1 : 0.6)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { nav.page = .docks }
            } label: {
                Label("Manage Docks", systemImage: "rectangle.stack")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct Chip: View {
    let symbol: String
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
            Text(text).font(.system(size: 11)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - Docks page

struct DocksPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DockMapView(onEdit: { id in nav.selectedDock = id; nav.page = .editor })

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(text: "Your Docks")
                    Spacer()
                    Button {
                        JiggleMode.shared.begin()
                    } label: { Label("Edit on Screen", systemImage: "hand.tap") }
                    .help("Edit the real Docks: drag to reorder, click × to remove, click an item to rename or tint it (⌃⌥⌘E)")
                    Button {
                        let id = store.addDock()
                        withAnimation(.easeOut(duration: 0.15)) { nav.selectedDock = id }
                    } label: { Label("New Dock", systemImage: "plus") }
                }
                VStack(spacing: 10) {
                    ForEach(store.config.docks) { d in DockCard(dock: d) }
                }
            }

            Card(title: "How it works") {
                Row(title: "Each Dock has its own settings",
                    subtitle: "Choose the Dock at the top of the Theme, Dock, Content and Widgets pages") {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
                }
                Row(title: "Move items between Docks", subtitle: "Drag an icon from one Dock and drop it on another") {
                    Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                }
                Row(title: "Edit on screen", subtitle: "Items wiggle on the real Docks: drag to reorder, × removes, click to rename or tint. Esc or Done finishes.") {
                    Image(systemName: "hand.tap").foregroundStyle(.secondary)
                }
                Row(title: "Shortcuts", subtitle: "⌃⌥⌘D shows/hides all. ⌃⌥⌘E edits on screen. ⌃⌥⌘1–9 switches Profile in the Dock under the pointer.",
                    last: true) {
                    Image(systemName: "command").foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct DockCard: View {
    let dock: DockConfig
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let selected = nav.dock == dock.id
        let accent = dock.theme.accent.color
        HStack(spacing: 14) {
            ZStack(alignment: dock.edge == .floating ? .center : dock.edge.side.alignment) {
                Wallpaper()
                DockPreview(theme: dock.theme, dockID: dock.id, height: 26, count: dock.edge.isVertical ? 3 : 5, edge: dock.edge)
                    .padding(Edge.Set(dock.edge.side), dock.edge == .floating ? 0 : 8)
            }
            .frame(width: 168, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(dock.enabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onTapGesture { select() }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Name", text: Binding(get: { store.dock(dock.id).name },
                                                set: { v in store.updateDock(dock.id) { $0.name = String(v.prefix(24)) } }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Chip(symbol: DockCard.symbol(dock.edge),
                             text: dock.edge == .floating ? dock.edge.title : "\(dock.edge.title) · \(dock.align.title(for: dock.edge))")
                        Chip(symbol: "display", text: Displays.describe(dock))
                    }
                    HStack(spacing: 6) {
                        Chip(symbol: "square.grid.2x2", text: store.profile(forDock: dock.id).name)
                        Chip(symbol: "eye", text: dock.visibility.shortTitle)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { select() }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 10) {
                Toggle("", isOn: Binding(get: { store.dock(dock.id).enabled },
                                         set: { v in store.updateDock(dock.id) { $0.enabled = v } }))
                    .labelsHidden().toggleStyle(.switch)
                    .disabled(dock.enabled && store.enabledDockCount <= 1)
                    .help(dock.enabled ? "Turn Off Dock" : "Turn On Dock")
                HStack(spacing: 2) {
                    iconButton("slider.horizontal.3", help: "Edit") {
                        nav.selectedDock = dock.id
                        nav.page = .dock
                    }
                    iconButton("plus.square.on.square", help: "Duplicate (the copy is placed on the opposite edge)") {
                        nav.selectedDock = store.duplicateDock(dock.id)
                    }
                    iconButton("trash", help: "Delete Dock") { confirmDelete() }
                        .disabled(store.config.docks.count <= 1)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(selected ? 0.07 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(selected ? accent : Color.primary.opacity(0.07), lineWidth: selected ? 2 : 1))
    }

    private func select() {
        withAnimation(.easeOut(duration: 0.15)) { nav.selectedDock = dock.id }
    }

    static func symbol(_ edge: DockEdge) -> String {
        switch edge {
        case .bottom: return "dock.rectangle"
        case .top: return "menubar.rectangle"
        case .left: return "sidebar.left"
        case .right: return "sidebar.right"
        case .floating: return "move.3d"
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private func confirmDelete() {
        let a = NSAlert()
        a.messageText = "Delete “\(dock.name)”?"
        a.informativeText = "The Dock will be removed. The Profile it shows is kept."
        a.addButton(withTitle: "Delete")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn {
            withAnimation { store.deleteDock(dock.id) }
        }
    }
}

// MARK: - Theme page

struct ThemePage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let id = nav.dock
        let d = store.dock(id)
        let t = d.theme
        VStack(alignment: .leading, spacing: 22) {
            // Hero preview
            ZStack {
                Wallpaper()
                DockPreview(theme: t, dockID: id, height: 64, count: 8)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text(t.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.black.opacity(0.3)))
                    .padding(12)
            }

            // Presets
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(text: "Preset Themes")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                    ForEach(Theme.presets + store.settings.customThemes) { p in
                        presetCard(p, selected: p.id == t.id, dock: id)
                    }
                }
            }

            Card(title: "Background") {
                Row(title: "Type") {
                    Picker("", selection: store.themeBinding(id, \.background)) {
                        ForEach(BackgroundKind.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 200)
                }
                if t.background != .transparent {
                    Row(title: t.background == .gradient ? "Color 1" : (t.background == .solid ? "Color" : "Tint"),
                        subtitle: t.background == .liquidGlass || t.background == .glass ? "Lower the opacity for a subtler tint" : nil) {
                        ColorPicker("", selection: store.themeColor(id, \.color1), supportsOpacity: true).labelsHidden()
                    }
                }
                if t.background == .gradient {
                    Row(title: "Color 2") {
                        ColorPicker("", selection: store.themeColor(id, \.color2), supportsOpacity: true).labelsHidden()
                    }
                }
                Row(title: "Text and symbols", last: true) {
                    Picker("", selection: store.themeBinding(id, \.text)) {
                        ForEach(TextScheme.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
                }
            }

            Card(title: "Border & Shape") {
                Row(title: "Border", subtitle: "A thin outline around the Dock") {
                    Toggle("", isOn: store.themeBinding(id, \.showBorder)).labelsHidden().toggleStyle(.switch)
                }
                if t.showBorder {
                    Row(title: "Border color") {
                        ColorPicker("", selection: store.themeColor(id, \.borderColor), supportsOpacity: true).labelsHidden()
                    }
                    SliderRow(title: "Border width", value: store.themeBinding(id, \.borderWidth), range: 0...4, step: 0.5,
                              format: { String(format: "%.1f pt", $0) })
                }
                SliderRow(title: "Corner radius", value: store.themeBinding(id, \.cornerRadius), range: 0...0.5, step: 0.02,
                          format: { "\(Int($0 * 200)) %" }, subtitle: "0 % is square, 100 % fully rounded ends")
                Row(title: "Shadow", subtitle: "A soft shadow under the Dock", last: true) {
                    Toggle("", isOn: store.themeBinding(id, \.shadow)).labelsHidden().toggleStyle(.switch)
                }
            }

            Card(title: "Icons") {
                Row(title: "Style") {
                    Picker("", selection: store.themeBinding(id, \.iconMode)) {
                        ForEach(IconMode.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
                if t.iconMode == .tinted {
                    Row(title: "Icon color") {
                        ColorPicker("", selection: store.themeColor(id, \.iconTint), supportsOpacity: false).labelsHidden()
                    }
                }
                SliderRow(title: "Saturation", value: store.themeBinding(id, \.iconSaturation), range: 0...2, step: 0.05,
                          format: { "\(Int(($0 * 100).rounded())) %" }, subtitle: "Applied on top of the style. 100 % leaves colors unchanged")
                SliderRow(title: "Brightness", value: store.themeBinding(id, \.iconBrightness), range: -0.5...0.5, step: 0.02,
                          format: { v in let p = Int((v * 100).rounded()); return p > 0 ? "+\(p) %" : "\(p) %" })
                SliderRow(title: "Opacity", value: store.themeBinding(id, \.iconOpacity), range: 0.3...1, step: 0.05,
                          format: { "\(Int($0 * 100)) %" })
                Row(title: "Shape", subtitle: "Give every icon the same outline") {
                    Picker("", selection: store.themeBinding(id, \.iconShape)) {
                        ForEach(IconShape.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
                Row(title: "Shadow", subtitle: t.iconShadowStyle == .glow ? "Glows in the accent color" : nil) {
                    Picker("", selection: store.themeBinding(id, \.iconShadowStyle)) {
                        ForEach(IconShadowStyle.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
                Row(title: "Reflection", subtitle: "A faint mirror image on the bar, towards the screen edge", last: true) {
                    Toggle("", isOn: store.themeBinding(id, \.iconReflection)).labelsHidden().toggleStyle(.switch)
                }
            }

            Card(title: "Running Indicator") {
                Row(title: "Style", subtitle: "Marks apps that are open, on the screen-edge side of the icon",
                    last: d.indicatorStyle == .none) {
                    Picker("", selection: store.dockBinding(id, \.indicatorStyle)) {
                        ForEach(IndicatorStyle.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
                if d.indicatorStyle != .none {
                    Row(title: "Automatic color", subtitle: "Follows the light or dark text color", last: t.autoIndicator) {
                        Toggle("", isOn: store.themeBinding(id, \.autoIndicator)).labelsHidden().toggleStyle(.switch)
                    }
                    if !t.autoIndicator {
                        Row(title: "Color", last: true) {
                            ColorPicker("", selection: store.themeColor(id, \.indicatorColor), supportsOpacity: true).labelsHidden()
                        }
                    }
                }
            }

            Card(title: "Colors") {
                Row(title: "Accent color", subtitle: "Profile switcher, widgets and highlights") {
                    ColorPicker("", selection: store.themeColor(id, \.accent), supportsOpacity: false).labelsHidden()
                }
                Row(title: "Background behind widgets", last: true) {
                    Toggle("", isOn: store.themeBinding(id, \.tileBackgrounds)).labelsHidden().toggleStyle(.switch)
                }
            }

            HStack {
                Button {
                    if let name = promptText("Save Theme", message: "Give the theme a name.", value: t.isPreset ? t.name + " 2" : t.name.replacingOccurrences(of: " (edited)", with: "").replacingOccurrences(of: " (endret)", with: "")) {
                        var n = t
                        n.id = UUID().uuidString
                        n.name = name
                        store.config.settings.customThemes.append(n)
                        store.updateDock(id) { $0.theme = n }
                    }
                } label: { Label("Save as Custom Theme…", systemImage: "square.and.arrow.down") }
                if store.settings.customThemes.contains(where: { $0.id == t.id }) {
                    Button(role: .destructive) {
                        store.config.settings.customThemes.removeAll { $0.id == t.id }
                        store.updateDock(id) { $0.theme = Theme.presets[0] }
                    } label: { Label("Delete Theme", systemImage: "trash") }
                }
                if store.config.docks.count > 1 {
                    Button {
                        var c = store.config
                        for i in c.docks.indices { c.docks[i].theme = t }
                        store.config = c
                    } label: { Label("Apply to All Docks", systemImage: "square.stack.3d.down.forward") }
                }
                Spacer()
            }
        }
    }

    private func presetCard(_ p: Theme, selected: Bool, dock id: UUID) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { store.updateDock(id) { $0.theme = p } }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Wallpaper()
                    DockPreview(theme: p, dockID: id, height: 30, count: 4)
                }
                .frame(height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack {
                    Text(p.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accent.color) }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? p.accent.color : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dock page

struct DockPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    /// "main" / "pointer" / "builtin" / "screen:<display uuid>"
    private func screenBinding(_ id: UUID) -> Binding<String> {
        Binding(get: {
            let d = store.dock(id)
            return d.screenMode == .specific ? "screen:" + (d.screenID ?? "") : d.screenMode.rawValue
        }, set: { tag in
            store.updateDock(id) { d in
                if tag.hasPrefix("screen:") {
                    let uuid = String(tag.dropFirst(7))
                    d.screenMode = .specific
                    d.screenID = uuid
                    if let s = Displays.screen(uuid: uuid) { d.screenName = Displays.name(s) }
                } else if let m = ScreenMode(rawValue: tag) {
                    d.screenMode = m
                }
            }
        })
    }

    private func presetBinding(_ id: UUID) -> Binding<DockSizePreset> {
        Binding(get: { DockSizePreset.matching(store.dock(id)) },
                set: { p in store.updateDock(id) { $0.apply(p) } })
    }

    /// None also switches magnification off, so older code that only knows `magnification` agrees.
    private func effectBinding(_ id: UUID) -> Binding<HoverEffect> {
        Binding(get: { store.dock(id).effectiveHoverEffect },
                set: { v in store.updateDock(id) { $0.hoverEffect = v; $0.magnification = v != .none } })
    }

    /// Lift height is stored as magnified size − icon size, so the bar keeps room for it like for magnification.
    private func liftBinding(_ id: UUID) -> Binding<Double> {
        Binding(get: { max(0, store.dock(id).magnifiedSize - store.dock(id).iconSize) },
                set: { v in store.updateDock(id) { $0.magnifiedSize = $0.iconSize + v } })
    }

    private func effectSubtitle(_ e: HoverEffect) -> String {
        switch e {
        case .wave: return "Icons near the pointer grow, like the macOS Dock"
        case .zoom: return "Only the icon under the pointer grows"
        case .lift: return "Icons rise towards the pointer without growing"
        case .none: return "Icons stay still. Names still show on hover"
        }
    }

    var body: some View {
        let id = nav.dock
        let d = store.dock(id)
        let screens = NSScreen.screens
        let connected = Set(screens.compactMap { Displays.uuid($0) })
        let effect = d.effectiveHoverEffect
        let preset = DockSizePreset.matching(d)
        VStack(alignment: .leading, spacing: 20) {
            DockLivePreview(dockID: id)

            Card(title: "Position") {
                Row(title: "Screen", subtitle: d.screenMode == .specific && !connected.contains(d.screenID ?? "")
                    ? "The screen is not connected. The Dock is hidden until it is reconnected" : nil) {
                    Picker("", selection: screenBinding(id)) {
                        Text(ScreenMode.main.title).tag(ScreenMode.main.rawValue)
                        Text(ScreenMode.pointer.title).tag(ScreenMode.pointer.rawValue)
                        Text(ScreenMode.builtin.title).tag(ScreenMode.builtin.rawValue)
                        Divider()
                        ForEach(Array(screens.enumerated()), id: \.offset) { _, s in
                            if let uuid = Displays.uuid(s) {
                                Text(Displays.name(s)).tag("screen:" + uuid)
                            }
                        }
                        if d.screenMode == .specific, let sid = d.screenID, !connected.contains(sid) {
                            Text("\(d.screenName ?? "Screen") (not connected)").tag("screen:" + sid)
                        }
                    }.labelsHidden().frame(width: 260)
                }
                Row(title: "Position", subtitle: d.edge == .floating ? "Floating: place the Dock anywhere on the screen"
                    : (d.edge.isVertical ? "Icons stack from top to bottom along the side of the screen" : nil)) {
                    Picker("", selection: store.dockBinding(id, \.edge)) {
                        ForEach(DockEdge.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 340)
                }
                if d.edge == .floating {
                    Row(title: "Move the Dock", subtitle: "Drag the handle ⠿ or the background between the icons. The position is remembered for each screen.",
                        last: true) {
                        Button {
                            withAnimation(.spring(duration: 0.35)) { store.updateDock(id) { $0.floatPositions = [:] } }
                        } label: { Label("Reset Position", systemImage: "arrow.counterclockwise") }
                    }
                } else {
                    Row(title: "Alignment", subtitle: d.edge.isVertical ? "Where the Dock sits along the side of the screen" : nil) {
                        Picker("", selection: store.dockBinding(id, \.align)) {
                            ForEach(DockAlign.allCases) { Text($0.title(for: d.edge)).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                    }
                    SliderRow(title: "Distance from edge", value: store.dockBinding(id, \.distance), range: 0...60,
                              format: { "\(Int($0)) pt" }, last: true)
                }
            }

            Card(title: "Size") {
                Row(title: "Size", subtitle: "Sets icon size, magnified size and spacing together") {
                    Picker("", selection: presetBinding(id)) {
                        ForEach(DockSizePreset.presets + (preset == .custom ? [.custom] : [])) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: preset == .custom ? 340 : 280)
                }
                SliderRow(title: "Icon size", value: store.dockBinding(id, \.iconSize), range: 28...96, format: { "\(Int($0)) pt" },
                          subtitle: "Shrinks automatically when the Dock doesn't fit on the screen")
                SliderRow(title: "Spacing between items", value: store.dockBinding(id, \.spacing), range: 0...20, format: { "\(Int($0)) pt" })
                Row(title: "Show names on hover", subtitle: d.edge.isVertical ? "Beside the icon in a vertical Dock" : nil) {
                    Toggle("", isOn: store.dockBinding(id, \.showLabels)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Show the + button in the Dock", subtitle: "Widgets and settings are also in the menu bar icon", last: true) {
                    Toggle("", isOn: store.dockBinding(id, \.showAddButton)).labelsHidden().toggleStyle(.switch)
                }
            }

            Card(title: "Hover Effect") {
                Row(title: "Effect", subtitle: effectSubtitle(effect), last: effect == .none) {
                    Picker("", selection: effectBinding(id)) {
                        ForEach(HoverEffect.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
                }
                if effect == .wave || effect == .zoom {
                    SliderRow(title: "Magnified size", value: store.dockBinding(id, \.magnifiedSize),
                              range: max(32, d.iconSize)...160, format: { "\(Int($0)) pt" })
                }
                if effect == .lift {
                    SliderRow(title: "Lift height", value: liftBinding(id), range: 4...60, format: { "\(Int($0)) pt" })
                }
                if effect == .wave || effect == .lift {
                    SliderRow(title: "Wave width", value: store.dockBinding(id, \.waveWidth), range: 1.5...5, step: 0.1,
                              format: { String(format: "%.1f×", $0) },
                              subtitle: "How far the effect reaches on each side of the pointer, in icon sizes")
                }
                if effect != .none {
                    SliderRow(title: "Animation speed", value: store.dockBinding(id, \.hoverSpeed), range: 0.3...3, step: 0.1,
                              format: { String(format: "%.1f×", $0) }, last: true,
                              subtitle: "How quickly icons respond to the pointer and settle again")
                }
            }

            Card(title: "Visibility") {
                let clearRow = d.effectiveVisibility == .always && d.edge != .floating
                Row(title: "When the Dock is shown", subtitle: d.edge == .floating ? "Floating Docks do not hide at the edge; they fade in and out" : nil,
                    last: d.effectiveVisibility != .autoHide && !clearRow) {
                    Picker("", selection: Binding(get: { store.dock(id).effectiveVisibility },
                                                  set: { v in store.updateDock(id) { $0.visibility = v } })) {
                        ForEach(VisibilityMode.allCases.filter { d.edge != .floating || $0 != .autoHide }) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 300)
                }
                if clearRow {
                    KeepWindowsClearRow(dockID: id, edge: d.edge)
                }
                if d.effectiveVisibility == .autoHide {
                    SliderRow(title: "Delay before showing", value: store.dockBinding(id, \.showDelay), range: 0...1.5, step: 0.05,
                              format: { String(format: "%.2f s", $0) })
                    SliderRow(title: "Delay before hiding", value: store.dockBinding(id, \.hideDelay), range: 0...2, step: 0.05,
                              format: { String(format: "%.2f s", $0) })
                    SliderRow(title: "Activation zone", value: store.dockBinding(id, \.triggerSize), range: 1...40,
                              format: { "\(Int($0)) px" },
                              subtitle: d.edge.isVertical ? "Push the pointer against the \(d.edge.title.lowercased()) edge of the screen" : nil)
                    Row(title: "Show an indicator at the edge when the Dock is hidden", last: true) {
                        Toggle("", isOn: store.dockBinding(id, \.showEdgeHint)).labelsHidden().toggleStyle(.switch)
                    }
                }
            }

            Card(title: "Animation") {
                Row(title: "Show and hide", subtitle: d.showAnimation == .slide
                    ? (d.edge == .floating ? "Floating Docks fade in place" : "Slides in from the edge of the screen")
                    : (d.showAnimation == .fade ? "Fades in place" : "Grows from the edge of the screen")) {
                    Picker("", selection: store.dockBinding(id, \.showAnimation)) {
                        ForEach(ShowAnimation.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
                }
                SliderRow(title: "Show and hide speed", value: store.dockBinding(id, \.showAnimationSpeed), range: 0.3...3, step: 0.1,
                          format: { String(format: "%.1f×", $0) })
                Row(title: "Bounce when opening an app", subtitle: "The icon bounces until the app has started", last: true) {
                    Toggle("", isOn: store.dockBinding(id, \.bounceOnLaunch)).labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }
}

/// A live miniature of the selected dock on the Dock page: its items, size, spacing, placement, theme, running
/// indicators and hover effect. A pointer sweeps back and forth so Wave, Zoom and Lift can be seen in Settings.
struct DockLivePreview: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var running = RunningApps.shared

    var body: some View {
        let d = store.dock(dockID)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: d.effectiveHoverEffect == .none)) { tl in
            GeometryReader { box in
                scene(d, box: box.size, t: tl.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(height: d.edge.isVertical ? 300 : 180)
        .frame(maxWidth: .infinity)
        .background(Wallpaper())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: d.edge == .right ? .topLeading : .topTrailing) {
            Text("\(d.edge.title) · \(d.effectiveHoverEffect.title)")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(.black.opacity(0.3)))
                .padding(10)
        }
    }

    /// The dock at a reduced scale so the first few items fit the box, laid out with the real geometry and
    /// layout math (`buildEntries`, `computeLayout`).
    private func scene(_ d: DockConfig, box: CGSize, t: Double) -> some View {
        var dd = d
        dd.showRunning = false
        dd.showAddButton = false
        let items = Array(store.profile(forDock: dockID).items.prefix(d.edge.isVertical ? 5 : 10))
        let profile = Profile(name: "", items: items.isEmpty ? [.app("/System/Library/CoreServices/Finder.app")] : items)
        let vertical = d.edge.isVertical
        let effect = d.effectiveHoverEffect
        let ratio = effect == .none ? 1 : max(1, CGFloat(d.magnifiedSize / max(1, d.iconSize)))
        // Fit along the bar and across it (with room for growth and labels).
        let real = buildEntries(dock: dd, profile: profile, running: [], size: CGFloat(d.iconSize))
        let realCross = vertical ? max(CGFloat(d.iconSize), real.map(\.cross).max() ?? 0) : CGFloat(d.iconSize)
        let realLen = real.reduce(0) { $0 + $1.baseWidth } + CGFloat(d.spacing) * CGFloat(max(0, real.count - 1))
            + CGFloat(d.iconSize) * 0.28
        let mainRoom = (vertical ? box.height : box.width) - 40
        let crossRoom = (vertical ? box.width * 0.5 : box.height - 44) - CGFloat(d.distance)
        let k = max(0.2, min(1, mainRoom / max(1, realLen * (1 + (ratio - 1) * 0.5)),
                             crossRoom / max(1, realCross * 1.28 + CGFloat(d.iconSize) * (ratio - 1))))
        let size = (CGFloat(d.iconSize) * k).rounded()
        let entries = buildEntries(dock: dd, profile: profile, running: [], size: size)
        var g = DockGeometry()
        g.vertical = vertical
        g.size = size
        g.magSize = size * ratio
        g.cross = vertical ? max(size, entries.map(\.cross).max() ?? size) : 0
        g.pad = max(4, (size * 0.14).rounded())
        g.spacing = (CGFloat(d.spacing) * k).rounded()
        g.distance = d.edge == .floating ? 24 : max(2, CGFloat(d.distance) * k)
        g.effect = effect
        g.waveWidth = CGFloat(d.waveWidth)
        g.panelSize = box
        g.baseLength = entries.reduce(0) { $0 + $1.baseWidth } + g.spacing * CGFloat(max(0, entries.count - 1)) + g.pad * 2
        let mainLen = vertical ? box.height : box.width
        switch d.edge == .floating ? .center : d.align {
        case .center: g.baseStart = ((mainLen - g.baseLength) / 2).rounded()
        case .leading: g.baseStart = 14
        case .trailing: g.baseStart = (mainLen - g.baseLength - 14).rounded()
        }
        g.align = d.edge == .floating ? .center : d.align
        // The pointer sweeps along the middle 80 % of the bar.
        let px = g.baseStart + g.baseLength * (0.5 + 0.4 * sin(t * 0.9))
        let L = computeLayout(entries: entries, g: g, mag: MagState(x: px, amount: effect == .none ? 0 : 1, inBand: true))
        let edge = d.edge
        let theme = d.theme
        let stack = vertical
            ? AnyLayout(VStackLayout(alignment: edge.side == .leading ? .leading : .trailing, spacing: g.spacing))
            : AnyLayout(HStackLayout(alignment: edge.side == .bottom ? .bottom : .top, spacing: g.spacing))
        let depth = g.crossSize + (g.magSize - g.size) + g.pad
        return ZStack(alignment: edge.panelAlignment) {
            Color.clear
            stack {
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    tile(e, g: g, scale: i < L.scales.count ? L.scales[i] : 1, lift: L.lift(i), theme: theme, edge: edge,
                         hovered: L.hoveredIndex == i && d.showLabels, style: d.indicatorStyle)
                        .padding(Edge.Set(edge.side), vertical ? max(0, (g.crossSize - (e.cross > 0 ? e.cross : g.size)) / 2) : 0)
                        .zIndex(L.hoveredIndex == i ? 1 : 0)
                }
            }
            .padding(vertical ? .vertical : .horizontal, g.pad)
            .padding(Edge.Set(edge.side), g.pad)
            .frame(width: vertical ? depth : nil, height: vertical ? nil : depth, alignment: edge.side.alignment)
            .background(alignment: edge.side.alignment) {
                ThemedBackground(theme: theme, radius: min(g.barThickness * theme.cornerRadius, g.barThickness / 2),
                                 withinWindow: true, vertical: vertical)
                    .frame(width: vertical ? g.barThickness : nil, height: vertical ? nil : g.barThickness)
            }
            .offset(edge.offset(main: L.left, away: g.distance))
            if effect != .none {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
                    .offset(edge.offset(main: px - 4, away: g.distance + g.barThickness * 0.3))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: box.width, height: box.height)
        .themeScheme(theme)
    }

    @ViewBuilder
    private func tile(_ e: DockEntry, g: DockGeometry, scale: CGFloat, lift: CGFloat, theme: Theme, edge: DockEdge,
                      hovered: Bool, style: IndicatorStyle) -> some View {
        switch e.kind {
        case .pinned(let item) where item.kind == .separator:
            DividerTile(g: g)
        case .pinned(let item) where item.kind == .widget && item.widget != .trash:
            // Widgets as their symbol on a tile of the real size.
            let w = g.vertical ? (e.cross > 0 ? e.cross : g.size) : e.baseWidth
            let h = g.vertical ? e.baseWidth : g.size
            Image(systemName: item.widget?.symbol ?? "square")
                .font(.system(size: min(w, h) * 0.42, weight: .semibold))
                .foregroundStyle((item.tint ?? theme.accent).color)
                .frame(width: w, height: h)
                .background(RoundedRectangle(cornerRadius: min(w, h) * 0.24, style: .continuous)
                    .fill(Color.primary.opacity(theme.tileBackgrounds ? 0.08 : 0)))
                .hoverLabel(item.customLabel ?? item.displayName, show: hovered && item.customLabel != nil, edge: edge)
        case .pinned(let item):
            let sz = g.size * scale
            ItemGlyph(item: item, size: sz, theme: theme, vertical: g.vertical)
                .offset(edge.awayOffset(lift))
                .runningDot(item.kind == .app && running.app(forPath: item.path ?? "") != nil, g: g, edge: edge, theme: theme,
                            style: style)
                .hoverLabel(item.customLabel ?? item.displayName, show: hovered, edge: edge, lift: lift)
        case .grip:
            Image(systemName: "circle.grid.2x1.fill")
                .font(.system(size: g.size * 0.2)).rotationEffect(.degrees(90))
                .foregroundStyle(Color.primary.opacity(0.3))
                .frame(width: e.baseWidth, height: g.size)
        default:
            Color.clear.frame(width: e.baseWidth, height: g.size)
        }
    }
}

// MARK: - Content page

struct ContentPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let id = nav.dock
        let profile = store.profile(forDock: id)
        let pi = store.profileIndex(forDock: id)
        let sharedWith = store.config.docks.filter { $0.id != id && store.profile(forDock: $0.id).id == profile.id }.map(\.name)
        VStack(alignment: .leading, spacing: 20) {
            Card(title: "Profile") {
                Row(title: "Profile in this Dock",
                    subtitle: sharedWith.isEmpty ? "⌃⌥⌘1–9 switches Profile" : "Also shown in " + sharedWith.joined(separator: ", ")) {
                    Picker("", selection: Binding(get: { profile.id }, set: { store.setProfile($0, forDock: id) })) {
                        ForEach(store.config.profiles) { Text($0.name).tag($0.id) }
                    }.labelsHidden().frame(width: 180)
                }
                Row(title: "Profile name") {
                    TextField("Name", text: Binding(
                        get: { store.profile(forDock: id).name },
                        set: { store.config.profiles[store.profileIndex(forDock: id)].name = String($0.prefix(24)) }))
                        .textFieldStyle(.roundedBorder).frame(width: 180)
                }
                Row(title: "Manage Profiles", subtitle: "New and Duplicate show the new Profile in this Dock") {
                    HStack {
                        Button { store.addProfile(name: "Profile \(store.config.profiles.count + 1)", showIn: id) } label: { Label("New", systemImage: "plus") }
                            .disabled(store.config.profiles.count >= 9)
                        Button { store.duplicateProfile(forDock: id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            .disabled(store.config.profiles.count >= 9)
                        Button(role: .destructive) { store.deleteProfile(forDock: id) } label: { Label("Delete", systemImage: "trash") }
                            .disabled(store.config.profiles.count <= 1)
                    }
                }
                Row(title: "Can switch Profile", subtitle: "Profile switcher, swipe and ⌃⌥⌘1–9. Turn off to lock the Dock to its Profile.") {
                    Toggle("", isOn: store.dockBinding(id, \.allowProfileSwitch)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Show running apps (that are not kept in the Dock)", last: true) {
                    Toggle("", isOn: store.dockBinding(id, \.showRunning)).labelsHidden().toggleStyle(.switch)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(text: "In the Dock")
                    Spacer()
                    Text("Drag to reorder").font(.caption).foregroundStyle(.secondary)
                }
                List {
                    ForEach(profile.items) { item in
                        HStack(spacing: 10) {
                            icon(item).frame(width: 24, height: 24)
                            Text(item.displayName)
                            if item.kind == .folder { Text("folder").font(.caption).foregroundStyle(.secondary) }
                            if item.kind == .widget { Text("widget").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Button { withAnimation { store.remove(item.id) } } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in store.config.profiles[pi].items.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                HStack {
                    Button { AppDelegate.shared.pickAndAdd(dock: id) } label: { Label("Add App or Folder…", systemImage: "app.badge.plus") }
                    Button { SettingsNav.shared.page = .widgets } label: { Label("Add Widget…", systemImage: "rectangle.3.group") }
                    Button { store.add(.separator, toDock: id) } label: { Label("Separator", systemImage: "line.diagonal") }
                }
            }
        }
    }

    @ViewBuilder private func icon(_ item: DockItem) -> some View {
        switch item.kind {
        case .app, .folder: Image(nsImage: IconCache.icon(forPath: item.path ?? "")).resizable()
        case .widget:
            Image(systemName: item.widget?.symbol ?? "square")
                .foregroundStyle(.white)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.purple.gradient))
        case .separator: Image(systemName: "line.diagonal").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Behavior page

struct BehaviorPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var login = LoginModel.shared
    @ObservedObject var badges = BadgeMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Card(title: "Notifications") {
                Row(title: "Show badges on app icons", subtitle: "Unread messages in Teams, Outlook, etc.") {
                    Toggle("", isOn: store.binding(\.showBadges)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Briefly show the Dock and bounce the icon on new notifications",
                    subtitle: "Applies to the Docks that contain the app") {
                    Toggle("", isOn: store.binding(\.peekOnBadge)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Accessibility access",
                    subtitle: badges.trusted ? "Granted. Badges are working" : "Needed to read badges", last: true) {
                    if badges.trusted {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    } else {
                        Button("Grant Access…") { badges.requestAccess() }
                    }
                }
            }
            Card(title: "macOS Dock") {
                Row(title: "Replace the macOS Dock", subtitle: "Hides it completely while DockDock is running, including bouncing icons") {
                    Toggle("", isOn: Binding(
                        get: { store.settings.replaceSystemDock },
                        set: { on in
                            store.config.settings.replaceSystemDock = on
                            on ? SystemDock.hide() : SystemDock.restore()
                        })).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Restore the macOS Dock now", last: true) {
                    Button("Restore") {
                        store.config.settings.replaceSystemDock = false
                        SystemDock.restore()
                    }
                }
            }
            Card(title: "Apps") {
                Row(title: "Clicking the active app hides it") {
                    Toggle("", isOn: store.binding(\.clickActiveToHide)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Drag an item out of the Dock to remove it",
                    subtitle: "If you drop it on another Dock, it moves there", last: true) {
                    Toggle("", isOn: store.binding(\.dragOutToRemove)).labelsHidden().toggleStyle(.switch)
                }
            }
            Card(title: "Window Previews") {
                Row(title: "Window previews", subtitle: "Hover over an open app to see its windows (needs Screen Recording for thumbnails)") {
                    Toggle("", isOn: store.binding(\.windowPreviews)).labelsHidden().toggleStyle(.switch)
                }
                SliderRow(title: "Preview delay", value: store.binding(\.windowPreviewDelay), range: 0.3...3, step: 0.1,
                          format: { String(format: "%.1f s", $0) }, last: true,
                          subtitle: "How long to hover before the windows appear")
                    .disabled(!store.settings.windowPreviews)
                    .opacity(store.settings.windowPreviews ? 1 : 0.5)
            }
            Card(title: "App context menu") {
                ForEach(Array(AppMenuItem.allCases.enumerated()), id: \.element.id) { i, item in
                    Row(title: item.title, subtitle: item.subtitle, last: i == AppMenuItem.allCases.count - 1) {
                        Toggle("", isOn: Binding(
                            get: { store.settings.appMenuHas(item) },
                            set: { on in
                                var list = store.settings.appMenu.filter { $0 != item }
                                if on { list.append(item) }
                                store.config.settings.appMenu = AppMenuItem.allCases.filter(list.contains)
                            })).labelsHidden().toggleStyle(.switch)
                    }
                }
            }
            HStack {
                Text("The menu only shows what you have turned on. “Open” is always shown for apps that are not running.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Defaults") { store.config.settings.appMenu = AppMenuItem.defaults }
                    .controlSize(.small)
            }
            .padding(.horizontal, 4)
            .padding(.top, -12)
            Card(title: "System") {
                Row(title: "Open DockDock at login", subtitle: login.error) {
                    Toggle("", isOn: Binding(get: { login.enabled }, set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            login.error = nil
                        } catch { login.error = error.localizedDescription }
                        login.enabled = SMAppService.mainApp.status == .enabled
                    })).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Show icon in the menu bar", subtitle: "Widgets, themes, profiles and settings. Without the icon: right-click the Dock", last: true) {
                    Toggle("", isOn: Binding(get: { store.settings.showMenuBarIcon }, set: {
                        store.config.settings.showMenuBarIcon = $0
                        AppDelegate.shared.updateStatusItem()
                    })).labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }
}

// MARK: - Shortcuts page

struct ShortcutsPage: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Card(title: "Keyboard") {
                Row(title: "Global shortcuts") {
                    Toggle("", isOn: Binding(get: { store.settings.hotkeysEnabled }, set: {
                        store.config.settings.hotkeysEnabled = $0
                        AppDelegate.shared.registerHotkeys()
                    })).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Show / hide all Docks") { KeyCaps(keys: ["⌃", "⌥", "⌘", "D"]) }
                Row(title: "Switch to Profile 1–9",
                    subtitle: "In the Dock under the pointer, otherwise the first Dock that can switch Profile", last: true) {
                    KeyCaps(keys: ["⌃", "⌥", "⌘", "1…9"])
                }
            }
            Card(title: "Mouse & Trackpad") {
                Row(title: "Show Profile switcher when the mouse is over the Dock") {
                    Toggle("", isOn: store.binding(\.showProfileSwitcher)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Swipe sideways to switch Profile") {
                    Toggle("", isOn: store.binding(\.scrollToSwitchProfile)).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Reorder") { Text("Drag the icon").foregroundStyle(.secondary) }
                Row(title: "Move to another Dock") { Text("Drag the icon over to the other Dock").foregroundStyle(.secondary) }
                Row(title: "Add") { Text("Drop an app or folder on the Dock").foregroundStyle(.secondary) }
                Row(title: "Open files in an app") { Text("Drop files on the app icon").foregroundStyle(.secondary) }
                Row(title: "Adjust volume") { Text("Scroll over the audio widget").foregroundStyle(.secondary) }
                Row(title: "More options", last: true) { Text("Right-click").foregroundStyle(.secondary) }
            }
        }
    }
}

struct KeyCaps: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { k in
                Text(k)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
            }
        }
    }
}

// MARK: - About page

struct AboutPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DockDock").font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("A Dock for macOS with widgets, profiles, themes and multiple Docks.").foregroundStyle(.secondary)
                }
            }
            Card(title: "Data") {
                Row(title: "Import apps from the macOS Dock", subtitle: "Creates a new Profile and shows it in “\(store.dock(nav.dock).name)”") {
                    Button("Import") {
                        let items = Store.systemDockItems()
                        guard !items.isEmpty else { return }
                        store.addProfile(name: "macOS Dock", items: items + [.separator, .widget(.trash)], showIn: nav.dock)
                    }
                    .disabled(store.config.profiles.count >= 9)
                }
                Row(title: "Configuration file") {
                    Button("Show in Finder") {
                        store.save()
                        NSWorkspace.shared.activateFileViewerSelecting([Store.configURL])
                    }
                }
                Row(title: "Reset everything", subtitle: "Docks, profiles, themes and settings", last: true) {
                    Button("Reset…", role: .destructive) {
                        let a = NSAlert()
                        a.messageText = "Reset DockDock?"
                        a.informativeText = "All Docks, profiles and settings will be replaced with the default setup."
                        a.addButton(withTitle: "Reset")
                        a.addButton(withTitle: "Cancel")
                        if a.runModal() == .alertFirstButtonReturn {
                            let saved = store.config.savedSystemDock
                            var cfg = Store.defaultConfig()
                            cfg.savedSystemDock = saved
                            cfg.settings.replaceSystemDock = store.settings.replaceSystemDock
                            store.config = cfg
                            nav.selectedDock = nil
                        }
                    }
                }
            }
        }
    }
}
