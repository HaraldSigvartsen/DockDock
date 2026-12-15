import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Navigation

/// Every setting lives on exactly one page: Docks for the set of docks, three pages for the selected dock
/// (what is in it, where it sits and how it looks), and three for the whole app.
enum SettingsPage: String, CaseIterable, Identifiable {
    case docks, content, layout, theme, general, shortcuts, about
    var id: String { rawValue }

    /// Also accepts the names of pages that were merged into others (used by snapshot runs).
    static func named(_ name: String) -> SettingsPage? {
        switch name {
        case "editor", "widgets": return .content
        case "dock": return .layout
        case "behavior": return .general
        default: return SettingsPage(rawValue: name)
        }
    }

    var title: String {
        switch self {
        case .docks: return "Docks"
        case .content: return "Content"
        case .layout: return "Layout"
        case .theme: return "Theme"
        case .general: return "General"
        case .shortcuts: return "Shortcuts"
        case .about: return "About DockDock"
        }
    }
    var symbol: String {
        switch self {
        case .docks: return "rectangle.stack.fill"
        case .content: return "square.grid.2x2.fill"
        case .layout: return "dock.rectangle"
        case .theme: return "paintpalette.fill"
        case .general: return "gearshape.fill"
        case .shortcuts: return "command"
        case .about: return "info.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .docks: return .indigo
        case .content: return .orange
        case .layout: return .blue
        case .theme: return .pink
        case .general: return .gray
        case .shortcuts: return .mint
        case .about: return .teal
        }
    }
    /// Pages that edit one dock and show the dock picker.
    var perDock: Bool { [.content, .layout, .theme].contains(self) }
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
    /// Registered, but macOS wants the person to approve it in System Settings → Login Items first.
    @Published var needsApproval = SMAppService.mainApp.status == .requiresApproval
    @Published var error: String?

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            // (The system's own wording is a code in a domain; this says where to go instead.)
            self.error = "Couldn’t change this. Use System Settings → General → Login Items."
        }
        refresh()
    }

    /// What the "Open at login" row says under its title.
    var note: String? { error ?? (needsApproval ? "Approve DockDock in System Settings → Login Items" : nil) }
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
}

// MARK: - Shell

struct SettingsView: View {
    /// The window's height; snapshot runs pass a taller one so a whole page shows without scrolling.
    var height: CGFloat = 640
    @ObservedObject var nav = SettingsNav.shared
    @ObservedObject var store = Store.shared
    @Environment(\.colorScheme) private var scheme

    private var content: some View {
        VStack(alignment: .leading, spacing: SK.s5) {
            Text(nav.page.title).font(.system(size: 26, weight: .bold, design: .rounded))
                .padding(.top, SK.s2)
                .accessibilityAddTraits(.isHeader)
            if nav.page.perDock { DockPicker() }
            page
        }
        .frame(maxWidth: SK.pageWidth, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.vertical, SK.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView { content }.id(nav.page)
        }
        .ignoresSafeArea()
        .frame(width: 900)
        .frame(minHeight: 520, idealHeight: height, maxHeight: .infinity)
        .tint(store.dock(nav.dock).theme.accent.settingsTint(dark: scheme == .dark))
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
                    Text("Version \(Updater.currentVersion)").font(.caption).foregroundStyle(.secondary)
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
                // The pages for the selected dock sit between two dividers.
                if p == .docks || p == .theme {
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
        case .content:
            VStack(alignment: .leading, spacing: 20) {
                DockEditorView(dockID: nav.dock)
                ContentOptionsCard()
            }
        case .layout: DockPage()
        case .theme: ThemePage()
        case .general: GeneralPage()
        case .shortcuts: ShortcutsPage()
        case .about: AboutPage()
        }
    }
}

// MARK: - Building blocks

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
                    .iconReflection(theme.iconReflection && item.kind != .separator, side: edge.side, length: 6)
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
        HStack(alignment: .top, spacing: SK.s2) {
            // Chips wrap onto more rows when there are many Docks or long names, instead of being squeezed.
            FlowLayout(spacing: SK.s2, rowSpacing: SK.s2) {
                ForEach(store.config.docks) { d in
                    let on = d.id == sel
                    let accent = d.theme.accent.color
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { nav.selectedDock = d.id }
                    } label: {
                        HStack(spacing: 7) {
                            DockGlyph(edge: d.edge, align: d.align, color: on ? d.theme.accent.readableText : accent)
                            Text(d.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                .frame(maxWidth: 170, alignment: .leading)
                                .fixedSize(horizontal: true, vertical: false)
                            if !d.enabled {
                                Text("off").font(.system(size: 10, weight: .bold)).opacity(0.7).fixedSize()
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .foregroundStyle(on ? d.theme.accent.readableText : Color.primary)
                        .background(Capsule().fill(on ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(on ? 0 : 0.1)))
                        .opacity(d.enabled || on ? 1 : 0.6)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(d.enabled ? d.name : "\(d.name), off")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Spacer(minLength: SK.s2)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { nav.page = .docks }
            } label: {
                Image(systemName: "rectangle.stack").font(.system(size: 13))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Manage Docks")
            .accessibilityLabel("Manage Docks")
        }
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
            // The map adds Docks and moves them; the list below turns them on and off, renames, duplicates and
            // deletes them. What a Dock shows and how it looks is on the Content, Layout and Theme pages.
            DockMapView()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(text: "Your Docks")
                    Spacer()
                    Button {
                        JiggleMode.shared.begin()
                    } label: { Label("Edit on Screen", systemImage: "hand.tap") }
                    .help("Edit the real Docks: drag to reorder, click × to remove, click an item to rename or tint it (⌃⌥⌘E)")
                }
                VStack(spacing: 10) {
                    ForEach(store.config.docks) { d in DockCard(dock: d) }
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
                    .accessibilityLabel("\(dock.name) shown")
                HStack(spacing: 2) {
                    iconButton("slider.horizontal.3", label: "Edit this Dock", help: "Edit this Dock") {
                        DMModel.shared.select(dock.id)
                        nav.page = .content
                    }
                    iconButton("plus.square.on.square", label: "Duplicate Dock", help: "Duplicate (the copy is placed on the opposite edge)") {
                        nav.selectedDock = store.duplicateDock(dock.id)
                    }
                    iconButton("trash", label: "Delete Dock", help: "Delete Dock") { confirmDelete() }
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
        // Through the map's model, so the map highlights the same Dock.
        withAnimation(.easeOut(duration: 0.15)) { DMModel.shared.select(dock.id) }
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

    private func iconButton(_ symbol: String, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(label)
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

/// The Theme page's transient state (an open editor, the last message, a file hovering over the page).
final class ThemePageState: ObservableObject {
    static let shared = ThemePageState()
    @Published var editing: ThemeEditSession?
    @Published var dropTargeted = false
    @Published var status: String?
}

struct ThemePage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared
    @ObservedObject var page = ThemePageState.shared

    var body: some View {
        let id = nav.dock
        let d = store.dock(id)
        let t = d.theme
        let custom = store.customTheme(t.id) != nil
        VStack(alignment: .leading, spacing: SK.s5) {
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

            // Themes: presets, then your own
            VStack(alignment: .leading, spacing: SK.s2) {
                HStack(spacing: SK.s2) {
                    SectionHeader(text: "Themes")
                    Spacer()
                    if let status = page.status {
                        Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .transition(.opacity)
                    }
                    Button { page.editing = .new(from: t, store: store) } label: { Label("New Theme", systemImage: "plus") }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    // A built-in theme can't change, so the editor opens on a copy of it (saved as a new theme).
                    Button(t.isPreset ? "Customise…" : "Edit…") {
                        page.editing = t.isPreset ? .new(from: t, store: store) : .edit(t, store: store)
                    }
                    .controlSize(.small)
                    .help(t.isPreset ? "Open the editor on a copy of this built-in theme" : "Open the theme editor")
                    Menu {
                        Button("Duplicate") { duplicate(t, dock: id) }
                        Button("Export…") { if let m = ThemeFiles.export(t) { page.status = m } }
                        Button("Import…") { importFiles(ThemeFiles.chooseImports(), dock: id) }
                        Divider()
                        Button("Rename…") { rename(t) }.disabled(!custom)
                        Button("Delete…", role: .destructive) { delete(t) }.disabled(!custom)
                        if store.config.docks.count > 1 {
                            Divider()
                            Button("Apply to All Docks") {
                                var c = store.config
                                for i in c.docks.indices { c.docks[i].theme = t }
                                store.config = c
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("More theme actions")
                        .help("Duplicate, export, import, rename, delete. You can also drop a .\(ThemeLibrary.fileExtension) file on this page.")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: SK.s3)], spacing: SK.s3) {
                    ForEach(store.allThemes) { p in
                        presetCard(p, selected: p.id == t.id, dock: id)
                    }
                }
            }

            Card(title: "Running indicator") {
                Row(title: "Style", info: "Marks apps that are open, on the screen-edge side of the icon. Its colour is part of the theme.",
                    last: true) {
                    Picker("Running indicator style", selection: store.dockBinding(id, \.indicatorStyle)) {
                        ForEach(IndicatorStyle.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
            }
        }
        .overlay {
            if page.dropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(t.accent.color.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(t.accent.color, style: StrokeStyle(lineWidth: 2, dash: [8, 5])))
                    .overlay(Text("Drop to import theme").font(.system(size: 15, weight: .semibold)).foregroundStyle(t.accent.color))
                    .padding(-8)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $page.dropTargeted) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    DispatchQueue.main.async {
                        if let url { urls.append(url) }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) { importFiles(urls, dock: id) }
            return true
        }
        .onDisappear { page.status = nil }
        .sheet(item: $page.editing) { s in
            ThemeEditorView(session: s, dockID: id) { saved in
                page.editing = nil
                if let saved { page.status = "Saved “\(saved.name)”" }
            }
        }
    }

    private func duplicate(_ t: Theme, dock id: UUID) {
        let n = store.duplicateTheme(t, applyTo: id)
        page.status = "Created “\(n.name)”"
    }

    private func rename(_ t: Theme) {
        guard let name = promptText("Rename Theme", message: "", value: t.name) else { return }
        store.renameTheme(t.id, to: name)
    }

    private func delete(_ t: Theme) {
        let using = store.config.docks.filter { $0.theme.id == t.id }.count
        if ThemeFiles.confirmDelete(t, docksUsing: using) {
            store.deleteTheme(t.id)
            page.status = "Deleted “\(t.name)”"
        }
    }

    /// Imports each file as a new theme (never over an existing one) and switches the dock to the last good one.
    private func importFiles(_ urls: [URL], dock id: UUID) {
        var done: [Theme] = []
        var failures: [String] = []
        for u in urls {
            switch store.importTheme(at: u, applyTo: nil) {
            case .success(let t): done.append(t)
            case .failure(let e): failures.append("\(u.lastPathComponent): \(e.localizedDescription)")
            }
        }
        if let last = done.last { store.updateDock(id) { $0.theme = last } }
        if !done.isEmpty { page.status = done.count == 1 ? "Imported “\(done[0].name)”" : "Imported \(done.count) themes" }
        if !failures.isEmpty { ThemeFiles.warn("Couldn't import", failures.joined(separator: "\n")) }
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
        .liveContextMenu {
            if !p.isPreset { Button("Edit…") { page.editing = .edit(p, store: store) } }
            Button("Duplicate") { duplicate(p, dock: id) }
            Button("Export…") { if let m = ThemeFiles.export(p) { page.status = m } }
            if store.customTheme(p.id) != nil {
                Button("Rename…") { rename(p) }
                Divider()
                Button("Delete…", role: .destructive) { delete(p) }
            }
        }
    }
}

// MARK: - Layout page

/// Visibility card: windows are kept out of the Dock's strip (needs Accessibility).
struct KeepWindowsClearRow: View {
    let dockID: UUID
    let edge: DockEdge
    @ObservedObject var store = Store.shared
    @ObservedObject var access = BadgeMonitor.shared

    var body: some View {
        let on = store.dock(dockID).keepWindowsClear
        let place = edge == .bottom ? "above" : (edge == .top ? "below" : "beside")
        // The setting only does something while the Dock stays on screen; with Auto-hide (the default for a new
        // Dock) windows may use the whole screen and the Dock slides over them, like the macOS Dock does.
        let notAlways = on && store.dock(dockID).effectiveVisibility != .always
        Row(title: "Keep windows \(place) the Dock",
            subtitle: on && !access.trusted ? "Needs Accessibility access, also for windows placed by Loop or Rectangle"
                : (notAlways ? "Not active: this Dock hides itself. Set Visibility to “Always visible” and windows stop \(place) it"
                   : "Also applies to windows placed by Loop, Rectangle or macOS tiling (needs Accessibility)"),
            info: "No window rests behind the Dock: maximised and snapped windows stop just before it, others are slid out of its way when you let go. Window managers such as Loop, Rectangle and Magnet can't know about this Dock, so DockDock waits for them to finish and then moves the window clear. Needs Accessibility.",
            last: true) {
            HStack(spacing: 8) {
                if on && !access.trusted {
                    Button("Allow…") { access.requestAccess() }
                } else if notAlways {
                    Button("Always visible") { store.updateDock(dockID) { $0.visibility = .always } }
                }
                Toggle("Keep windows clear of the Dock", isOn: store.dockBinding(dockID, \.keepWindowsClear)).labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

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

    /// Icons that grow past the magnified size would leave "Magnified size" showing a value the Dock doesn't use,
    /// so the magnified size stays a little above the icon size.
    private func iconSizeBinding(_ id: UUID) -> Binding<Double> {
        Binding(get: { store.dock(id).iconSize },
                set: { v in store.updateDock(id) { $0.iconSize = v; if $0.magnifiedSize < v + 8 { $0.magnifiedSize = min(160, v + 8) } } })
    }

    private let effectInfo = "Wave: icons near the pointer grow, like the macOS Dock. Zoom: only the icon under the pointer grows. Lift: icons rise without growing. None: icons stay still."

    var body: some View {
        let id = nav.dock
        let d = store.dock(id)
        let screens = NSScreen.screens
        let connected = Set(screens.compactMap { Displays.uuid($0) })
        let effect = d.effectiveHoverEffect
        let preset = DockSizePreset.matching(d)
        let accent = d.theme.accent.color
        VStack(alignment: .leading, spacing: SK.s5) {
            DockLivePreview(dockID: id)

            Card(title: "Position") {
                Row(title: "Screen", subtitle: d.screenMode == .specific && !connected.contains(d.screenID ?? "")
                    ? "Not connected, Dock hidden" : nil) {
                    Picker("Screen", selection: screenBinding(id)) {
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
                HStack(alignment: .top, spacing: SK.s5) {
                    VStack(spacing: 6) {
                        EdgePicker(edge: store.dockBinding(id, \.edge), accent: accent)
                        Text(d.edge.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: SK.s3) {
                        if d.edge == .floating {
                            Field(title: "Position") {
                                HStack(spacing: 6) {
                                    Button {
                                        withAnimation(.spring(duration: 0.35)) { store.updateDock(id) { $0.floatPositions = [:] } }
                                    } label: { Label("Reset Position", systemImage: "arrow.counterclockwise") }
                                    InfoTip(text: "Drag the handle ⠿ or the background between the icons. The position is remembered for each screen.")
                                }
                            }
                        } else {
                            Field(title: "Alignment") {
                                Picker("Alignment", selection: store.dockBinding(id, \.align)) {
                                    ForEach(DockAlign.allCases) { Text($0.title(for: d.edge)).tag($0) }
                                }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                            }
                            Field(title: "Distance from edge") {
                                HStack(spacing: SK.s2) {
                                    Slider(value: store.dockBinding(id, \.distance), in: 0...60, step: 1).frame(width: 190)
                                    Text("\(Int(d.distance)) pt").monospacedDigit().foregroundStyle(.secondary)
                                        .frame(width: SK.sliderValue, alignment: .trailing)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, SK.s3)
            }

            Card(title: "Size") {
                Row(title: "Size") {
                    SizeChips(selection: preset, choose: { p in store.updateDock(id) { $0.apply(p) } }, accent: accent)
                }
                SliderRow(title: "Icon size", value: iconSizeBinding(id), range: 28...96, format: { "\(Int($0)) pt" },
                          info: "Shrinks automatically when the Dock doesn't fit on the screen.")
                ToggleRow(title: "Names on hover", isOn: store.dockBinding(id, \.showLabels))
                ToggleRow(title: "+ button in the Dock", info: "Widgets and settings are also in the menu bar icon.", last: true,
                          isOn: store.dockBinding(id, \.showAddButton))
                AdvancedGroup(id: "layout.size") {
                    SliderRow(title: "Spacing between items", value: store.dockBinding(id, \.spacing), range: 0...20,
                              format: { "\(Int($0)) pt" })
                    Row(title: "Room around widgets", info: "Cards like Now Playing and Next Meeting get more air than icons.", last: true) {
                        Picker("Room around widgets", selection: store.dockBinding(id, \.widgetSpacing)) {
                            ForEach(WidgetSpacing.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                    }
                }
            }

            Card(title: "Motion") {
                Row(title: "Hover effect", info: effectInfo) {
                    Picker("Hover effect", selection: effectBinding(id)) {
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
                ToggleRow(title: "Bounce when opening an app", last: true, isOn: store.dockBinding(id, \.bounceOnLaunch))
                if effect != .none {
                    AdvancedGroup(id: "layout.motion") {
                        if effect == .wave || effect == .lift {
                            SliderRow(title: "Wave width", value: store.dockBinding(id, \.waveWidth), range: 1.5...5, step: 0.1,
                                      format: { String(format: "%.1f×", $0) },
                                      info: "How far the effect reaches on each side of the pointer, in icon sizes.")
                        }
                        SliderRow(title: "Animation speed", value: store.dockBinding(id, \.hoverSpeed), range: 0.3...3, step: 0.1,
                                  format: { String(format: "%.1f×", $0) }, last: true,
                                  info: "How quickly icons respond to the pointer and settle again.")
                    }
                }
            }

            Card(title: "Visibility") {
                let clearRow = d.effectiveVisibility == .always && d.edge != .floating
                Row(title: "Show the Dock",
                    info: d.edge == .floating ? "Floating Docks do not hide at the edge; they fade in and out."
                        : (d.effectiveVisibility == .intellihide
                           ? "Slides away while a window is over it, and back when the window has moved off. Resting the pointer at the edge still shows it."
                           : "Auto-hide shows the Dock when the pointer rests at the screen edge."),
                    last: true) {
                    Picker("Show the Dock", selection: Binding(get: { store.dock(id).effectiveVisibility },
                                                  set: { v in store.updateDock(id) { $0.visibility = v } })) {
                        ForEach(VisibilityMode.allCases.filter { d.edge != .floating || !$0.hidesAtEdge }) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 260)
                }
                if clearRow {
                    Divider().opacity(0.6)
                    KeepWindowsClearRow(dockID: id, edge: d.edge)
                }
                AdvancedGroup(id: "layout.visibility") {
                    if d.effectiveVisibility.hidesAtEdge {
                        SliderRow(title: "Delay before showing", value: store.dockBinding(id, \.showDelay), range: 0...1.5, step: 0.05,
                                  format: { String(format: "%.2f s", $0) })
                        SliderRow(title: "Delay before hiding", value: store.dockBinding(id, \.hideDelay), range: 0...2, step: 0.05,
                                  format: { String(format: "%.2f s", $0) })
                        SliderRow(title: "Activation zone", value: store.dockBinding(id, \.triggerSize), range: 1...40,
                                  format: { "\(Int($0)) px" },
                                  info: d.edge.isVertical ? "Push the pointer against the \(d.edge.title.lowercased()) edge of the screen." : nil)
                        ToggleRow(title: "Edge indicator while hidden", isOn: store.dockBinding(id, \.showEdgeHint))
                    }
                    Row(title: "Show and hide",
                        info: d.edge == .floating ? "Floating Docks fade in place." : nil) {
                        Picker("Show and hide animation", selection: store.dockBinding(id, \.showAnimation)) {
                            ForEach(ShowAnimation.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    }
                    SliderRow(title: "Show and hide speed", value: store.dockBinding(id, \.showAnimationSpeed), range: 0.3...3, step: 0.1,
                              format: { String(format: "%.1f×", $0) }, last: true)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let d = store.dock(dockID)
        // The pointer only sweeps while there is something to see: an effect to show, motion allowed, and the
        // Settings window in front. A window behind others (or with Reduce Motion on) draws one still frame.
        let paused = d.effectiveHoverEffect == .none || reduceMotion || activeState == .inactive
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { tl in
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
            DividerTile(g: g, blank: item.isBlankSpace, length: e.baseWidth)
        case .pinned(let item) where item.kind == .widget && item.widget != .trash:
            // Widgets as their symbol on a tile of the real size.
            let w = g.vertical ? (e.cross > 0 ? e.cross : g.size) : e.baseWidth - e.margin * 2
            let h = g.vertical ? e.baseWidth - e.margin * 2 : g.size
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

/// The rest of the Content page, under the editor: what the Profile is called and how the Dock uses it.
/// Choosing, adding, duplicating and deleting Profiles is in the bar at the top of the editor.
struct ContentOptionsCard: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        let id = nav.dock
        Card(title: "Profile") {
            Row(title: "Name") {
                TextField("Name", text: Binding(
                    get: { store.profile(forDock: id).name },
                    set: { store.config.profiles[store.profileIndex(forDock: id)].name = String($0.prefix(24)) }))
                    .textFieldStyle(.roundedBorder).frame(width: 180)
            }
            ToggleRow(title: "Can switch Profile",
                      info: "Profile switcher, swipe and ⌃⌥⌘1–9. Turn off to lock the Dock to its Profile.",
                      isOn: store.dockBinding(id, \.allowProfileSwitch))
            ToggleRow(title: "Show other running apps",
                      info: "Apps that are open but not kept in the Dock appear at its end.", last: true,
                      isOn: store.dockBinding(id, \.showRunning))
        }
    }
}

// MARK: - General page

struct GeneralPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var login = LoginModel.shared

    /// Chip names for the app context menu (the menu's own names are longer).
    private func chipTitle(_ i: AppMenuItem) -> String {
        switch i {
        case .title: return "App name"
        case .open: return "Open"
        case .closeWindows: return "Close windows"
        case .hide: return "Hide"
        case .quit: return "Quit"
        case .forceQuit: return "Force Quit"
        case .reveal: return "Show in Finder"
        case .keepRemove: return "Keep in Dock"
        case .dockMenu: return "DockDock menu"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SK.s5) {
            SetupCard()

            Card(title: "Startup") {
                Row(title: "Open at login", subtitle: login.note) {
                    HStack(spacing: SK.s2) {
                        if login.needsApproval {
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
                        }
                        Toggle("Open at login", isOn: Binding(get: { login.enabled || login.needsApproval }, set: { login.set($0) }))
                            .labelsHidden().toggleStyle(.switch)
                    }
                }
                ToggleRow(title: "Menu bar icon", info: "Widgets, themes, Profiles and settings. Without it: right-click the Dock.",
                          isOn: Binding(get: { store.settings.showMenuBarIcon }, set: {
                              store.config.settings.showMenuBarIcon = $0
                              AppDelegate.shared.updateStatusItem()
                          }))
                Row(title: "Replace the macOS Dock",
                    info: "Hides it completely while DockDock is running, including bouncing icons. Restore brings it back now.",
                    last: true) {
                    HStack(spacing: SK.s2) {
                        // Only while there is something to put back: with nothing saved, restoring would reset the
                        // macOS Dock's own preferences to the defaults.
                        if SystemDock.canRestore(replacing: store.settings.replaceSystemDock, saved: store.config.savedSystemDock) {
                            Button("Restore") {
                                store.config.settings.replaceSystemDock = false
                                SystemDock.restore()
                            }
                            .controlSize(.small)
                            .help("Bring the macOS Dock back now")
                        }
                        Toggle("Replace the macOS Dock", isOn: Binding(
                            get: { store.settings.replaceSystemDock },
                            set: { on in
                                store.config.settings.replaceSystemDock = on
                                on ? SystemDock.hide() : SystemDock.restore()
                            })).labelsHidden().toggleStyle(.switch)
                    }
                }
            }

            Card(title: "Behaviour") {
                ToggleRow(title: "Click the active app to hide it", isOn: store.binding(\.clickActiveToHide))
                ToggleRow(title: "Drag an item out to remove it", info: "If you drop it on another Dock, it moves there.",
                          isOn: store.binding(\.dragOutToRemove))
                ToggleRow(title: "Profile switcher on hover", info: "Only on Docks that can switch Profile (Content page).",
                          isOn: store.binding(\.showProfileSwitcher))
                ToggleRow(title: "Swipe sideways to switch Profile", isOn: store.binding(\.scrollToSwitchProfile))
                ToggleRow(title: "Show Docks in full screen",
                          info: "Off: a display with a full-screen app has no Dock. On: the Dock slides in when the pointer rests at its edge.",
                          isOn: store.binding(\.showDocksInFullScreen))
                ToggleRow(title: "Modifier clicks like the macOS Dock",
                          info: "⌘-click shows the app in Finder. ⌥-click switches to it and hides the app you came from. ⌘⌥-click hides all the others.",
                          isOn: store.binding(\.modifierClicks))
                ToggleRow(title: "Hide Docks from screen sharing",
                          info: "Keeps the Docks and their previews out of screen sharing, recordings and screenshots.",
                          isOn: store.binding(\.hideFromScreenSharing))
                ToggleRow(title: "Allow dockdock:// links",
                          info: "Switch Profile or show and hide the Docks from Shortcuts, a Focus automation or a script: open dockdock://profile/Work or dockdock://toggle.",
                          last: true, isOn: store.binding(\.allowURLCommands))
            }

            Card(title: "Notifications & previews") {
                ToggleRow(title: "Badges on app icons", info: "Unread messages in Teams, Outlook and the like.",
                          isOn: store.binding(\.showBadges))
                ToggleRow(title: "Peek and bounce on new notifications",
                          info: "Briefly shows the Dock and bounces the icon, on the Docks that contain the app.",
                          isOn: store.binding(\.peekOnBadge))
                ToggleRow(title: "Window previews",
                          info: "Hover over an open app to see its windows. Thumbnails need Screen Recording.",
                          isOn: store.binding(\.windowPreviews))
                SliderRow(title: "Preview delay", value: store.binding(\.windowPreviewDelay), range: 0.3...3, step: 0.1,
                          format: { String(format: "%.1f s", $0) })
                    .disabled(!store.settings.windowPreviews)
                    .opacity(store.settings.windowPreviews ? 1 : 0.5)
                ToggleRow(title: "Move & Resize windows",
                          info: "Halves, quarters, Fill and Center for an app’s window, from its right-click menu and its previews, inside the space your Docks leave free. Needs Accessibility.",
                          last: true, isOn: store.binding(\.windowLayout))
            }

            Card(title: "App context menu", accessory: {
                HStack(spacing: SK.s2) {
                    InfoTip(text: "The menu only shows what you turn on. With Accessibility access it also lists the app’s open windows at the top. “Open” is always shown for apps that are not running.")
                    Button("Defaults") { store.config.settings.appMenu = AppMenuItem.defaults }
                        .controlSize(.small)
                        .disabled(store.settings.appMenu == AppMenuItem.defaults)
                }
            }) {
                ToggleGrid(items: AppMenuItem.allCases, title: chipTitle, help: { $0.subtitle },
                           isOn: { store.settings.appMenuHas($0) },
                           set: { item, on in
                               var list = store.settings.appMenu.filter { $0 != item }
                               if on { list.append(item) }
                               store.config.settings.appMenu = AppMenuItem.allCases.filter(list.contains)
                           })
            }
        }
    }
}

// MARK: - Shortcuts page

struct ShortcutsPage: View {
    @ObservedObject var store = Store.shared

    private let gestures: [(symbol: String, gesture: String, action: String)] = [
        ("hand.draw", "Swipe sideways", "Switch Profile"),
        ("arrow.left.and.right", "Drag an icon", "Reorder"),
        ("rectangle.on.rectangle", "Drag to another Dock", "Move"),
        ("square.and.arrow.down", "Drop an app or folder", "Add"),
        ("doc.on.doc", "Drop files on an icon", "Open with it"),
        ("speaker.wave.2", "Scroll on audio widget", "Volume"),
        ("cursorarrow.click.2", "Right-click", "More options"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: SK.s5) {
            Card(title: "Keyboard") {
                let on = store.settings.hotkeysEnabled
                ToggleRow(title: "Global shortcuts", isOn: Binding(get: { store.settings.hotkeysEnabled }, set: {
                    store.config.settings.hotkeysEnabled = $0
                    AppDelegate.shared.registerHotkeys()
                }))
                Row(title: "Show / hide all Docks") { KeyCaps(keys: ["⌃", "⌥", "⌘", "D"]).opacity(on ? 1 : 0.4) }
                Row(title: "Edit Docks on screen",
                    info: "Items wiggle: drag to reorder, × removes, click to rename or tint. Esc finishes.") {
                    KeyCaps(keys: ["⌃", "⌥", "⌘", "E"]).opacity(on ? 1 : 0.4)
                }
                Row(title: "Switch to Profile 1–9",
                    info: "In the Dock under the pointer, otherwise the first Dock that can switch Profile.") {
                    KeyCaps(keys: ["⌃", "⌥", "⌘", "1…9"]).opacity(on ? 1 : 0.4)
                }
                Row(title: "Keyboard access",
                    info: "Puts the keyboard on the Dock under the pointer, like ⌃Fn A on the macOS Dock. ← → move (↑ ↓ on a side Dock), Return or Space opens, ↑ opens the menu (↓ on a top Dock), type a name to jump to it, Esc leaves.",
                    last: true) {
                    HStack(spacing: SK.s3) {
                        if store.settings.keyboardAccess {
                            ShortcutRecorder(shortcut: Binding(get: { store.settings.keyboardShortcut }, set: {
                                store.config.settings.keyboardShortcut = $0
                            }))
                            .help("Click to record another shortcut. Needs ⌃ or ⌥.")
                        }
                        Toggle("Keyboard access", isOn: Binding(get: { store.settings.keyboardAccess }, set: {
                            store.config.settings.keyboardAccess = $0
                            AppDelegate.shared.registerHotkeys()
                        })).labelsHidden().toggleStyle(.switch)
                            .disabled(!on)
                    }
                    .opacity(on ? 1 : 0.5)
                    .disabled(!on)
                }
            }

            Card(title: "Mouse & trackpad") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: SK.s3), GridItem(.flexible())], alignment: .leading, spacing: SK.s3) {
                    ForEach(gestures, id: \.gesture) { g in
                        HStack(spacing: 10) {
                            Image(systemName: g.symbol)
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28, height: 28)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.opacity(0.12)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.gesture).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(g.action).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.vertical, SK.s3)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.map(KeyCaps.spoken).joined(separator: " "))
    }

    /// What VoiceOver says for a key cap.
    static func spoken(_ k: String) -> String {
        switch k {
        case "⌃": return "Control"
        case "⌥": return "Option"
        case "⇧": return "Shift"
        case "⌘": return "Command"
        case "←": return "Left arrow"
        case "→": return "Right arrow"
        case "↑": return "Up arrow"
        case "↓": return "Down arrow"
        case "↩": return "Return"
        case "⇥": return "Tab"
        case "⌫": return "Delete"
        case "1…9": return "1 to 9"
        default: return k
        }
    }
}

// MARK: - About page

struct AboutPage: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var nav = SettingsNav.shared
    @ObservedObject var updater = Updater.shared

    private var updateStatus: String {
        switch updater.status {
        case .checking: return "Checking…"
        case .installing: return "Downloading and installing…"
        case .available(let r): return "DockDock \(r.version) is available"
        case .failed(let e): return "Last check failed: \(e)"
        case .upToDate, .idle:
            guard let d = updater.lastCheck else { return "Not checked yet" }
            return "Up to date · checked " + d.formatted(.relative(presentation: .named))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SK.s5) {
            HStack(spacing: SK.s4) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text("DockDock").font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("Version \(Updater.currentVersion)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Card(title: "Updates") {
                ToggleRow(title: "Check automatically",
                          info: "Once a day from GitHub. An update is only installed if it’s signed like this copy.",
                          isOn: $updater.automatic)
                Row(title: updateStatus, last: true) {
                    if case .available(let r) = updater.status {
                        Button("Install and Relaunch") { Task { await updater.install(r) } }
                    } else {
                        Button("Check Now") { Task { await updater.check(userInitiated: true) } }
                            .disabled(updater.status == .checking || updater.status == .installing)
                    }
                }
            }
            Card(title: "Links") {
                Row(title: "Release notes") { Link("What’s new", destination: URL(string: "https://github.com/\(Updater.repo)/releases")!) }
                Row(title: "Source code and issues", last: true) { Link("GitHub", destination: URL(string: "https://github.com/\(Updater.repo)")!) }
            }
            Card(title: "Data") {
                Row(title: "Import from the macOS Dock",
                    info: "Creates a new Profile and shows it in “\(store.dock(nav.dock).name)”.") {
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
                Row(title: "Reset everything", info: "Docks, Profiles, themes and settings.", last: true) {
                    Button("Reset…", role: .destructive) {
                        let a = NSAlert()
                        a.messageText = "Reset DockDock?"
                        a.informativeText = "All Docks, Profiles and settings will be replaced with the default setup."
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
