import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Visual dock editor

/// A large live replica of one dock that is edited in place: drag items to reorder them, drag widgets
/// in from the palette, drag an item onto the trash target (or press Delete) to remove it, and click
/// an item to edit it in the inspector. Every change goes straight to `Store`, so the real dock follows.
struct DockEditorView: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared

    var body: some View {
        // Falls back to the first dock if this one was deleted.
        let id = store.dock(dockID).id
        VStack(alignment: .leading, spacing: 20) {
            DEProfileBar(dockID: id)
            VStack(alignment: .leading, spacing: 8) {
                DEStage(dockID: id)
                DEHints()
            }
            DEInspector(dockID: id)
            DEPalette(dockID: id)
            DEControls(dockID: id)
        }
        .background(DEWindowReader { DEModel.shared.window = $0 }.frame(width: 0, height: 0))
        .onAppear { DEModel.shared.attach(id) }
        .onDisappear { DEModel.shared.detach() }
        .onChange(of: id) { _, new in DEModel.shared.attach(new) }
    }
}

// MARK: - Editor state

enum DESelection: Equatable {
    case item(UUID)
    /// A running app that isn't kept in the dock (shown when the dock shows running apps).
    case running(pid_t)
}

enum DEDrag: Equatable {
    /// An item of the dock being reordered or dragged onto the trash target.
    case item(UUID)
    case widget(WidgetKind)
    case separator

    var isItem: Bool {
        if case .item = self { return true }
        return false
    }
}

/// Where a dragged palette entry (or file) will land: before or after an item.
struct DEInsertion: Equatable {
    var target: UUID
    var after: Bool
}

final class DEModel: ObservableObject {
    static let shared = DEModel()
    @Published var selection: DESelection?
    @Published var dragging: DEDrag?
    @Published var insertion: DEInsertion?
    @Published var trashHot = false
    @Published var category: String = DEModel.categories.first ?? "Mac"
    private(set) var dockID: UUID?
    /// The settings window, so Delete only acts there.
    weak var window: NSWindow?
    private var keyMonitor: Any?
    private var dragWatch: Timer?
    private var releasedAt: Date?

    /// Widget categories in display order, plus any category a widget uses that the list misses.
    static var categories: [String] {
        var list = WidgetKind.categories
        for w in WidgetKind.allCases where !list.contains(w.category) { list.append(w.category) }
        return list
    }

    func attach(_ id: UUID) {
        if dockID != id { selection = nil }
        dockID = id
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            (self?.handleKey(e) ?? false) ? nil : e
        }
    }

    func detach() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        endDrag()
    }

    /// Delete / Forward Delete removes the selected item, Escape clears the selection.
    private func handleKey(_ e: NSEvent) -> Bool {
        guard let w = window, e.window === w, NSApp.modalWindow == nil, !(w.firstResponder is NSText),
              e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch e.keyCode {
        case 51, 117:
            guard case .item(let id) = selection, owns(id) else { return false }
            remove(id)
            return true
        case 53:
            guard selection != nil else { return false }
            withAnimation(.easeOut(duration: 0.15)) { selection = nil }
            return true
        default:
            return false
        }
    }

    /// The item is in the edited dock's profile.
    func owns(_ item: UUID) -> Bool {
        guard let dockID else { return false }
        return Store.shared.profile(forDock: dockID).items.contains { $0.id == item }
    }

    func select(_ s: DESelection?) {
        withAnimation(.easeOut(duration: 0.15)) { selection = s }
    }

    func remove(_ id: UUID) {
        if selection == .item(id) { selection = nil }
        withAnimation(.spring(duration: 0.3)) { Store.shared.remove(id) }
        NSSound(named: "Pop")?.play()
    }

    /// Adds an item before/after another one (or at the end, before a trailing trash) and selects it.
    func insert(_ item: DockItem, into dock: UUID, at spot: DEInsertion?) {
        let store = Store.shared
        withAnimation(.spring(duration: 0.3)) {
            let pi = store.profileIndex(forDock: dock)
            var items = store.config.profiles[pi].items
            if let spot, let i = items.firstIndex(where: { $0.id == spot.target }) {
                items.insert(item, at: spot.after ? i + 1 : i)
                store.config.profiles[pi].items = items
            } else {
                store.add(item, toDock: dock)
            }
        }
        select(.item(item.id))
    }

    // SwiftUI has no "drag ended" callback, so a drag that ends outside every drop target is
    // noticed by watching for the mouse button to be released.
    func beginDrag(_ d: DEDrag) {
        dragging = d
        insertion = nil
        trashHot = false
        releasedAt = nil
        DEHover.shared.flatten()
        dragWatch?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.watchDrag() }
        RunLoop.main.add(t, forMode: .common)
        dragWatch = t
    }

    private func watchDrag() {
        guard NSEvent.pressedMouseButtons == 0 else { releasedAt = nil; return }
        if let r = releasedAt {
            // Leave time for performDrop, which runs as the button is released.
            if Date().timeIntervalSince(r) > 0.3 { endDrag() }
        } else {
            releasedAt = Date()
        }
    }

    func endDrag() {
        dragWatch?.invalidate()
        dragWatch = nil
        releasedAt = nil
        if dragging != nil { dragging = nil }
        if insertion != nil { insertion = nil }
        if trashHot { trashHot = false }
    }
}

/// Magnification of the replica, kept apart so mouse moves only redraw the stage.
final class DEHover: ObservableObject {
    static let shared = DEHover()
    @Published var mag = MagState()
    /// Last measured stage width; the stage height depends on how far the icons had to shrink to fit.
    @Published private(set) var stageWidth: CGFloat = 623

    func flatten() {
        if mag != MagState() { mag = MagState() }
    }

    func measured(_ w: CGFloat) {
        if w > 1, abs(w - stageWidth) > 0.5 { stageWidth = w }
    }
}

// MARK: - Replica layout

/// The replica's geometry: the dock's own entries and proportions, scaled down when the real dock
/// would not fit the stage.
private struct DELayout {
    let dock: DockConfig
    let entries: [DockEntry]
    let g: DockGeometry
    let top: Bool
    let width: CGFloat
    let height: CGFloat

    /// Space between the bar and the stage edge it sits on.
    static let margin: CGFloat = 26
    /// Room for the name chip and the trash target.
    static let chrome: CGFloat = 46
    /// Room for the hover label above magnified icons.
    static let labelRoom: CGFloat = 30

    private static func ratio(_ d: DockConfig) -> CGFloat {
        d.magnification ? max(CGFloat(d.magnifiedSize), CGFloat(d.iconSize)) / CGFloat(max(1, d.iconSize)) : 1
    }

    /// The icon size at which the bar plus its magnification stays at most 176 pt tall.
    static func capSize(_ d: DockConfig) -> CGFloat {
        let s = CGFloat(d.iconSize)
        let tall = s * ratio(d) + max(6, s * 0.14) * 2
        return tall > 176 ? floor(s * 176 / tall) : s
    }

    /// `height` nil: just tall enough for the (fitted) bar, its magnification and the chrome.
    init(dock d: DockConfig, profile: Profile, running: [NSRunningApplication], width: CGFloat, height fixed: CGFloat? = nil) {
        dock = d
        top = d.edge == .top
        self.width = width
        let ratio = DELayout.ratio(d)
        let icon = CGFloat(max(1, d.iconSize))
        // Same idea as the real dock: shrink the icons until the bar (and its growth) fits.
        var size = DELayout.capSize(d)
        var list: [DockEntry] = []
        for _ in 0..<6 {
            list = buildEntries(dock: d, profile: profile, running: running, size: size)
            let pad = max(6, (size * 0.14).rounded())
            let sp = CGFloat(d.spacing) * size / icon
            let gaps = sp * CGFloat(max(0, list.count - 1))
            let w = list.reduce(0) { $0 + $1.baseWidth } + gaps + pad * 2
            let avail = width - 36 - (ratio - 1) * size * 2
            if w <= avail || size <= 16 { break }
            let fixed = gaps + CGFloat(list.filter { $0.baseWidth < 10 }.count) * 9 + pad * 2
            size = max(16, floor(size * (avail - fixed) / max(1, w - fixed)))
        }
        entries = list
        var geo = DockGeometry()
        geo.size = size
        geo.magSize = max(size * ratio, size)
        geo.pad = max(6, (size * 0.14).rounded())
        geo.spacing = CGFloat(d.spacing) * size / icon
        geo.distance = DELayout.margin
        geo.align = .center
        let content = list.reduce(0) { $0 + $1.baseWidth } + geo.spacing * CGFloat(max(0, list.count - 1))
        geo.baseBarWidth = content + geo.pad * 2
        geo.baseLeft = ((width - geo.baseBarWidth) / 2).rounded()
        height = fixed ?? max(176, (DELayout.margin + geo.magSize + geo.pad + DELayout.labelRoom + DELayout.chrome).rounded())
        geo.panelSize = CGSize(width: width, height: height)
        g = geo
    }

    /// Width of the bar with the current magnification.
    func barWidth(_ bl: BarLayout) -> CGFloat {
        zip(entries, bl.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 }
            + g.spacing * CGFloat(max(0, entries.count - 1)) + g.pad * 2
    }
}

// MARK: - Stage (the replica)

private struct DEStage: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var running = RunningApps.shared
    @ObservedObject var badges = BadgeMonitor.shared
    @ObservedObject var hover = DEHover.shared
    @ObservedObject var model = DEModel.shared

    var body: some View {
        let d = store.dock(dockID)
        let profile = store.profile(forDock: dockID)
        let h = DELayout(dock: d, profile: profile, running: running.apps, width: hover.stageWidth).height
        GeometryReader { geo in
            stage(DELayout(dock: d, profile: profile, running: running.apps, width: geo.size.width, height: h))
                .onAppear { hover.measured(geo.size.width) }
                .onChange(of: geo.size.width) { _, w in hover.measured(w) }
        }
        .frame(height: h)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func stage(_ L: DELayout) -> some View {
        let bl = computeLayout(entries: L.entries, g: L.g, mag: hover.mag)
        return ZStack(alignment: L.top ? .topLeading : .bottomLeading) {
            Wallpaper()
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.white.opacity(0.32)).frame(height: 12)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.select(nil) }
            bar(L, bl)
                .offset(x: bl.left, y: L.top ? DELayout.margin : -DELayout.margin)
        }
        .frame(width: L.width, height: L.height)
        .overlay(alignment: L.top ? .bottom : .top) { chrome(L) }
        .onContinuousHover(coordinateSpace: .local) { phase in hoverChanged(phase, L, bl) }
        .onDrop(of: [.fileURL, .text], delegate: DEDropDelegate(dockID: dockID, target: nil))
    }

    private func bar(_ L: DELayout, _ bl: BarLayout) -> some View {
        let g = L.g
        let theme = L.dock.theme
        return HStack(alignment: L.top ? .top : .bottom, spacing: g.spacing) {
            ForEach(Array(L.entries.enumerated()), id: \.element.id) { i, e in
                tile(e, scale: i < bl.scales.count ? bl.scales[i] : 1, hovered: bl.hoveredIndex == i, L)
                    .zIndex(bl.hoveredIndex == i ? 1 : 0)
            }
        }
        .padding(.horizontal, g.pad)
        .padding(L.top ? .top : .bottom, g.pad)
        .frame(height: g.magSize + g.pad, alignment: L.top ? .top : .bottom)
        .background(alignment: L.top ? .top : .bottom) {
            ThemedBackground(theme: theme, radius: min(g.barHeight * theme.cornerRadius, g.barHeight / 2), withinWindow: true)
                .frame(height: g.barHeight)
        }
        .themeScheme(theme)
        .tint(theme.accent.color)
    }

    private func tile(_ e: DockEntry, scale: CGFloat, hovered: Bool, _ L: DELayout) -> some View {
        var path: String?
        var app: NSRunningApplication?
        var selected = false
        var insertAfter: Bool?
        switch e.kind {
        case .pinned(let item):
            if item.kind == .app { path = item.path; app = running.app(forPath: item.path ?? "") }
            selected = model.selection == .item(item.id)
            if let ins = model.insertion, ins.target == item.id { insertAfter = ins.after }
        case .running(let a):
            path = a.bundleURL?.path
            app = a
            selected = model.selection == .running(a.processIdentifier)
        default:
            break
        }
        let badge = store.settings.showBadges ? path.flatMap { badges.badge(forPath: $0) } : nil
        return DETile(entry: e, scale: scale, hovered: hovered && model.dragging == nil, g: L.g, theme: L.dock.theme,
                      top: L.top, badge: badge, app: app, selected: selected, insertAfter: insertAfter, dockID: dockID)
    }

    private func chrome(_ L: DELayout) -> some View {
        let d = L.dock
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(d.name).font(.system(size: 12, weight: .semibold))
                Text(d.edge.title).font(.system(size: 11)).opacity(0.75)
                if !d.enabled {
                    Text("Off").font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.25)))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(0.3)))
            Spacer()
            DETrashTarget()
        }
        .padding(.horizontal, 12)
        .padding(L.top ? .bottom : .top, L.top ? 12 : 20)
    }

    private func hoverChanged(_ phase: HoverPhase, _ L: DELayout, _ bl: BarLayout) {
        guard model.dragging == nil else { hover.flatten(); return }
        let leave = {
            if self.hover.mag.inBand || self.hover.mag.amount > 0 {
                withAnimation(.easeOut(duration: 0.2)) { self.hover.mag = MagState(x: self.hover.mag.x, amount: 0, inBand: false) }
            }
        }
        guard case .active(let p) = phase else { leave(); return }
        let g = L.g
        let grow = (g.magSize - g.size) * hover.mag.amount
        let depth = g.barHeight + grow + 4
        let edgeY = L.top ? DELayout.margin : L.height - DELayout.margin
        let inY = L.top ? (p.y >= edgeY - 6 && p.y <= edgeY + depth) : (p.y <= edgeY + 6 && p.y >= edgeY - depth)
        let inX = p.x >= bl.left - 12 && p.x <= bl.left + L.barWidth(bl) + 12
        guard inX && inY else { leave(); return }
        let x = (p.x * 2).rounded() / 2
        if hover.mag.inBand {
            var m = hover.mag
            m.x = x
            m.amount = 1
            if m != hover.mag { hover.mag = m }
        } else {
            withAnimation(.easeOut(duration: 0.16)) { hover.mag = MagState(x: x, amount: 1, inBand: true) }
        }
    }
}

/// One entry of the replica: looks like the real tile but clicks select instead of open.
private struct DETile: View {
    let entry: DockEntry
    let scale: CGFloat
    let hovered: Bool
    let g: DockGeometry
    let theme: Theme
    let top: Bool
    let badge: String?
    let app: NSRunningApplication?
    let selected: Bool
    let insertAfter: Bool?
    let dockID: UUID

    private var item: DockItem? { entry.pinnedItem }
    private var edge: DockEdge { top ? .top : .bottom }

    var body: some View {
        content
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: max(6, g.size * 0.24), style: .continuous)
                        .fill(theme.accent.color.opacity(0.28))
                        .padding(-4)
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: max(6, g.size * 0.24), style: .continuous)
                        .strokeBorder(theme.accent.color, lineWidth: 2.5)
                        .padding(-4)
                        .shadow(color: theme.accent.color.opacity(0.6), radius: 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: insertAfter == true ? .trailing : .leading) {
                if let after = insertAfter {
                    Capsule().fill(theme.accent.color)
                        .frame(width: 3, height: g.size * 0.95)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .offset(x: (after ? 1 : -1) * (g.spacing / 2 + 1.5))
                        .allowsHitTesting(false)
                }
            }
            .hoverLabel(label, show: hovered && !label.isEmpty, edge: edge)
            .contentShape(Rectangle())
            .onTapGesture(perform: tap)
            .modifier(DEDragDrop(item: item, dockID: dockID, width: entry.baseWidth))
            .help(item.map { $0.kind == .separator ? "Separator" : label } ?? "")
    }

    @ViewBuilder private var content: some View {
        let sz = g.size * scale
        switch entry.kind {
        case .pinned(let item):
            switch item.kind {
            case .app, .folder:
                icon(item.path ?? "", style: item.iconStyle, size: sz)
            case .widget:
                WidgetContent(item: item, size: g.size, scale: scale, theme: theme, interactive: false)
                    .overlay(Rectangle().fill(Color.black.opacity(0.001)))
            case .separator:
                DividerTile(g: g)
            }
        case .running(let a):
            icon(a.bundleURL?.path ?? "", style: IconStyle(), size: sz)
        case .divider:
            DividerTile(g: g)
        case .addButton:
            Image(systemName: "plus")
                .font(.system(size: g.size * 0.22, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: g.size * 0.5, height: g.size * 0.5)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .frame(width: g.size * 0.62, height: g.size)
        case .grip:
            let dot = max(2.5, g.size * 0.055)
            VStack(spacing: dot) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: dot) {
                        Circle().frame(width: dot, height: dot)
                        Circle().frame(width: dot, height: dot)
                    }
                }
            }
            .foregroundStyle(Color.primary.opacity(0.3))
            .frame(width: max(12, g.size * 0.26), height: g.size)
        }
    }

    private func icon(_ path: String, style: IconStyle, size sz: CGFloat) -> some View {
        Image(nsImage: IconCache.icon(forPath: path))
            .resizable()
            .interpolation(.high)
            .frame(width: sz, height: sz)
            .themedIcon(theme, style: style)
            .iconReflection(theme.iconReflection, side: edge.side, length: g.pad)
            .overlay(alignment: .topTrailing) {
                if let badge { BadgeView(text: badge, size: sz) }
            }
            .runningDot(app != nil, g: g, edge: edge, theme: theme)
    }

    private var label: String {
        switch entry.kind {
        case .pinned(let item):
            switch item.kind {
            case .app, .folder:
                if let l = item.config?["label"], !l.isEmpty { return l }
                return app?.localizedName ?? item.displayName
            case .widget: return item.widget?.title ?? "Widget"
            case .separator: return ""
            }
        case .running(let a):
            return a.localizedName ?? ""
        case .addButton:
            return "Add Widget or App"
        default:
            return ""
        }
    }

    private func tap() {
        let m = DEModel.shared
        switch entry.kind {
        case .pinned(let item): m.select(m.selection == .item(item.id) ? nil : .item(item.id))
        case .running(let a): m.select(.running(a.processIdentifier))
        default: m.select(nil)
        }
    }
}

/// An item tint as the real dock is expected to draw it: the icon in shades of one colour.
private struct DETint: ViewModifier {
    let color: Color?
    func body(content: Content) -> some View {
        if let color {
            content.saturation(0).brightness(0.08).colorMultiply(color)
        } else {
            content
        }
    }
}

/// Dock items can be dragged (to reorder, or onto the trash target) and take drops.
private struct DEDragDrop: ViewModifier {
    let item: DockItem?
    let dockID: UUID
    let width: CGFloat

    func body(content: Content) -> some View {
        if let item {
            content
                .onDrag {
                    DEModel.shared.beginDrag(.item(item.id))
                    // Plain item id, like the real dock: dropping it on another dock moves it there.
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .onDrop(of: [.fileURL, .text], delegate: DEDropDelegate(dockID: dockID, target: item, width: width))
        } else {
            content
        }
    }
}

private struct DEDropDelegate: DropDelegate {
    let dockID: UUID
    /// The item dropped on (nil: the stage, which adds at the end).
    let target: DockItem?
    var width: CGFloat = 0

    private var model: DEModel { DEModel.shared }

    private func spot(_ info: DropInfo) -> DEInsertion? {
        target.map { DEInsertion(target: $0.id, after: info.location.x > width / 2) }
    }

    func validateDrop(info: DropInfo) -> Bool {
        model.dragging != nil || info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        // Live reorder, like the real dock: the dragged item takes the hovered item's place.
        if case .item(let id) = model.dragging, let t = target, id != t.id {
            withAnimation(.spring(duration: 0.25)) { Store.shared.move(id, onto: t.id) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if model.dragging?.isItem == true { return DropProposal(operation: .move) }
        let s = spot(info)
        if model.insertion != s { model.insertion = s }
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        if let t = target, model.insertion?.target == t.id { model.insertion = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let s = spot(info)
        let dragging = model.dragging
        model.endDrag()
        switch dragging {
        case .item:
            return true
        case .widget(let w):
            model.insert(.widget(w), into: dockID, at: s)
            return true
        case .separator:
            model.insert(.separator, into: dockID, at: s)
            return true
        case nil:
            // Apps and folders from Finder.
            let providers = info.itemProviders(for: [.fileURL])
            guard !providers.isEmpty else { return false }
            var before = target?.id
            if let s, s.after {
                let items = Store.shared.profile(forDock: dockID).items
                before = items.firstIndex { $0.id == s.target }.flatMap { $0 + 1 < items.count ? items[$0 + 1].id : nil }
            }
            let dock = dockID
            loadURLs(providers) { urls in
                withAnimation(.spring(duration: 0.3)) { Store.shared.addPaths(urls, toDock: dock, before: before) }
            }
            return true
        }
    }
}

private struct DETrashDrop: DropDelegate {
    func validateDrop(info: DropInfo) -> Bool { DEModel.shared.dragging?.isItem == true }
    func dropEntered(info: DropInfo) { DEModel.shared.trashHot = true }
    func dropExited(info: DropInfo) { DEModel.shared.trashHot = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        let m = DEModel.shared
        let dragging = m.dragging
        m.endDrag()
        guard case .item(let id) = dragging else { return false }
        m.remove(id)
        return true
    }
}

private struct DETrashTarget: View {
    @ObservedObject var model = DEModel.shared

    var body: some View {
        let armed = model.dragging?.isItem == true
        let hot = armed && model.trashHot
        HStack(spacing: 6) {
            Image(systemName: hot ? "trash.fill" : "trash").font(.system(size: 11, weight: .semibold))
            Text(armed ? "Drop to Remove" : "Drag Here to Remove").font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.white.opacity(armed ? 1 : 0.8))
        .padding(.horizontal, 11).padding(.vertical, 5)
        .background(Capsule().fill(hot ? Color.red : (armed ? Color.red.opacity(0.6) : Color.black.opacity(0.25))))
        .overlay(Capsule().strokeBorder(Color.white.opacity(armed ? 0.75 : 0.3),
                                        style: StrokeStyle(lineWidth: 1, dash: armed ? [] : [3, 2])))
        .scaleEffect(hot ? 1.08 : 1)
        .animation(.spring(duration: 0.2), value: hot)
        .animation(.easeOut(duration: 0.15), value: armed)
        .contentShape(Capsule())
        .onDrop(of: [.text], delegate: DETrashDrop())
        .help("Drag an item here to remove it from the Dock")
    }
}

private struct DEHints: View {
    var body: some View {
        HStack(spacing: 14) {
            hint("hand.point.up.left", "Drag to reorder")
            hint("cursorarrow.click", "Click to select")
            hint("delete.left", "Delete removes")
            hint("plus.rectangle.on.rectangle", "Drag widgets in from below")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private func hint(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10))
            Text(text).font(.caption)
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

// MARK: - Profile bar

private struct DEProfileBar: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared

    var body: some View {
        let profile = store.profile(forDock: dockID)
        let shared = store.config.docks.filter { $0.id != dockID && store.profile(forDock: $0.id).id == profile.id }.map(\.name)
        HStack(spacing: 8) {
            Image(systemName: "square.grid.2x2").font(.system(size: 12)).foregroundStyle(.secondary)
            Text("Profile").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { store.profile(forDock: dockID).id },
                                          set: { v in withAnimation(.spring(duration: 0.3)) { store.setProfile(v, forDock: dockID) } })) {
                ForEach(store.config.profiles) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 170)
            Menu {
                Button("New Profile") {
                    store.addProfile(name: "Profile \(store.config.profiles.count + 1)", showIn: dockID)
                    DEModel.shared.select(nil)
                }
                Button("Duplicate Profile") {
                    store.duplicateProfile(forDock: dockID)
                    DEModel.shared.select(nil)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(store.config.profiles.count >= 9)
            .help("New or duplicate Profile")
            Spacer(minLength: 8)
            Text(shared.isEmpty ? "\(profile.items.count) items" : "Also shown in " + shared.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

// MARK: - Inspector

private struct DEInspector: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var model = DEModel.shared
    @ObservedObject var running = RunningApps.shared

    var body: some View {
        let items = store.profile(forDock: dockID).items
        switch model.selection {
        case .item(let id):
            if let item = items.first(where: { $0.id == id }) { itemCard(item) } else { placeholder }
        case .running(let pid):
            if let app = running.apps.first(where: { $0.processIdentifier == pid }) { runningCard(app) } else { placeholder }
        case nil:
            placeholder
        }
    }

    private var placeholder: some View {
        HStack(spacing: 12) {
            Image(systemName: "cursorarrow.click.2")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            VStack(alignment: .leading, spacing: 2) {
                Text("No item selected").font(.system(size: 13, weight: .semibold))
                Text("Click an item in the Dock above to change its label or icon tint, or to remove it")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.13), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    @ViewBuilder private func itemCard(_ item: DockItem) -> some View {
        let label = item.config?["label"] ?? ""
        Card(title: item.kind == .widget ? "Selected Widget" : "Selected Item") {
            header(item: item, title: label.isEmpty ? item.displayName : label, subtitle: subtitle(item))
            switch item.kind {
            case .app, .folder:
                Row(title: "Label", subtitle: "Shown when you point at the icon. Leave empty to use the name") {
                    TextField(item.displayName, text: Binding(
                        get: { store.profile(forDock: dockID).items.first { $0.id == item.id }?.config?["label"] ?? "" },
                        set: { deSetConfig(item.id, "label", String($0.prefix(40))) }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }
                Row(title: "Icon tint", subtitle: item.config?["tint"] == nil ? "Original colors" : "Shades of one color") {
                    DETintPicker(itemID: item.id, hex: item.config?["tint"], accent: store.dock(dockID).theme.accent.color)
                }
                SliderRow(title: "Saturation", value: itemColorBinding(item.id, "saturation", neutral: 1, range: 0...2),
                          range: 0...2, step: 0.05, format: saturationText, subtitle: "This icon only, on top of the theme")
                SliderRow(title: "Brightness", value: itemColorBinding(item.id, "brightness", neutral: 0, range: -0.5...0.5),
                          range: -0.5...0.5, step: 0.02, format: brightnessText)
                footer {
                    Button { reveal(item.path) } label: { Label("Show in Finder", systemImage: "folder") }
                    Spacer()
                    Button(role: .destructive) { model.remove(item.id) } label: { Label("Remove from Dock", systemImage: "minus.circle") }
                }
            case .widget:
                if item.widget == .trash {
                    SliderRow(title: "Saturation", value: itemColorBinding(item.id, "saturation", neutral: 1, range: 0...2),
                              range: 0...2, step: 0.05, format: saturationText, subtitle: "This icon only, on top of the theme")
                    SliderRow(title: "Brightness", value: itemColorBinding(item.id, "brightness", neutral: 0, range: -0.5...0.5),
                              range: -0.5...0.5, step: 0.02, format: brightnessText)
                }
                footer {
                    Text("Drag the widget in the Dock to move it")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) { model.remove(item.id) } label: { Label("Remove from Dock", systemImage: "minus.circle") }
                }
            case .separator:
                footer {
                    Text("Separators group items in the Dock")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) { model.remove(item.id) } label: { Label("Remove", systemImage: "minus.circle") }
                }
            }
        }
    }

    private func runningCard(_ app: NSRunningApplication) -> some View {
        let path = app.bundleURL?.path ?? ""
        return Card(title: "Selected App") {
            HStack(spacing: 12) {
                Image(nsImage: IconCache.icon(forPath: path)).resizable().interpolation(.high).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.localizedName ?? "App").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text("Running, not kept in the Dock").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                closeButton
            }
            .padding(.vertical, 12)
            Divider().opacity(0.6)
            footer {
                Button {
                    let item = DockItem.app(path)
                    withAnimation(.spring(duration: 0.3)) { store.add(item, toDock: dockID) }
                    model.select(.item(item.id))
                } label: { Label("Keep in Dock", systemImage: "pin") }
                .disabled(path.isEmpty)
                Button { reveal(path) } label: { Label("Show in Finder", systemImage: "folder") }
                Spacer()
            }
        }
    }

    private func header(item: DockItem, title: String, subtitle: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                DEItemIcon(item: item, size: 36, accent: store.dock(dockID).theme.accent.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                closeButton
            }
            .padding(.vertical, 12)
            Divider().opacity(0.6)
        }
    }

    private var closeButton: some View {
        Button { model.select(nil) } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .help("Deselect (Esc)")
    }

    private func footer<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) { content() }.padding(.vertical, 11)
    }

    private func subtitle(_ item: DockItem) -> String {
        switch item.kind {
        case .app, .folder:
            let path = ((item.path ?? "") as NSString).abbreviatingWithTildeInPath
            let kind = item.kind == .folder ? "Folder" : "App"
            let on = item.kind == .app && running.app(forPath: item.path ?? "") != nil
            return "\(kind) · \(path)" + (on ? " · Running" : "")
        case .widget:
            return "Widget · " + (item.widget?.category ?? "")
        case .separator:
            return "Separator"
        }
    }

    private func reveal(_ path: String?) {
        guard let path, !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

private struct DEItemIcon: View {
    let item: DockItem
    let size: CGFloat
    let accent: Color

    var body: some View {
        switch item.kind {
        case .app, .folder:
            Image(nsImage: IconCache.icon(forPath: item.path ?? ""))
                .resizable().interpolation(.high)
                .frame(width: size, height: size)
                .modifier(DETint(color: deColor(item.config?["tint"])))
        case .widget:
            Image(systemName: item.widget?.symbol ?? "square")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(deCategoryColor(item.widget?.category ?? "").gradient))
        case .separator:
            Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 2, height: size * 0.7)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }
}

struct DETintPicker: View {
    let itemID: UUID
    let hex: String?
    let accent: Color
    static let presets = ["#FF453A", "#FF9F0A", "#FFD60A", "#32D74B", "#64D2FF", "#0A84FF", "#BF5AF2", "#FF375F", "#8E8E93"]

    var body: some View {
        HStack(spacing: 5) {
            swatch(selected: hex == nil, help: "None") {
                Circle().fill(Color.primary.opacity(0.06))
                    .overlay(Rectangle().fill(Color.red.opacity(0.85)).frame(width: 1.5).rotationEffect(.degrees(45)))
                    .clipShape(Circle())
            } action: { deSetConfig(itemID, "tint", nil) }
            ForEach(DETintPicker.presets, id: \.self) { h in
                swatch(selected: hex?.uppercased() == h, help: h) {
                    Circle().fill(deColor(h) ?? .gray)
                } action: { deSetConfig(itemID, "tint", h) }
            }
            ColorPicker("", selection: Binding(get: { deColor(hex) ?? accent },
                                               set: { deSetConfig(itemID, "tint", deHex($0)) }),
                        supportsOpacity: false)
                .labelsHidden()
                .help("Custom color")
        }
    }

    private func swatch<S: View>(selected: Bool, help: String, @ViewBuilder _ fill: () -> S, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            fill()
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                .padding(2.5)
                .overlay(Circle().strokeBorder(selected ? Color.primary.opacity(0.8) : Color.clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Palette

private struct DEPalette: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var model = DEModel.shared

    var body: some View {
        let inDock = Set(store.profile(forDock: dockID).items.compactMap(\.widget))
        let cat = DEModel.categories.contains(model.category) ? model.category : (DEModel.categories.first ?? "")
        let accent = store.dock(dockID).theme.accent.color
        Card(title: "Add to Dock") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(DEModel.categories, id: \.self) { c in
                        let on = c == cat
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) { model.category = c }
                        } label: {
                            Text(c)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .background(Capsule().fill(on ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), spacing: 8)], spacing: 8) {
                    ForEach(WidgetKind.allCases.filter { $0.category == cat }) { w in
                        DEPaletteChip(symbol: w.symbol, title: w.title, color: deCategoryColor(cat), added: inDock.contains(w))
                            .onTapGesture { model.insert(.widget(w), into: dockID, at: nil) }
                            .onDrag {
                                DEModel.shared.beginDrag(.widget(w))
                                return NSItemProvider(object: ("dockdock-widget:" + w.rawValue) as NSString)
                            }
                            .help("Drag \(w.title) into the Dock, or click to add it at the end")
                    }
                }
                Divider().opacity(0.6)
                HStack(spacing: 8) {
                    DEPaletteChip(symbol: "line.diagonal", title: "Separator", color: .gray, added: false)
                        .frame(width: 126)
                        .onTapGesture { model.insert(.separator, into: dockID, at: nil) }
                        .onDrag {
                            DEModel.shared.beginDrag(.separator)
                            return NSItemProvider(object: "dockdock-separator" as NSString)
                        }
                        .help("Drag a separator into the Dock, or click to add it at the end")
                    Button { AppDelegate.shared.pickAndAdd(dock: dockID) } label: {
                        Label("Add App or Folder…", systemImage: "app.badge.plus")
                    }
                    Spacer(minLength: 8)
                    Text("Drag into the Dock or click to add")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 12)
        }
    }
}

private struct DEPaletteChip: View {
    let symbol: String
    let title: String
    let color: Color
    let added: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 0)
            if added {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .help("Already in this Dock")
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Quick dock controls

private struct DEControls: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared

    var body: some View {
        let d = store.dock(dockID)
        var themes = Theme.presets + store.settings.customThemes
        if !themes.contains(where: { $0.id == d.theme.id }) { themes.insert(d.theme, at: 0) }
        return Card(title: "Dock") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Theme")
                    Spacer()
                    Text(d.theme.name).font(.caption).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 10) {
                    ForEach(themes) { t in
                        DEThemeSwatch(theme: t, selected: t.id == d.theme.id)
                            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { store.updateDock(dockID) { $0.theme = t } } }
                            .help("Use \(t.name)")
                    }
                }
            }
            .padding(.vertical, 12)
            Divider().opacity(0.6)
            SliderRow(title: "Icon size", value: Binding(
                get: { store.dock(dockID).iconSize },
                set: { v in store.updateDock(dockID) { $0.iconSize = v; $0.magnifiedSize = max($0.magnifiedSize, v) } }),
                range: 28...96, format: { "\(Int($0)) pt" })
            Row(title: "Magnification") {
                Toggle("", isOn: bind(\.magnification)).labelsHidden().toggleStyle(.switch)
            }
            if d.magnification {
                SliderRow(title: "Magnified size", value: bind(\.magnifiedSize), range: max(32, d.iconSize)...160,
                          format: { "\(Int($0)) pt" })
            }
            Row(title: "Position", last: true) {
                Picker("", selection: bind(\.edge)) {
                    ForEach(DockEdge.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: CGFloat(DockEdge.allCases.count) * 80)
            }
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<DockConfig, T>) -> Binding<T> {
        Binding(get: { store.dock(dockID)[keyPath: kp] },
                set: { v in withAnimation(.easeOut(duration: 0.2)) { store.updateDock(dockID) { $0[keyPath: kp] = v } } })
    }
}

private struct DEThemeSwatch: View {
    let theme: Theme
    let selected: Bool

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Wallpaper()
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(i == 1 ? theme.accent.color : Color.primary.opacity(0.55))
                            .frame(width: 8, height: 8)
                    }
                }
                .padding(.horizontal, 6)
                .frame(height: 15)
                .background(ThemedBackground(theme: theme, radius: 15 * min(0.5, max(0.2, theme.cornerRadius)), withinWindow: true))
                .themeScheme(theme)
            }
            .frame(height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? theme.accent.color : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white, theme.accent.color)
                        .padding(3)
                }
            }
            Text(theme.name)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Helpers

/// Reports the window the editor is in (an empty, zero-sized AppKit view).
private struct DEWindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> DEWindowView {
        let v = DEWindowView()
        v.onWindow = onWindow
        return v
    }
    func updateNSView(_ v: DEWindowView, context: Context) { v.onWindow = onWindow }
}

private final class DEWindowView: NSView {
    var onWindow: (NSWindow?) -> Void = { _ in }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindow(window)
    }
}

/// Sets (or, when empty, removes) one of an item's config keys.
func deSetConfig(_ id: UUID, _ key: String, _ value: String?) {
    Store.shared.updateItem(id) { it in
        var c = it.config ?? [:]
        if let value, !value.isEmpty { c[key] = value } else { c[key] = nil }
        it.config = c.isEmpty ? nil : c
    }
}

/// "#RRGGBB" → Color.
func deColor(_ hex: String?) -> Color? {
    guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
    return RGBA(hex: v).color
}

/// Color → "#RRGGBB".
func deHex(_ c: Color) -> String {
    let ns = NSColor(c).usingColorSpace(.sRGB) ?? .gray
    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", byte(ns.redComponent), byte(ns.greenComponent), byte(ns.blueComponent))
}

private func deCategoryColor(_ category: String) -> Color {
    switch category {
    case "Work & AI": return .indigo
    case "Time & Calendar": return .orange
    case "Productivity": return .green
    case "Controls": return .pink
    case "Mac": return .blue
    case "Files & Content": return .teal
    default: return .gray
    }
}
