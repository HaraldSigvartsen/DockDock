import AppKit
import SwiftUI

// The live dock at the top of the Layout and Theme pages. It stays pinned while the page scrolls (unless the person
// un-pins it), shows the dock with its real size, spacing, edge and theme, magnifies under the pointer, lets you drag
// an icon to a new place and click one to edit it in a one-line inspector.

// MARK: - Logic

/// The arithmetic of the preview that needs no view: where a dragged icon lands, which neighbours step aside, and
/// when the pinned header shows its divider.
enum PreviewLogic {
    /// The slot under `x` for items of the given lengths laid out from `start` with `spacing` between them. The
    /// borders between slots are halfway across each gap; outside the row it is the first or last slot.
    static func slotIndex(widths: [CGFloat], spacing: CGFloat, start: CGFloat, at x: CGFloat) -> Int {
        var edge = start
        for (i, w) in widths.enumerated() {
            if x < edge + w + spacing / 2 { return i }
            edge += w + spacing
        }
        return max(0, widths.count - 1)
    }

    /// How far item `i` steps aside while item `source` is dragged over slot `target`: -1 (towards the start),
    /// +1 (towards the end) or 0.
    static func shift(_ i: Int, from source: Int, to target: Int) -> Int {
        if source < target, i > source, i <= target { return -1 }
        if target < source, i >= target, i < source { return 1 }
        return 0
    }

    /// The closest of `pinned` (indexes of items that can be dropped on) to `slot`, nil with none.
    static func nearest(_ slot: Int, in pinned: [Int]) -> Int? {
        pinned.min { abs($0 - slot) < abs($1 - slot) }
    }

    /// The pinned header draws its divider and shadow only once the page has scrolled under it.
    static func headerDivider(scrollOffset: CGFloat) -> Bool { scrollOffset < -1 }

    /// Pages that show the pinned preview.
    static func hasPreview(_ page: SettingsPage) -> Bool { page == .layout || page == .theme }
}

// MARK: - State

/// Whether the preview is pinned; remembered between launches (not in tool runs).
final class PreviewPrefs: ObservableObject {
    static let shared = PreviewPrefs()
    private static let key = "settingsPreviewPinned"
    @Published var pinned: Bool {
        didSet { if !AppDelegate.isToolRun { UserDefaults.standard.set(pinned, forKey: Self.key) } }
    }
    init() {
        pinned = AppDelegate.isToolRun ? true : (UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true)
    }
}

/// The preview's pointer and sweep, per view.
final class PreviewUI: ObservableObject {
    @Published var hover: CGPoint?
    @Published var sweeping = true
    @Published var sweepStamp = 0
}

/// The preview's selection and the drag in progress.
final class PreviewModel: ObservableObject {
    static let shared = PreviewModel()
    @Published var selected: UUID?
    @Published var dragging: UUID?
    @Published var dragOffset: CGFloat = 0
    /// The entry slot the dragged icon is over.
    @Published var target: Int?
}

// MARK: - Live preview

/// A live miniature of one dock: its items, size, spacing, placement, theme, running indicators and hover effect,
/// laid out with the real geometry (`buildEntries`, `computeLayout`). It magnifies under the pointer, and plays the
/// effect briefly after a setting that changes it is touched.
struct DockLivePreview: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var running = RunningApps.shared
    @ObservedObject var model = PreviewModel.shared
    @ObservedObject var prefs = PreviewPrefs.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @StateObject private var ui = PreviewUI()

    static let height: CGFloat = 112

    /// What changes how the effect looks: touching any of it replays the sweep.
    private struct Look: Equatable {
        var edge: DockEdge, effect: HoverEffect
        var icon, magnified, spacing, wave, speed: Double
    }

    private func look(_ d: DockConfig) -> Look {
        Look(edge: d.edge, effect: d.effectiveHoverEffect, icon: d.iconSize, magnified: d.magnifiedSize,
             spacing: d.spacing, wave: d.waveWidth, speed: d.hoverSpeed)
    }

    var body: some View {
        let d = store.dock(dockID)
        // The pointer only sweeps for a moment after a change, and only while the window is in front.
        let paused = !ui.sweeping || d.effectiveHoverEffect == .none || reduceMotion || activeState == .inactive
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { tl in
            GeometryReader { box in
                scene(d, box: box.size, t: tl.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(Wallpaper())
        .clipShape(RoundedRectangle(cornerRadius: SK.radius, style: .continuous))
        .overlay(alignment: .topTrailing) { pinButton }
        .onChange(of: look(d)) { _, _ in
            ui.sweeping = true
            ui.sweepStamp += 1
        }
        .task(id: ui.sweepStamp) {
            guard !AppDelegate.isToolRun else { return }
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled { ui.sweeping = false }
        }
    }

    private var pinButton: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { prefs.pinned.toggle() } } label: {
            Image(systemName: prefs.pinned ? "pin.fill" : "pin")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(0.28)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(SK.s2)
        .help(prefs.pinned ? "Unpin the preview: it scrolls with the page" : "Pin the preview to the top of the page")
        .accessibilityLabel(prefs.pinned ? "Unpin preview" : "Pin preview")
    }

    private func scene(_ d: DockConfig, box: CGSize, t: Double) -> some View {
        var dd = d
        dd.showRunning = false
        dd.showAddButton = false
        let vertical = d.edge.isVertical
        let items = Array(store.profile(forDock: dockID).items.prefix(vertical ? 4 : 10))
        let profile = Profile(name: "", items: items.isEmpty ? [.app("/System/Library/CoreServices/Finder.app")] : items)
        let effect = d.effectiveHoverEffect
        let ratio = effect == .none ? 1 : max(1, CGFloat(d.magnifiedSize / max(1, d.iconSize)))
        // Fit along the bar and across it (with room for growth and labels), at the real size when it fits.
        let real = buildEntries(dock: dd, profile: profile, running: [], size: CGFloat(d.iconSize))
        let realCross = vertical ? max(CGFloat(d.iconSize), real.map(\.cross).max() ?? 0) : CGFloat(d.iconSize)
        let realLen = real.reduce(0) { $0 + $1.baseWidth } + CGFloat(d.spacing) * CGFloat(max(0, real.count - 1))
            + CGFloat(d.iconSize) * 0.28
        let mainRoom = (vertical ? box.height : box.width) - 28
        let crossRoom = (vertical ? box.width * 0.5 : box.height - 18) - CGFloat(d.distance)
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
        g.distance = d.edge == .floating ? 12 : max(2, CGFloat(d.distance) * k)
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

        let mag = magState(effect: effect, g: g, box: box, edge: d.edge, t: t)
        let L = computeLayout(entries: entries, g: g, mag: mag)
        let edge = d.edge
        let theme = d.theme
        let stack = vertical
            ? AnyLayout(VStackLayout(alignment: edge.side == .leading ? .leading : .trailing, spacing: g.spacing))
            : AnyLayout(HStackLayout(alignment: edge.side == .bottom ? .bottom : .top, spacing: g.spacing))
        let depth = g.crossSize + (g.magSize - g.size) + g.pad
        let drag = dragState(entries: entries, g: g)
        return ZStack(alignment: edge.panelAlignment) {
            Color.clear
            stack {
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    interactive(e, index: i, drag: drag, g: g, entries: entries) {
                        tile(e, g: g, scale: i < L.scales.count ? L.scales[i] : 1, lift: L.lift(i), theme: theme, edge: edge,
                             hovered: L.hoveredIndex == i && d.showLabels, style: d.indicatorStyle)
                            .padding(Edge.Set(edge.side), vertical ? max(0, (g.crossSize - (e.cross > 0 ? e.cross : g.size)) / 2) : 0)
                    }
                    .zIndex(L.hoveredIndex == i || drag?.source == i ? 1 : 0)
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
            if effect != .none, ui.hover == nil, ui.sweeping, drag == nil {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
                    .offset(edge.offset(main: mag.x - 4, away: g.distance + g.barThickness * 0.3))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: box.width, height: box.height)
        .coordinateSpace(name: "dockPreview")
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): ui.hover = p
            case .ended: ui.hover = nil
            }
        }
        .onTapGesture { model.selected = nil }
        .themeScheme(theme)
    }

    /// The pointer: the real one while it is over the preview, the sweep while a change plays, otherwise at rest.
    private func magState(effect: HoverEffect, g: DockGeometry, box: CGSize, edge: DockEdge, t: Double) -> MagState {
        if model.dragging != nil { return MagState(x: g.baseStart + g.baseLength / 2, amount: 0, inBand: false) }
        if let h = ui.hover {
            let across: CGFloat
            switch edge.side {
            case .bottom: across = box.height - h.y
            case .top: across = h.y
            case .leading: across = h.x
            case .trailing: across = box.width - h.x
            }
            let reach = g.distance + g.barThickness + (g.magSize - g.size) + 6
            return MagState(x: g.vertical ? h.y : h.x, amount: effect == .none ? 0 : 1, inBand: across <= reach)
        }
        if ui.sweeping, effect != .none, !reduceMotion, activeState != .inactive {
            // The pointer sweeps along the middle 80 % of the bar.
            return MagState(x: g.baseStart + g.baseLength * (0.5 + 0.4 * sin(t * 0.9)), amount: 1, inBand: true)
        }
        return MagState(x: g.baseStart + g.baseLength / 2, amount: 0, inBand: false)
    }

    // MARK: Dragging

    private struct DragInfo {
        var source: Int
        var target: Int
        /// How far a neighbour steps aside: the dragged item's length and one gap.
        var stride: CGFloat
    }

    /// The drag in progress as slots of `entries`, nil when there is none.
    private func dragState(entries: [DockEntry], g: DockGeometry) -> DragInfo? {
        guard let id = model.dragging, let source = entries.firstIndex(where: { $0.pinnedItem?.id == id }),
              let target = model.target else { return nil }
        return DragInfo(source: source, target: min(max(0, target), max(0, entries.count - 1)),
                        stride: entries[source].baseWidth + g.spacing)
    }

    /// Wraps a tile so a click selects it and a drag moves it; the neighbours step aside while it is dragged.
    @ViewBuilder
    private func interactive<V: View>(_ e: DockEntry, index i: Int, drag: DragInfo?, g: DockGeometry, entries: [DockEntry],
                                      @ViewBuilder _ tile: () -> V) -> some View {
        if let item = e.pinnedItem {
            let isSource = drag?.source == i
            let step = drag.map { CGFloat(PreviewLogic.shift(i, from: $0.source, to: $0.target)) * $0.stride } ?? 0
            let along = isSource ? model.dragOffset : step
            tile()
                .overlay {
                    if model.selected == item.id {
                        RoundedRectangle(cornerRadius: g.size * 0.24, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .padding(-3)
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(isSource ? 1.08 : 1)
                .offset(x: g.vertical ? 0 : along, y: g.vertical ? along : 0)
                .animation(isSource ? nil : .easeOut(duration: 0.12), value: along)
                .contentShape(Rectangle())
                .onTapGesture { model.selected = model.selected == item.id ? nil : item.id }
                .gesture(dragGesture(item: item, g: g, entries: entries))
                .help(item.customLabel ?? item.displayName)
        } else {
            tile()
        }
    }

    private func dragGesture(item: DockItem, g: DockGeometry, entries: [DockEntry]) -> some Gesture {
        let widths = entries.map(\.baseWidth)
        let pinned = entries.indices.filter { entries[$0].pinnedItem != nil }
        return DragGesture(minimumDistance: 5, coordinateSpace: .named("dockPreview"))
            .onChanged { v in
                if model.dragging != item.id { model.dragging = item.id; model.selected = item.id }
                model.dragOffset = g.vertical ? v.translation.height : v.translation.width
                let x = g.vertical ? v.location.y : v.location.x
                let slot = PreviewLogic.slotIndex(widths: widths, spacing: g.spacing, start: g.baseStart + g.pad, at: x)
                model.target = PreviewLogic.nearest(slot, in: pinned)
            }
            .onEnded { _ in
                defer { model.dragging = nil; model.target = nil; model.dragOffset = 0 }
                guard let slot = model.target, let to = entries[slot].pinnedItem, to.id != item.id else { return }
                withAnimation(.spring(duration: 0.3)) { store.move(item.id, onto: to.id) }
            }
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

// MARK: - Item inspector

/// One line under the preview for the clicked icon: its label, its tint and a way to take it out of the Dock.
struct PreviewInspector: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var model = PreviewModel.shared

    var body: some View {
        let items = store.profile(forDock: dockID).items
        if let id = model.selected, let item = items.first(where: { $0.id == id }) {
            HStack(spacing: SK.s3) {
                ItemGlyph(item: item, size: 24, theme: store.dock(dockID).theme)
                    .frame(width: 24, height: 24)
                Text(item.customLabel ?? item.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    .frame(maxWidth: 140, alignment: .leading)
                Spacer(minLength: SK.s2)
                if item.kind == .app || item.kind == .folder {
                    TextField("Label", text: Binding(get: { item.config?["label"] ?? "" },
                                                     set: { deSetConfig(item.id, "label", String($0.prefix(40))) }))
                        .textFieldStyle(.roundedBorder).frame(width: 130)
                        .help("Shown when you point at the icon. Leave empty to use the name.")
                    DETintPicker(itemID: item.id, hex: item.config?["tint"], accent: store.dock(dockID).theme.accent.color)
                }
                Button(role: .destructive) {
                    model.selected = nil
                    withAnimation(.spring(duration: 0.3)) { store.remove(item.id) }
                } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .help("Remove from the Dock")
                    .accessibilityLabel("Remove from the Dock")
                Button { model.selected = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .help("Deselect")
                    .accessibilityLabel("Deselect")
            }
            .padding(.horizontal, SK.s3).padding(.vertical, SK.s2)
            .background(RoundedRectangle(cornerRadius: SK.radius, style: .continuous).fill(Color.primary.opacity(0.04)))
            .transition(.opacity)
        }
    }
}

// MARK: - Presets

/// Icon size and spacing in one go, each preset drawn as the real dock at a fixed scale.
struct PresetSwatches: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared

    static let options: [(title: String, preset: DockSizePreset)] =
        [("Compact", .small), ("Comfortable", .medium), ("Spacious", .large), ("Huge", .huge)]

    var body: some View {
        let d = store.dock(dockID)
        let current = DockSizePreset.matching(d)
        HStack(spacing: SK.s3) {
            ForEach(Self.options, id: \.preset) { o in
                let on = o.preset == current
                Button { withAnimation(.easeOut(duration: 0.2)) { store.updateDock(dockID) { $0.apply(o.preset) } } } label: {
                    VStack(spacing: SK.s2) {
                        ZStack {
                            Wallpaper()
                            swatch(o.preset, dock: d)
                        }
                        .frame(height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(o.title).font(.system(size: 12, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.primary : Color.secondary)
                    }
                    .padding(SK.s1 + 2)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(o.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, SK.s3)
    }

    /// The first items of the dock at 0.34 of the preset's icon size and spacing, in the dock's theme.
    private func swatch(_ p: DockSizePreset, dock d: DockConfig) -> some View {
        let v = p.values ?? (icon: d.iconSize, magnified: d.magnifiedSize, spacing: d.spacing)
        let k = 0.34
        let items = Array(store.profile(forDock: dockID).items.filter { $0.kind != .separator }.prefix(4))
        let icon = (v.icon * k).rounded(), gap = (v.spacing * k).rounded(), pad = max(3, (icon * 0.14).rounded())
        return HStack(spacing: gap) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                ItemGlyph(item: item, size: icon, theme: d.theme)
            }
        }
        .padding(pad)
        .background(ThemedBackground(theme: d.theme, radius: min(icon * d.theme.cornerRadius, (icon + pad * 2) / 2),
                                     withinWindow: true, vertical: false))
        .themeScheme(d.theme)
    }
}
