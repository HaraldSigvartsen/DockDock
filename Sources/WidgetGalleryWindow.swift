import AppKit
import SwiftUI

// The widget gallery: a resizable window with a sidebar (sections, search), a grid of large cards that each draw the
// widget's real tile in preview mode, and a detail pane with its popover, what it needs and an Add button.
// It is a picker, not a settings page: choices about a widget live on the dock, as before. Logic is in
// WidgetGalleryModel.swift; previews never start timers, polling, network or prompts (`interactive: false`, and
// `dockVisible = false` so clocks draw once instead of ticking).

// MARK: - Window

final class WidgetGalleryWindow: NSObject, NSWindowDelegate {
    static let shared = WidgetGalleryWindow()
    private(set) var window: NSWindow?
    private var monitor: Any?

    /// Opens (or brings forward) the gallery, adding to `dock` (nil = keep the dock it was last used with).
    /// `quietly` is for the self-test: no activation, see-through, and no saved window frame in the user's defaults.
    func show(dock: UUID? = nil, quietly: Bool = false) {
        let model = WidgetGalleryModel.shared
        if let dock, Store.shared.dockConfig(dock) != nil { model.dockID = dock }
        if window == nil, !quietly, !AppDelegate.isToolRun { model.restoreSection() }
        model.fixSelection()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: GL.defaultSize.width, height: GL.defaultSize.height),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Widget Gallery"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: GL.minWidth, height: 520)
            let host = NSHostingController(rootView: WidgetGalleryView(model: model).appLocaleEnvironment())
            host.sizingOptions = []   // the window's own size rules, not the content's ideal size
            w.contentViewController = host
            w.setContentSize(GL.defaultSize)
            w.delegate = self
            // The size and place come back as the user left them.
            if quietly || AppDelegate.isToolRun {
                w.center()
            } else {
                if !w.setFrameUsingName("DockDockWidgetGallery") { w.center() }
                w.setFrameAutosaveName("DockDockWidgetGallery")
            }
            window = w
        }
        if quietly {
            window?.alphaValue = 0.01
            window?.ignoresMouseEvents = true
            window?.orderFrontRegardless()
        } else {
            window?.alphaValue = 1
            window?.ignoresMouseEvents = false
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        }
        installMonitor()
    }

    func windowWillClose(_ notification: Notification) {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            (self?.handleKey(e) ?? false) ? nil : e
        }
    }

    /// ⌘F search, ⌘W / Esc close, arrows move, Return adds. Only for keys pressed in the gallery window.
    private func handleKey(_ e: NSEvent) -> Bool {
        guard let w = window, e.window === w, NSApp.modalWindow == nil, w.attachedSheet == nil else { return false }
        let model = WidgetGalleryModel.shared
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        let typing = w.firstResponder is NSText
        if mods == .command {
            switch e.charactersIgnoringModifiers {
            case "f": model.focusSearch += 1; return true
            case "w": w.performClose(nil); return true
            default: return false
            }
        }
        guard mods.isEmpty else { return false }
        switch e.keyCode {
        case 53:   // Esc: first clears a search, then closes
            if model.searching { model.query = ""; model.fixSelection(); return true }
            w.performClose(nil)
            return true
        case 36, 76:   // Return
            guard model.selected != nil else { return false }
            model.addSelected()
            return true
        case 123, 124:   // ← → (inside the search field they move the cursor)
            if typing { return false }
            model.move(e.keyCode == 123 ? .left : .right, columns: model.columns)
            return true
        case 125, 126:
            model.move(e.keyCode == 125 ? .down : .up, columns: model.columns)
            return true
        default:
            return false
        }
    }
}

/// A vertical ScrollView; an image can't hold one, so offscreen renders get the plain content, cut off at the frame.
private struct GalleryScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if OffscreenRender.active {
            GeometryReader { g in content.frame(width: g.size.width, height: g.size.height, alignment: .top).clipped() }
        } else {
            ScrollView { content }
        }
    }
}

// MARK: - Layout constants

private enum GL {
    static let sidebar: CGFloat = 188
    static let detail: CGFloat = 232
    static let top: CGFloat = 46          // room for the traffic lights above the sidebar and the header
    static let gap: CGFloat = 10
    static let minCard: CGFloat = 128
    static let pad: CGFloat = 16
    static let divider: CGFloat = 1
    static let minWidth: CGFloat = 880
    static let defaultSize = NSSize(width: 1000, height: 680)
}

/// How many cards fit in a row of a gallery window of this width (the window minus sidebar, detail pane and padding).
enum GalleryLayout {
    static func columns(windowWidth: CGFloat) -> Int {
        let inner = max(0, windowWidth - GL.sidebar - GL.detail - GL.divider * 2 - GL.pad * 2)
        return max(1, Int((inner + GL.gap) / (GL.minCard + GL.gap)))
    }
    static var minWindowWidth: CGFloat { GL.minWidth }
}

// MARK: - Root

struct WidgetGalleryView: View {
    @ObservedObject var model: WidgetGalleryModel
    @ObservedObject var store = Store.shared

    var body: some View {
        HStack(spacing: 0) {
            GallerySidebar(model: model).frame(width: GL.sidebar)
            Divider()
            GalleryMain(model: model)
            Divider()
            GalleryDetail(model: model).frame(width: GL.detail)
        }
        .frame(minWidth: GL.minWidth, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }
}

// MARK: - Sidebar

private struct GallerySidebar: View {
    @ObservedObject var model: WidgetGalleryModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
                .padding(.horizontal, 12)
                .padding(.top, GL.top)
                .padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 2) {
                row(.all)
                row(.added)
                row(.new)
            }
            .padding(.horizontal, 8)
            Text("CATEGORIES")
                .font(.system(size: 10, weight: .bold)).tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 4)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(DEModel.categories, id: \.self) { row(.category($0)) }
            }
            .padding(.horizontal, 8)
            Spacer(minLength: 8)
            Divider().padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 2) {
                footerButton("Add App or Folder…", symbol: "plus.app") {
                    AppDelegate.shared.pickAndAdd(dock: model.targetDock)
                }
                footerButton("Add Separator", symbol: "line.diagonal") {
                    withAnimation(.spring(duration: 0.3)) { Store.shared.add(.separator, toDock: model.targetDock) }
                }
            }
            .padding(8)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.035))
        .onChange(of: model.focusSearch) { _, _ in searchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
            if OffscreenRender.active {   // (a text field can't be drawn into an image)
                Text(model.query.isEmpty ? "Search" : model.query).font(.system(size: 13))
                    .foregroundStyle(model.query.isEmpty ? .secondary : .primary)
                Spacer(minLength: 0)
            } else {
                TextField("Search", text: Binding(get: { model.query }, set: { model.query = $0; model.fixSelection() }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
                    .accessibilityLabel("Search widgets")
            }
            if !model.query.isEmpty {
                Button { model.query = ""; model.fixSelection() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    private func row(_ s: GallerySection) -> some View {
        let on = !model.searching && model.section == s
        let n = model.count(s)
        return Button { model.choose(s) } label: {
            HStack(spacing: 8) {
                Image(systemName: s.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(on ? Color.white : Color.accentColor)
                Text(s.sidebarTitle).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text("\(n)").font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(on ? Color.white.opacity(0.85) : Color.secondary)
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(s.title), \(n) widgets")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func footerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension GallerySection {
    /// Shorter than the heading where the sidebar is tight.
    var sidebarTitle: String {
        switch self {
        case .all: return "All"
        case .added: return "On this Dock"
        default: return title
        }
    }
}

// MARK: - Grid

private struct GalleryMain: View {
    @ObservedObject var model: WidgetGalleryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.heading).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                Spacer()
                let n = model.visible.count
                Text(n == 1 ? "1 widget" : "\(n) widgets").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, GL.pad)
            .padding(.top, 14)
            .frame(height: GL.top + 12, alignment: .top)
            .accessibilityAddTraits(.isHeader)
            Divider()
            grid
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var grid: some View {
        GeometryReader { geo in
            let inner = max(0, geo.size.width - GL.pad * 2)
            let cols = GalleryLayout.columns(windowWidth: geo.size.width + GL.sidebar + GL.detail + GL.divider * 2)
            let cardW = max(100, floor((inner - 10 - GL.gap * CGFloat(cols - 1)) / CGFloat(cols)))   // (10: the scroller)
            let counts = model.counts
            let theme = model.targetTheme
            let groups = model.groups
            ScrollViewReader { proxy in
                GalleryScroll {
                    if model.visible.isEmpty {
                        empty.frame(width: geo.size.width).padding(.top, 80)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            ForEach(groups, id: \.title) { g in
                                VStack(alignment: .leading, spacing: 10) {
                                    if let t = g.title {
                                        Text(t.uppercased())
                                            .font(.system(size: 10, weight: .bold)).tracking(0.8)
                                            .foregroundStyle(.secondary)
                                            .accessibilityAddTraits(.isHeader)
                                    }
                                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(cardW), spacing: GL.gap), count: cols),
                                              alignment: .leading, spacing: GL.gap) {
                                        ForEach(g.items) { w in
                                            GalleryCard(kind: w, width: cardW, theme: theme, count: counts[w] ?? 0,
                                                        selected: model.selected == w, model: model)
                                                .id(w)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(GL.pad)
                    }
                }
                .onChange(of: model.selected) { _, w in if let w { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(w) } } }
            }
            .onAppear { model.columns = cols }
            .onChange(of: cols) { _, c in model.columns = c }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: model.searching ? "magnifyingglass" : "checkmark.circle")
                .font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
            Text(model.searching ? "No widgets match “\(model.query.trimmingCharacters(in: .whitespaces))”" : "Nothing from this list yet")
                .font(.system(size: 14, weight: .medium))
            Text(model.searching ? "Try a word like clock, battery or backup." : "Widgets you add to this Dock show up here.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }
}

// MARK: - Card

/// Preview and name; Add appears on hover, the blurb is in the tooltip and the detail pane.
private struct GalleryCard: View {
    let kind: WidgetKind
    let width: CGFloat
    let theme: Theme
    let count: Int
    let selected: Bool
    @ObservedObject var model: WidgetGalleryModel
    @StateObject private var hoverFlag = StackFlag()

    var body: some View {
        let added = model.justAdded[kind] != nil
        let hover = hoverFlag.on
        return VStack(alignment: .leading, spacing: 6) {
            GalleryPreview(kind: kind, theme: theme, width: width - 12, height: 100, boost: 1.6, animate: hover)
                .overlay(alignment: .bottomTrailing) {
                    if hover || added {
                        Button { model.selected = kind; model.add(kind) } label: {
                            HStack(spacing: 3) {
                                Image(systemName: added ? "checkmark" : "plus").font(.system(size: 9, weight: .bold))
                                Text(added ? "Added" : "Add").font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Capsule().fill(added ? Color.green : Color.accentColor))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(6)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    }
                }
            HStack(spacing: 4) {
                Text(kind.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("\(count)").monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 3)
        }
        .padding(6)
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.09), lineWidth: selected ? 2 : 1))
        .shadow(color: .black.opacity(hover ? 0.20 : 0.07), radius: hover ? 10 : 3, y: hover ? 5 : 1)
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(.easeOut(duration: 0.15), value: added)
        .onHover { hoverFlag.on = $0 }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.selected = kind; model.add(kind) }
        .onTapGesture { model.selected = kind }
        // Drag onto the Dock editor on the Content page or onto a real Dock.
        .onDrag {
            DEModel.shared.beginDrag(.widget(kind))
            return NSItemProvider(object: PaletteDrop.payload(kind) as NSString)
        }
        .help(WidgetGalleryCatalog.blurb(kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Add to \(model.targetDockName)") { model.selected = kind; model.add(kind) }
    }

    private var accessibilityText: String {
        var s = "\(kind.title), \(kind.category). \(WidgetGalleryCatalog.blurb(kind))"
        if let n = WidgetGalleryCatalog.need(kind) { s += " \(n.name)." }
        if count > 0 { s += count == 1 ? " On this Dock." : " On this Dock \(count) times." }
        return s
    }
}

// MARK: - Preview

/// One saved item per widget, so previews don't make up a new id every time they draw.
@MainActor enum GalleryPreviewItems {
    private static var items: [WidgetKind: DockItem] = [:]
    static func item(_ k: WidgetKind) -> DockItem {
        if let i = items[k] { return i }
        let i = DockItem.widget(k)
        items[k] = i
        return i
    }
}

/// The widget's real tile in preview mode, drawn the way the target dock draws it, with sample data.
/// `wallpaper` puts it on the same backdrop the dock previews in Settings use, so glass and colours read as on screen.
struct GalleryPreview: View {
    let kind: WidgetKind
    let theme: Theme
    let width: CGFloat
    let height: CGFloat
    let boost: CGFloat
    var wallpaper = true
    /// The pointer is over the preview: animated widgets move (and only then).
    var animate = false

    @ViewBuilder private func tile(size: CGFloat, pad: CGFloat, wf: CGFloat, look: Theme) -> some View {
        let t = WidgetContent(item: GalleryPreviewItems.item(kind), size: size, theme: look, interactive: false)
            .frame(width: size * wf, height: size)
            .padding(pad)
            .background(ThemedBackground(theme: look, radius: size * 0.28, withinWindow: true))
            .themeScheme(look)
        // (tooltips and the like are platform views; an image can't hold them, so flatten the tile there)
        if OffscreenRender.active { t.drawingGroup() } else { t }
    }

    var body: some View {
        let look = theme.background == .transparent ? Theme.presets[3] : theme
        let base: CGFloat = 52, pad: CGFloat = 8
        let wf = kind.widthFactor
        let s = max(0.4, min(boost, (width - 2 * pad - 16) / (base * wf), (height - 2 * pad - 8) / base))
        let size = base * s
        ZStack {
            if wallpaper {
                Wallpaper().clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            tile(size: size, pad: pad, wf: wf, look: look)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .environment(\.dockVisible, false)   // clocks draw once; nothing ticks
        .environment(\.wmHovered, animate)   // animated widgets move only while hovered (WidgetMotion.swift)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Detail

private struct GalleryDetail: View {
    @ObservedObject var model: WidgetGalleryModel
    @StateObject private var previewHover = StackFlag()

    var body: some View {
        VStack(spacing: 0) {
            if let k = model.selected {
                GalleryScroll {
                    VStack(alignment: .leading, spacing: 14) {
                        GalleryPreview(kind: k, theme: model.targetTheme, width: GL.detail - 32, height: 120, boost: 2.1, animate: previewHover.on)
                            .overlay(Color.clear.contentShape(Rectangle()).onHover { previewHover.on = $0 })
                        VStack(alignment: .leading, spacing: 4) {
                            Text(k.title).font(.system(size: 20, weight: .semibold)).lineLimit(2)
                            Text(k.category).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        Text(WidgetGalleryCatalog.blurb(k))
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                        needs(k)
                        popoverPreview(k)
                    }
                    .padding(16)
                    .padding(.top, GL.top - 16)
                }
                Divider()
                footer(k)
            } else {
                Spacer()
                Text("Select a widget").font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.035))
    }

    @ViewBuilder private func needs(_ k: WidgetKind) -> some View {
        if let n = WidgetGalleryCatalog.need(k) {
            let (symbol, tint, title): (String, Color, String) = {
                switch n.kind {
                case .permission: return ("hand.raised.fill", .orange, "Needs permission: \(n.name)")
                case .optional: return ("info.circle.fill", .blue, n.name)
                case .internet: return ("network", .secondary, "Uses the internet")
                }
            }()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint).frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(n.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.10)))
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield").font(.system(size: 13)).foregroundStyle(.green)
                Text("Needs no permission").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// What opens when you click the widget on a dock, drawn from sample data.
    @ViewBuilder private func popoverPreview(_ k: WidgetKind) -> some View {
        if k.spec?.hasPopover == true, !WidgetGalleryCatalog.popoverNotPreviewed.contains(k.rawValue) {
            VStack(alignment: .leading, spacing: 6) {
                Text("WHEN YOU CLICK IT")
                    .font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
                GalleryPopoverPreview(kind: k, theme: model.targetTheme, width: GL.detail - 32)
            }
        }
    }

    private func footer(_ k: WidgetKind) -> some View {
        let store = Store.shared
        let docks = store.config.docks
        let n = model.counts[k] ?? 0
        let added = model.justAdded[k] != nil
        return VStack(spacing: 10) {
            if docks.count > 1 { dockPicker(docks) }
            if n > 0 {
                Text(n == 1 ? "Already on \(model.targetDockName)" : "Already on \(model.targetDockName) \(n) times")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Button { model.add(k) } label: {
                HStack(spacing: 6) {
                    Image(systemName: added ? "checkmark" : "plus").font(.system(size: 12, weight: .bold))
                    Text(added ? "Added" : "Add to \(model.targetDockName)")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(.white)
                .background(Capsule().fill(added ? Color.green : Color.accentColor))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(k.title) to \(model.targetDockName)")
        }
        .padding(14)
    }

    private func dockPicker(_ docks: [DockConfig]) -> some View {
        let chip = HStack(spacing: 6) {
            Image(systemName: "menubar.dock.rectangle").font(.system(size: 12)).foregroundStyle(.secondary)
            Text(model.targetDockName).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
        .contentShape(Rectangle())
        return HStack(spacing: 8) {
            Text("Dock").font(.system(size: 12)).foregroundStyle(.secondary)
            if OffscreenRender.active {
                chip   // (a Menu can't be drawn into an image)
            } else {
                Menu {
                    ForEach(docks) { d in
                        Button {
                            model.dockID = d.id
                        } label: {
                            if d.id == model.targetDock { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                        }
                    }
                } label: { chip }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .accessibilityLabel("Dock to add to")
                .accessibilityValue(model.targetDockName)
            }
        }
    }
}

/// The widget's popover content from sample data, at its own size and shrunk to fit the pane's width.
private struct GalleryPopoverPreview: View {
    let kind: WidgetKind
    let theme: Theme
    let width: CGFloat
    private let maxHeight: CGFloat = 360

    var body: some View {
        let item = GalleryPreviewItems.item(kind)
        let _: Void = { if kind == .qrCode { EWQRModel.shared.text[item.id] = "https://example.com" } }()
        let ctx = WidgetContext(item: item, size: 56, tiles: theme.tileBackgrounds, accent: theme.accent.color,
                                interactive: false, openPopover: {}, closePopover: {})
        let content = WidgetRegistry.popover(kind.rawValue, ctx: ctx).environment(\.dockVisible, false)
        // Measured once per widget with a hosting view, so the scale is known on the first draw (a preference wouldn't be).
        let natural = GalleryPopoverMetrics.size(kind.rawValue, content)
        let scale = natural.width > width ? width / natural.width : 1
        let h = min(natural.height * scale, maxHeight)
        content
            .fixedSize()
            .frame(width: natural.width, height: natural.height, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: natural.width * scale, height: h, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            .mask(alignment: .top) {
                // A tall popover fades out where the preview cuts it off.
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: natural.height * scale > maxHeight ? 0.82 : 1),
                                       .init(color: natural.height * scale > maxHeight ? .clear : .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

@MainActor private enum GalleryPopoverMetrics {
    private static var cache: [String: CGSize] = [:]
    static func size<V: View>(_ key: String, _ content: V) -> CGSize {
        if let s = cache[key] { return s }
        let s = NSHostingView(rootView: content.fixedSize()).fittingSize
        cache[key] = s
        return s
    }
}

// MARK: - Snapshot

extension AppDelegate {
    /// `--snapshot-gallery out.png [all|added|new|<category>] [--dark] [--select <kind>] [--query <text>] [--dock <n>]
    /// [--size WxH]` shows the gallery in a real window and captures it (see `WindowShot`), so controls look as on screen.
    @MainActor func snapshotGallery(to path: String) {
        let args = CommandLine.arguments
        func option(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let dark = args.contains("--dark")
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        SnapshotFixture.apply(args)
        let model = WidgetGalleryModel.shared
        if let n = option("--dock").flatMap(Int.init), n < Store.shared.config.docks.count { model.dockID = Store.shared.config.docks[n].id }
        if let i = args.firstIndex(of: "--snapshot-gallery"), i + 2 < args.count, !args[i + 2].hasPrefix("--") {
            let want = args[i + 2].lowercased()
            let section = WidgetGalleryCatalog.sections.first {
                if case .category(let c) = $0 { return c.lowercased().hasPrefix(want) }
                return $0.title.lowercased().hasPrefix(want)
            }
            if let section { model.choose(section) }
        }
        if let q = option("--query") { model.query = q }
        model.fixSelection()
        if let k = option("--select").flatMap(WidgetKind.init(rawValue:)) { model.selected = k }
        let size = option("--size").map { $0.split(separator: "x").compactMap { Double($0) } } ?? []
        WindowShot.capture(WidgetGalleryView(model: model).appLocaleEnvironment(),
                           size: size.count == 2 ? CGSize(width: size[0], height: size[1]) : CGSize(width: GL.defaultSize.width, height: GL.defaultSize.height),
                           dark: dark, to: path)
        NSApp.terminate(nil)
    }
}
