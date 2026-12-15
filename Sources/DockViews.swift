import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Axis model

/// How a dock's edge maps onto the screen. Every dock lays its items out along a *main axis* (left-to-right, or
/// top-to-bottom for left/right docks) and grows, lifts, labels and opens popovers *away* from its screen edge.
extension DockEdge {
    /// The screen side the bar hugs. Floating docks are laid out like bottom docks.
    var side: Edge {
        switch self {
        case .bottom, .floating: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }
    /// The side facing into the screen: icons magnify and lift towards it, labels and popovers open there.
    var away: Edge {
        switch side {
        case .bottom: return .top
        case .top: return .bottom
        case .leading: return .trailing
        case .trailing: return .leading
        }
    }
    /// An offset of `d` points away from the screen edge (negative = towards it).
    func awayOffset(_ d: CGFloat) -> CGSize {
        switch side {
        case .bottom: return CGSize(width: 0, height: -d)
        case .top: return CGSize(width: 0, height: d)
        case .leading: return CGSize(width: d, height: 0)
        case .trailing: return CGSize(width: -d, height: 0)
        }
    }
    /// Panel offset for a point `main` along the bar and `away` points out from the screen edge, for views placed
    /// in a ZStack aligned with `panelAlignment`.
    func offset(main: CGFloat, away d: CGFloat) -> CGSize {
        let a = awayOffset(d)
        return isVertical ? CGSize(width: a.width, height: main) : CGSize(width: main, height: a.height)
    }
    /// The panel corner main-axis positions are measured from, on the screen-edge side.
    var panelAlignment: Alignment {
        switch self {
        case .bottom, .floating: return .bottomLeading
        case .top, .left: return .topLeading
        case .right: return .topTrailing
        }
    }
}

extension Edge {
    var alignment: Alignment {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .leading: return .leading
        case .trailing: return .trailing
        }
    }
    var unitPoint: UnitPoint {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .leading: return .leading
        case .trailing: return .trailing
        }
    }
}

// MARK: - Layout math (hover effects)

struct BarLayout {
    var scales: [CGFloat]
    /// Where the (possibly grown) bar starts along the main axis.
    var left: CGFloat
    var hoveredIndex: Int?
    /// How far each item rises away from the screen edge (Lift effect), in points.
    var lifts: [CGFloat] = []
    func lift(_ i: Int) -> CGFloat { i < lifts.count ? lifts[i] : 0 }
}

/// Lays the bar out along its main axis for a pointer position. The same math serves horizontal and vertical
/// docks: `g.baseStart`, `mag.x` and the entries' `baseWidth` are all main-axis values.
func computeLayout(entries: [DockEntry], g: DockGeometry, mag: MagState) -> BarLayout {
    let n = entries.count
    var centers: [CGFloat] = []
    var x = g.baseStart + g.pad
    for e in entries { centers.append(x + e.baseWidth / 2); x += e.baseWidth + g.spacing }
    var flat = BarLayout(scales: Array(repeating: 1, count: n), left: g.baseStart, hoveredIndex: nil)
    guard n > 0, mag.amount > 0 || mag.inBand else { return flat }
    let hx = mag.x

    var k = 0
    var best = CGFloat.greatestFiniteMagnitude
    for i in 0..<n {
        let d = abs(hx - centers[i])
        if d < best { best = d; k = i }
    }
    let hovered: Int? = mag.inBand && best <= entries[k].baseWidth / 2 + g.spacing / 2 ? k : nil
    flat.hoveredIndex = hovered

    let px = max(1, g.backingScale)   // sizes snap to this display's pixel grid, so icons don't wobble
    let extra = g.magSize - g.size   // how much bigger (Wave, Zoom) or higher (Lift) the icon under the pointer gets
    guard extra > 0.01, mag.amount > 0, g.effect != .none else { return flat }

    /// 0…1: how strongly the pointer affects item `i`.
    func weight(_ i: Int) -> CGFloat {
        let d = abs(hx - centers[i])
        switch g.effect {
        case .wave, .lift:
            let range = g.size * g.waveWidth
            guard d < range else { return 0 }
            return (cos(.pi * d / range) + 1) / 2
        case .zoom:
            // Full size while the pointer is over the icon, then handed over linearly to the neighbour across the
            // gap. The two weights always add up to 1, so the bar's length (and position) stays put.
            let pitch = g.size + g.spacing
            let fade = min(pitch, max(g.spacing * 2, g.size * 0.6))
            let full = (pitch - fade) / 2
            return min(1, max(0, (pitch - full - d) / fade))
        case .none:
            return 0
        }
    }

    if g.effect == .lift {
        // Icons rise without growing, so the bar keeps its length and never moves.
        flat.lifts = entries.indices.map { i in
            entries[i].magnifies ? (extra * weight(i) * mag.amount * px).rounded() / px : 0
        }
        return flat
    }

    let ratio = g.magSize / g.size
    let scales: [CGFloat] = entries.indices.map { i in
        guard entries[i].magnifies else { return 1 }
        let t = weight(i)
        guard t > 0 else { return 1 }
        let s = 1 + (ratio - 1) * t * mag.amount
        let w = entries[i].baseWidth
        return ((w * s) * px).rounded() / px / w
    }

    // Anchor the bar by its alignment so it only grows (symmetrically when centred) and never
    // slides along with the cursor. The cosine weights keep the extra length nearly constant
    // while the cursor is inside the bar, so the bar stays still.
    let actualW = zip(entries, scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 } + g.spacing * CGFloat(max(0, n - 1)) + g.pad * 2
    var left: CGFloat
    switch g.align {
    case .center: left = g.baseStart + (g.baseLength - actualW) / 2
    case .leading: left = g.baseStart
    case .trailing: left = g.baseStart + g.baseLength - actualW
    }
    left = min(max(0, left), max(0, g.panelLength - actualW))
    return BarLayout(scales: scales, left: (left * px).rounded() / px, hoveredIndex: hovered)
}

// MARK: - Root

/// What a dock's views need: the dock's own config plus the settings shared by all docks.
struct DockEnv: Equatable {
    var dock: DockConfig
    var global: DockSettings
    var theme: Theme { dock.theme }
    var edge: DockEdge { dock.edge }
    var showLabels: Bool { dock.showLabels }
    var showEdgeHint: Bool { dock.showEdgeHint }
    var showBadges: Bool { global.showBadges }
    var clickActiveToHide: Bool { global.clickActiveToHide }
}

struct DockRootView: View {
    @ObservedObject var state: DockState
    @ObservedObject var store = Store.shared
    @ObservedObject var jiggle = JiggleMode.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let s = DockEnv(dock: store.dock(state.dockID), global: store.settings)
        let g = state.geo
        let L = computeLayout(entries: state.entries, g: g, mag: state.mag)
        let edge = s.edge
        let floating = edge == .floating
        let anim = DockMotion.showAnimation(s.dock.showAnimation, reduceMotion: reduceMotion)
        // Hidden: Slide moves edge docks out past the screen edge (floating docks fade with a slight shrink),
        // Fade fades in place, Scale shrinks towards the edge while fading.
        let slidesOut = anim == .slide && !floating
        let away = state.visible || !slidesOut ? g.distance : -(g.barThickness + g.distance + 30)
        let hiddenScale: CGFloat = anim == .scale ? 0.55 : (anim == .slide && floating ? 0.96 : 1)
        let showStrip = s.global.showProfileSwitcher && s.dock.allowProfileSwitch && store.config.profiles.count > 1
            && state.hovering && state.visible && !jiggle.active

        ZStack(alignment: edge.panelAlignment) {
            Color.clear
            if s.showEdgeHint && !state.visible && !floating {
                let len = min(160, g.baseLength * 0.3)
                Capsule()
                    .fill(s.theme.accent.color.opacity(0.7))
                    .frame(width: g.vertical ? 4 : len, height: g.vertical ? len : 4)
                    .frame(width: g.vertical ? nil : g.baseLength, height: g.vertical ? g.baseLength : nil)
                    .offset(edge.offset(main: g.baseStart, away: 2))
                    .transition(.opacity)
            }
            stripView(s, g: g)
                .opacity(showStrip ? 1 : 0)
                .allowsHitTesting(showStrip)
            DockBar(state: state, layout: L, settings: s)
                .scaleEffect(state.visible ? 1 : hiddenScale, anchor: edge.side.unitPoint)
                .offset(edge.offset(main: L.left, away: away))
                .opacity(state.visible ? 1 : 0)
            if jiggle.active && state.visible {
                toolbarView(s, g: g)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .frame(width: g.panelSize.width, height: g.panelSize.height)
        .themeScheme(s.theme)
        .tint(s.theme.accent.color)
        .appLocaleEnvironment()
        .environment(\.dockVisible, state.visible)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(s.dock.name)
    }

    /// Jiggle mode's toolbar: centred above the bar (below it in a top dock); beside the top end of a vertical dock.
    @ViewBuilder private func toolbarView(_ s: DockEnv, g: DockGeometry) -> some View {
        let bar = JiggleToolbar(state: state, settings: s)
        let away = g.distance + g.barThickness + max(14, g.size * 0.2)
        if g.vertical {
            bar.offset(s.edge.offset(main: g.baseStart + 6, away: away))
        } else {
            bar.frame(width: max(g.baseLength, 10))
                .offset(s.edge.offset(main: g.baseStart, away: away))
        }
    }

    /// The profile switcher: above the magnified icons and labels of a horizontal dock; at the top end of a vertical
    /// dock (bottom end when it is top-aligned), past the room the bar grows into, flush with the bar's edge side.
    @ViewBuilder private func stripView(_ s: DockEnv, g: DockGeometry) -> some View {
        let strip = ProfileStrip(theme: s.theme, dockID: state.dockID, vertical: g.vertical, maxWidth: g.stripMaxWidth)
        if g.vertical {
            let spot = g.verticalStripSpot(height: g.stripHeight)
            strip.offset(s.edge.offset(main: spot.y, away: spot.away))
        } else {
            let shift = g.distance + g.barThickness + (g.magSize - g.size) + g.labelSpace - 2
            strip
                .frame(width: max(g.baseLength, 10))
                .offset(s.edge.offset(main: g.baseStart, away: shift))
        }
    }
}

// MARK: - Bar

struct DockBar: View {
    @ObservedObject var state: DockState
    let layout: BarLayout
    let settings: DockEnv

    var body: some View {
        let g = state.geo
        let edge = settings.edge
        let side = edge.side
        // Items stack along the main axis, aligned to the screen edge so they grow away from it.
        let stack = g.vertical
            ? AnyLayout(VStackLayout(alignment: side == .leading ? .leading : .trailing, spacing: g.spacing))
            : AnyLayout(HStackLayout(alignment: side == .bottom ? .bottom : .top, spacing: g.spacing))
        // Fixed depth: the bar's edge-side baseline never moves while icons grow or lift.
        let depth = g.crossSize + (g.magSize - g.size) + g.pad
        // Where the hovered item's label sits along the panel, so a label never runs past the panel's (and the screen's) end.
        let clamp = labelClamp(g)
        stack {
            ForEach(Array(state.entries.enumerated()), id: \.element.id) { i, e in
                EntryView(entry: e, scale: i < layout.scales.count ? layout.scales[i] : 1,
                          hovered: layout.hoveredIndex == i && !state.menuOpen, state: state, settings: settings, lift: layout.lift(i))
                    .environment(\.labelClamp, layout.hoveredIndex == i ? clamp : nil)
                    .overlay {
                        // Keyboard mode: the ring follows the selected item, lift included.
                        if state.keyboardID == e.id {
                            RoundedRectangle(cornerRadius: g.size * 0.24, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.95), lineWidth: 2.5)
                                .shadow(color: settings.theme.accent.color, radius: 4)
                                .padding(-3)
                                .offset(edge.awayOffset(layout.lift(i)))
                                .allowsHitTesting(false)
                        }
                    }
                    // Widgets keep a little extra room along the bar on each side (it is part of their slot, see DockEntry.margin).
                    .padding(g.vertical ? .vertical : .horizontal, e.margin)
                    // Vertical docks: items narrower than the bar sit centred across it at rest.
                    .padding(Edge.Set(side), g.vertical ? max(0, (g.crossSize - (e.cross > 0 ? e.cross : g.size)) / 2) : 0)
                    .zIndex(layout.hoveredIndex == i ? 1 : 0)
            }
        }
        .padding(g.vertical ? .vertical : .horizontal, g.pad)
        .padding(Edge.Set(side), g.pad)
        .frame(width: g.vertical ? depth : nil, height: g.vertical ? nil : depth, alignment: side.alignment)
        .background(alignment: side.alignment) {
            ThemedBackground(theme: settings.theme, radius: min(g.barThickness * settings.theme.cornerRadius, g.barThickness / 2),
                             vertical: g.vertical)
                .frame(width: g.vertical ? g.barThickness : nil, height: g.vertical ? nil : g.barThickness)
                .contentShape(Rectangle())
                // Floating docks: drag the bar background (between icons) to move the dock.
                .gesture(dockMoveGesture(state), including: edge == .floating ? .all : .subviews)
                .liveContextMenu { DockMenuItems(dockID: state.dockID) }
                .liveOnDrop(of: [.fileURL, .text], delegate: BarDropDelegate(state: state))
        }
    }
}

extension DockBar {
    /// Where the hovered item sits along the panel (nil when nothing is hovered).
    fileprivate func labelClamp(_ g: DockGeometry) -> LabelClamp? {
        guard let h = layout.hoveredIndex, h < state.entries.count, h < layout.scales.count, !state.menuOpen else { return nil }
        var x = layout.left + g.pad
        for j in 0..<h { x += state.entries[j].baseWidth * layout.scales[j] + g.spacing }
        return LabelClamp(center: x + state.entries[h].baseWidth * layout.scales[h] / 2, length: g.panelLength, vertical: g.vertical)
    }
}

// MARK: - Entries

struct EntryView: View {
    let entry: DockEntry
    let scale: CGFloat
    let hovered: Bool
    @ObservedObject var state: DockState
    let settings: DockEnv
    /// Lift effect: how far this item rises away from the screen edge.
    var lift: CGFloat = 0
    @ObservedObject var running = RunningApps.shared

    var body: some View {
        switch entry.kind {
        case .divider:
            // Drawn automatically before apps that run but aren't pinned.
            DividerTile(g: state.geo)
                .liveContextMenu {
                    Text("Separates running apps that aren't in the Dock")
                    Button("Hide Apps That Aren't in the Dock") {
                        withAnimation(.spring(duration: 0.3)) { Store.shared.updateDock(state.dockID) { $0.showRunning = false } }
                    }
                }
        case .addButton:
            AddButtonTile(state: state, settings: settings, hovered: hovered)
        case .grip:
            GripTile(state: state, settings: settings, hovered: hovered)
        case .running(let app):
            AppTile(path: app.bundleURL?.path ?? "", item: nil, app: app, scale: scale, hovered: hovered,
                    state: state, settings: settings, lift: lift)
                .modifier(JiggleItem(role: .running(path: app.bundleURL?.path ?? ""), state: state, settings: settings))
                .liveOnDrop(of: [.fileURL], delegate: ItemDropDelegate(target: nil, runningApp: app, state: state))
        case .pinned(let item):
            if let w = item.widget, WidgetRegistry.ownsDrag(w.rawValue) {
                // The widget drags its own content (a file) out, so it can't be reordered by dragging.
                pinned(item)
                    .modifier(JiggleItem(role: .pinned(item), state: state, settings: settings))
                    .liveOnDrop(of: [.fileURL, .text], delegate: ItemDropDelegate(target: item, runningApp: nil, state: state))
            } else {
                pinned(item)
                    .modifier(JiggleItem(role: .pinned(item), state: state, settings: settings))
                    .liveOnDrag {
                        state.draggingID = item.id
                        return NSItemProvider(object: item.id.uuidString as NSString)
                    }
                    .liveOnDrop(of: [.fileURL, .text], delegate: ItemDropDelegate(target: item, runningApp: nil, state: state))
            }
        }
    }

    @ViewBuilder
    private func pinned(_ item: DockItem) -> some View {
        switch item.kind {
        case .app:
            AppTile(path: item.path ?? "", item: item, app: running.app(forPath: item.path ?? ""),
                    scale: scale, hovered: hovered, state: state, settings: settings, lift: lift)
        case .folder:
            FolderTile(item: item, scale: scale, hovered: hovered, state: state, settings: settings, lift: lift)
        case .separator:
            DividerTile(g: state.geo, blank: item.isBlankSpace, length: entry.baseWidth)
                .liveContextMenu {
                    Button(item.isBlankSpace ? "Show a Line" : "Make Blank Space") {
                        Store.shared.updateItem(item.id) { $0.config = $0.isBlankSpace ? nil : ["gap": "1"] }
                    }
                    Button(item.isBlankSpace ? "Remove Space" : "Remove Separator") { Store.shared.remove(item.id) }
                    DockSubmenu(dockID: state.dockID, show: settings.global.appMenuHas(.dockMenu))
                }
        case .widget:
            WidgetTile(item: item, scale: scale, hovered: hovered, state: state, settings: settings,
                       tile: entry.tile, lift: lift)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(item.customLabel ?? item.displayName)
        }
    }
}

struct DividerTile: View {
    let g: DockGeometry
    /// A gap without a line (see `DockItem.space`), `length` long along the bar.
    var blank = false
    var length: CGFloat = 9
    var body: some View {
        let line = g.size * 0.72
        Rectangle().fill(Color.primary.opacity(blank ? 0 : 0.22))
            .frame(width: g.vertical ? line : 1, height: g.vertical ? 1 : line)
            .frame(width: g.vertical ? g.size : length, height: g.vertical ? length : g.size)
            // The whole 9 pt strip takes clicks, so right-click and drag-out are easy to hit.
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

/// The name shown while hovering: above the icon in a bottom dock, below it in a top dock, beside it in a vertical one.
struct HoverLabel: View {
    let text: String
    let edge: DockEdge
    /// Extra distance away from the edge (follows a lifted icon).
    var lift: CGFloat = 0
    @Environment(\.labelClamp) private var clamp

    @ViewBuilder private var pill: some View {
        let core = Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
        // Names that would be wider than a label may be are cut short instead of running off the screen.
        if LabelFit.textWidth(text) + LabelFit.padding > LabelFit.maxWidth {
            core.frame(width: LabelFit.maxWidth - LabelFit.padding)
                .padding(.horizontal, LabelFit.padding / 2).padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.72)))
                .fixedSize()
        } else {
            core.padding(.horizontal, LabelFit.padding / 2).padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.72)))
                .fixedSize()
        }
    }

    var body: some View {
        // Slid along the bar when it would hang over the end of the panel (the first and last icons of a full-width
        // or end-aligned bar).
        let shift = clamp.map { LabelFit.shift(center: $0.center, extent: $0.vertical ? LabelFit.height : LabelFit.pillWidth(text),
                                               length: $0.length) } ?? 0
        Group {
            switch edge.away {
            case .top: pill.offset(x: shift, y: -30 - lift)
            case .bottom: pill.offset(x: shift, y: 30 + lift)
            // Beside the icon: a zero-width frame on the icon's far side, with the label hanging out of it 10 pt away.
            case .trailing: pill.frame(width: 0, alignment: .leading).offset(x: 10 + lift, y: shift)
            case .leading: pill.frame(width: 0, alignment: .trailing).offset(x: -10 - lift, y: shift)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Marks a running app on the screen-edge side of its icon.
struct RunningIndicator: View {
    let style: IndicatorStyle
    let color: Color
    let size: CGFloat
    let vertical: Bool
    var body: some View {
        switch style {
        case .dot:
            Circle().fill(color).frame(width: 4, height: 4)
        case .line:
            let len = max(10, (size * 0.32).rounded())
            Capsule().fill(color).frame(width: vertical ? 3 : len, height: vertical ? len : 3)
        case .glow:
            let len = max(12, (size * 0.42).rounded())
            Capsule().fill(color)
                .frame(width: vertical ? 3 : len, height: vertical ? len : 3)
                .shadow(color: color, radius: 3)
                .shadow(color: color.opacity(0.8), radius: 7)
        case .none:
            EmptyView()
        }
    }
}

extension View {
    func hoverLabel(_ text: String, show: Bool, edge: DockEdge, lift: CGFloat = 0) -> some View {
        overlay(alignment: edge.away.alignment) {
            if show { HoverLabel(text: text, edge: edge, lift: lift) }
        }
    }

    func runningDot(_ on: Bool, g: DockGeometry, edge: DockEdge, theme: Theme, style: IndicatorStyle = .dot) -> some View {
        overlay(alignment: edge.side.alignment) {
            if on && style != .none {
                RunningIndicator(style: style, color: theme.autoIndicator ? Color.primary.opacity(0.8) : theme.indicatorColor.color,
                                 size: g.size, vertical: g.vertical)
                    .offset(edge.awayOffset(-g.pad * 0.62))
            }
        }
    }
}

// MARK: App

struct AppTile: View {
    let path: String
    let item: DockItem?
    let app: NSRunningApplication?
    let scale: CGFloat
    let hovered: Bool
    @ObservedObject var state: DockState
    let settings: DockEnv
    var lift: CGFloat = 0
    @ObservedObject var badges = BadgeMonitor.shared

    private var key: String { URL(fileURLWithPath: path).standardizedFileURL.path }

    var name: String {
        if let app, let n = app.localizedName { return n }
        var n = FileManager.default.displayName(atPath: path)
        if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        return n
    }

    var body: some View {
        let g = state.geo
        let sz = g.size * scale
        Image(nsImage: IconCache.icon(forPath: path))
            .resizable()
            .interpolation(.high)
            .frame(width: sz, height: sz)
            .themedIcon(settings.theme, style: item?.iconStyle ?? IconStyle())
            .iconReflection(settings.theme.iconReflection, side: settings.edge.side, length: g.pad)
            .overlay(alignment: .topTrailing) {
                if settings.showBadges, let b = badges.badge(forPath: path) {
                    BadgeView(text: b, size: sz)
                }
            }
            .offset(settings.edge.awayOffset((state.bounces[key] ?? 0) + lift))
            .runningDot(app != nil, g: g, edge: settings.edge, theme: settings.theme, style: settings.dock.indicatorStyle)
            .hoverLabel(item?.customLabel ?? name, show: hovered && settings.showLabels && state.draggingID == nil,
                        edge: settings.edge, lift: lift)
            .contentShape(Rectangle())
            .onTapGesture { click() }
            .dockAccessible(name, hint: "Opens \(name). Hold Command to show it in Finder.", value: spokenState, press: open)
            .liveContextMenu { menu }
            .liveWindowPreview(app: app, hovered: hovered, edge: settings.edge.rawValue,
                               enabled: settings.global.windowPreviews, delay: settings.global.windowPreviewDelay)
    }

    private func open() { AppActions.openFromDock(path: path, app: app, state: state, settings: settings) }

    /// Like the macOS Dock: ⌘-click shows the app in Finder, ⌥-click switches to it and hides the app you were in,
    /// ⌘⌥-click hides all the others (the keys are read by `DockClick`; Settings → General can turn this off).
    private func click() {
        switch DockClick.kind(NSEvent.modifierFlags, enabled: settings.global.modifierClicks) {
        case .revealInFinder:
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        case .hidePrevious:
            AppActions.openFromDock(path: path, app: app, state: state, settings: settings, hidingFront: true)
        case .hideOthers:
            if let app { AppActions.hideOthers(app) } else { open(); AppActions.hideOthersAfterLaunch(path: path) }
        case .normal:
            open()
        }
    }

    /// What VoiceOver adds to the name: running, and the badge.
    private var spokenState: String {
        var parts: [String] = []
        if app != nil { parts.append("running") }
        if settings.showBadges, let b = badges.badge(forPath: path) { parts.append("badge \(b)") }
        return parts.joined(separator: ", ")
    }

    /// Laid out like the macOS Dock's menu: the app's windows (added when the menu opens, see `DockMenuWindows`),
    /// Options ▸, then Show, Close All Windows, Hide and Quit, with ⌥ turning Hide into Hide Others and Quit into
    /// Force Quit. Settings → General → App context menu picks which items appear.
    @ViewBuilder private var menu: some View {
        let m = settings.global
        if m.appMenuHas(.title) { Text(name); Divider() }
        if m.appMenuHas(.keepRemove) || m.appMenuHas(.reveal) {
            Menu("Options") {
                if m.appMenuHas(.keepRemove) {
                    Toggle("Keep in Dock", isOn: Binding(get: { item != nil }, set: { keep in
                        withAnimation(.spring(duration: 0.3)) {
                            if keep { Store.shared.add(.app(path), toDock: state.dockID) } else if let item { Store.shared.remove(item.id) }
                        }
                    }))
                }
                if m.appMenuHas(.reveal) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }
            }
            Divider()
        }
        if let app {
            if m.appMenuHas(.open) { Button("Show") { open() } }
            if m.appMenuHas(.closeWindows) { Button("Close All Windows") { AppActions.closeAllWindows(app) } }
            if m.appMenuHas(.hide) { hideItem(app) }
            if AppActions.canQuit(app) { quitItems(app, m) }
        } else {
            Button("Open") { open() }
        }
        DockSubmenu(dockID: state.dockID, show: m.appMenuHas(.dockMenu))
    }

    @ViewBuilder private func hideItem(_ app: NSRunningApplication) -> some View {
        let hide = Button(app.isHidden ? "Unhide" : "Hide") { _ = app.isHidden ? app.unhide() : app.hide() }
        if #available(macOS 15, *) {
            hide.modifierKeyAlternate(.option) { Button("Hide Others") { AppActions.hideOthers(app) } }
        } else {
            hide
        }
    }

    /// Quit, with Force Quit behind ⌥ when both are turned on (shown as its own item before macOS 15).
    @ViewBuilder private func quitItems(_ app: NSRunningApplication, _ m: DockSettings) -> some View {
        let force = Button("Force Quit") { app.forceTerminate() }
        if m.appMenuHas(.quit) {
            let quit = Button("Quit") { app.terminate() }
            if m.appMenuHas(.forceQuit) {
                if #available(macOS 15, *) {
                    quit.modifierKeyAlternate(.option) { force }
                } else {
                    quit
                    force
                }
            } else {
                quit
            }
        } else if m.appMenuHas(.forceQuit) {
            force
        }
    }
}

struct BadgeView: View {
    let text: String
    let size: CGFloat
    var body: some View {
        let h = max(14, size * 0.36)
        Text(text.count > 4 ? String(text.prefix(3)) + "…" : text)
            .font(.system(size: h * 0.62, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, h * 0.28)
            .frame(minWidth: h, minHeight: h)
            .background(Capsule().fill(Color(red: 1, green: 0.23, blue: 0.19)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            .fixedSize()
            .offset(x: h * 0.3, y: -h * 0.25)
            .allowsHitTesting(false)
    }
}

// MARK: Folder

struct FolderTile: View {
    let item: DockItem
    let scale: CGFloat
    let hovered: Bool
    @ObservedObject var state: DockState
    let settings: DockEnv
    var lift: CGFloat = 0
    @StateObject private var anchor = StackAnchor()

    var body: some View {
        let g = state.geo
        let sz = g.size * scale
        let path = item.path ?? ""
        let pid = "folder-" + item.id.uuidString
        let listing = state.folderContents[path] ?? StackListing()
        let layout = StackLogic.layout(style: item.resolvedStackStyle, count: listing.total, edge: settings.edge)
        Image(nsImage: IconCache.icon(forPath: path))
            .resizable()
            .interpolation(.high)
            .frame(width: sz, height: sz)
            .background(StackAnchorView(anchor: anchor))
            .themedIcon(settings.theme, style: item.iconStyle)
            .iconReflection(settings.theme.iconReflection, side: settings.edge.side, length: g.pad)
            .offset(settings.edge.awayOffset(lift))
            .hoverLabel(item.customLabel ?? item.displayName,
                        show: hovered && settings.showLabels && state.openPopover != pid && state.draggingID == nil,
                        edge: settings.edge, lift: lift)
            .contentShape(Rectangle())
            .onTapGesture { state.toggleFolder(item) }
            .dockAccessible(item.customLabel ?? item.displayName, hint: "Folder. Opens its contents.", press: { state.toggleFolder(item) })
            .onChange(of: state.openPopover) { _, open in
                if open == pid {
                    let l = state.folderContents[path] ?? StackListing()
                    guard StackLogic.layout(style: item.resolvedStackStyle, count: l.total, edge: settings.edge) == .fan else { return }
                    // No tile on screen to fan out of: nothing would show, and an open folder with nothing showing keeps the dock out.
                    guard let frame = anchor.screenFrame else { state.openPopover = nil; return }
                    StackFan.shared.show(owner: StackFan.owner(dock: state.dockID, popover: pid), path: path, listing: l, anchor: frame, screen: nil,
                                         close: { if state.openPopover == pid { state.openPopover = nil } })
                } else {
                    StackFan.shared.hide(owner: StackFan.owner(dock: state.dockID, popover: pid))
                }
            }
            .onDisappear { StackFan.shared.hide(owner: StackFan.owner(dock: state.dockID, popover: pid)) }
            .livePopover(isPresented: Binding(get: { state.openPopover == pid && layout != .fan },
                                              set: { if !$0 && state.openPopover == pid { state.openPopover = nil } }),
                         arrowEdge: settings.edge.away) {
                FolderStackView(path: path, listing: listing, asList: layout == .list, close: { state.openPopover = nil })
            }
            // Like a stack in the macOS Dock: Options ▸, then Open.
            .liveContextMenu {
                Menu("Options") {
                    StackMenuItems(item: item)
                    Divider()
                    Button("Remove from Dock") { withAnimation(.spring(duration: 0.3)) { Store.shared.remove(item.id) } }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }
                Divider()
                Button("Open “\(item.displayName)”") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                DockSubmenu(dockID: state.dockID, show: settings.global.appMenuHas(.dockMenu))
            }
    }
}

// MARK: Add button

struct AddButtonTile: View {
    @ObservedObject var state: DockState
    let settings: DockEnv
    let hovered: Bool

    var body: some View {
        let g = state.geo
        let d = g.size * 0.5
        Image(systemName: "plus")
            .font(.system(size: d * 0.45, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: d, height: d)
            .background(Circle().fill(Color.primary.opacity(hovered ? 0.16 : 0.07)))
            .frame(width: g.vertical ? g.size : g.size * 0.62, height: g.vertical ? g.size * 0.62 : g.size)
            .hoverLabel("Add Widget or App", show: hovered && settings.showLabels, edge: settings.edge)
            .contentShape(Rectangle())
            .onTapGesture { WidgetGalleryWindow.shared.show(dock: state.dockID) }
            .dockAccessible("Add widget or app", press: { WidgetGalleryWindow.shared.show(dock: state.dockID) })
            .liveContextMenu { DockMenuItems(dockID: state.dockID) }
    }
}

/// The dock's own options as one "DockDock" submenu at the end of an item's menu (only when enabled).
struct DockSubmenu: View {
    let dockID: UUID
    let show: Bool
    var body: some View {
        if show {
            Divider()
            Menu("DockDock") { DockMenuItems(dockID: dockID) }
        }
    }
}

// MARK: Move grip (floating docks)

/// Drag that moves a floating dock. Positions come from the screen mouse location, so moving the
/// panel under the cursor doesn't disturb the drag.
func dockMoveGesture(_ state: DockState) -> some Gesture {
    DragGesture(minimumDistance: 2)
        .onChanged { _ in
            if !state.moving { state.beginMove() }
            state.updateMove()
        }
        .onEnded { _ in state.endMove() }
}

struct GripTile: View {
    @ObservedObject var state: DockState
    let settings: DockEnv
    let hovered: Bool

    var body: some View {
        let g = state.geo
        let dot = max(2.5, g.size * 0.055)
        VStack(spacing: dot) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: dot) {
                    Circle().frame(width: dot, height: dot)
                    Circle().frame(width: dot, height: dot)
                }
            }
        }
        .foregroundStyle(Color.primary.opacity(hovered || state.moving ? 0.65 : 0.3))
        .frame(width: max(12, g.size * 0.26), height: g.size)
        .contentShape(Rectangle())
        .hoverLabel("Drag to move the dock", show: hovered && settings.showLabels && !state.moving, edge: settings.edge)
        .gesture(dockMoveGesture(state))
        .dockAccessible("Move the dock", hint: "Drag to move this floating dock.")
        .liveContextMenu {
            Button("Reset Position") {
                withAnimation(.spring(duration: 0.35)) { Store.shared.updateDock(state.dockID) { $0.floatPositions = [:] } }
            }
            Divider()
            DockMenuItems(dockID: state.dockID)
        }
    }
}

// MARK: - Drag & drop

func loadURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    let lock = NSLock()
    for p in providers where p.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url { lock.lock(); urls.append(url); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) { completion(urls) }
}

/// Loads dock item ids dragged from another DockDock dock (they travel as plain text).
func loadDraggedItemIDs(_ providers: [NSItemProvider], completion: @escaping ([UUID]) -> Void) {
    let group = DispatchGroup()
    var ids: [UUID] = []
    let lock = NSLock()
    for p in providers where p.canLoadObject(ofClass: NSString.self) {
        group.enter()
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            if let s = s as? String, let id = UUID(uuidString: s) { lock.lock(); ids.append(id); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) { completion(ids) }
}

struct ItemDropDelegate: DropDelegate {
    let target: DockItem?
    let runningApp: NSRunningApplication?
    let state: DockState

    func validateDrop(info: DropInfo) -> Bool { true }

    func dropEntered(info: DropInfo) {
        guard let d = state.draggingID, let t = target, d != t.id else { return }
        withAnimation(.spring(duration: 0.25)) { Store.shared.move(d, onto: t.id) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: state.draggingID != nil || !info.hasItemsConforming(to: [.fileURL]) ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        if state.draggingID != nil { state.draggingID = nil; return true }
        let dockID = state.dockID
        let providers = info.itemProviders(for: [.fileURL])
        guard !providers.isEmpty else {
            // An item dragged over from another dock.
            let text = info.itemProviders(for: [.text])
            guard !text.isEmpty else { return false }
            let before = target?.id
            PaletteDrop.accept(text, dockID: dockID, before: before)   // a widget dragged out of Settings
            loadDraggedItemIDs(text) { ids in
                withAnimation(.spring(duration: 0.3)) {
                    for id in ids { Store.shared.moveItem(id, toDock: dockID, before: before) }
                }
            }
            return true
        }
        let target = self.target, runningApp = self.runningApp
        loadURLs(providers) { urls in
            guard !urls.isEmpty else { return }
            let allApps = urls.allSatisfy { $0.pathExtension == "app" }
            if let t = target {
                if t.widget == .trash {
                    for u in urls { try? FileManager.default.trashItem(at: u, resultingItemURL: nil) }
                    NSSound(named: "Pop")?.play()
                    SystemMonitor.shared.update()
                } else if t.kind == .app, !allApps, let p = t.path {
                    openFiles(urls, with: URL(fileURLWithPath: p))
                } else {
                    withAnimation(.spring(duration: 0.3)) { Store.shared.addPaths(urls, toDock: dockID, before: t.id) }
                }
            } else if let app = runningApp, let bundle = app.bundleURL {
                if allApps { withAnimation { Store.shared.addPaths(urls, toDock: dockID) } } else { openFiles(urls, with: bundle) }
            }
        }
        return true
    }

    private func openFiles(_ urls: [URL], with app: URL) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: cfg)
    }
}

struct BarDropDelegate: DropDelegate {
    let state: DockState
    func validateDrop(info: DropInfo) -> Bool { true }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: state.draggingID != nil || !info.hasItemsConforming(to: [.fileURL]) ? .move : .copy)
    }
    func performDrop(info: DropInfo) -> Bool {
        if state.draggingID != nil { state.draggingID = nil; return true }
        let dockID = state.dockID
        let providers = info.itemProviders(for: [.fileURL])
        guard !providers.isEmpty else {
            let text = info.itemProviders(for: [.text])
            guard !text.isEmpty else { return false }
            PaletteDrop.accept(text, dockID: dockID, before: nil)   // a widget dragged out of Settings
            loadDraggedItemIDs(text) { ids in
                withAnimation(.spring(duration: 0.3)) {
                    for id in ids { Store.shared.moveItem(id, toDock: dockID, before: nil) }
                }
            }
            return true
        }
        loadURLs(providers) { urls in withAnimation(.spring(duration: 0.3)) { Store.shared.addPaths(urls, toDock: dockID) } }
        return true
    }
}

// MARK: - Shared context menu

struct DockMenuItems: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared

    var body: some View {
        let d = store.dock(dockID)
        let current = store.profile(forDock: dockID).id
        JiggleMenuButton()
        Divider()
        Menu("Profile") {
            ForEach(Array(store.config.profiles.enumerated()), id: \.element.id) { i, p in
                Button {
                    withAnimation { store.setProfile(p.id, forDock: dockID) }
                } label: {
                    if p.id == current {
                        Label("\(p.name)  (⌃⌥⌘\(i + 1))", systemImage: "checkmark")
                    } else {
                        Text("\(p.name)  (⌃⌥⌘\(i + 1))")
                    }
                }
            }
        }
        Menu("Theme") {
            ForEach(Theme.presets + store.settings.customThemes) { t in
                Button {
                    store.updateDock(dockID) { $0.theme = t }
                } label: {
                    if d.theme.id == t.id { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                }
            }
        }
        Menu("Add to Dock") {
            Menu("Widget") {
                Button("Open Widget Gallery…") { WidgetGalleryWindow.shared.show(dock: dockID) }
                Divider()
                ForEach(WidgetKind.categories, id: \.self) { cat in
                    Section(cat) {
                        ForEach(WidgetKind.allCases.filter { $0.category == cat }) { w in
                            Button { withAnimation { store.add(.widget(w), toDock: dockID) } } label: { Label(w.title, systemImage: w.symbol) }
                        }
                    }
                }
            }
            Button("App or Folder…") { AppDelegate.shared.pickAndAdd(dock: dockID) }
            Button("Separator") { withAnimation { store.add(.separator, toDock: dockID) } }
            Button("Blank Space") { withAnimation { store.add(.space, toDock: dockID) } }
        }
        Divider()
        Menu("Visibility") {
            ForEach(VisibilityMode.allCases.filter { d.edge != .floating || !$0.hidesAtEdge }) { m in
                Button {
                    store.updateDock(dockID) { $0.visibility = m }
                } label: {
                    if d.effectiveVisibility == m { Label(m.title, systemImage: "checkmark") } else { Text(m.title) }
                }
            }
        }
        Menu("Position") {
            ForEach(DockEdge.allCases) { e in
                Button {
                    store.updateDock(dockID) { $0.edge = e }
                } label: {
                    if d.edge == e { Label(e.title, systemImage: "checkmark") } else { Text(e.title) }
                }
            }
            Divider()
            if d.edge == .floating {
                Button("Reset Position") {
                    withAnimation(.spring(duration: 0.35)) { store.updateDock(dockID) { $0.floatPositions = [:] } }
                }
            } else {
                ForEach(DockAlign.allCases) { a in
                    Button {
                        store.updateDock(dockID) { $0.align = a }
                    } label: {
                        if d.align == a { Label(a.title(for: d.edge), systemImage: "checkmark") } else { Text(a.title(for: d.edge)) }
                    }
                }
            }
        }
        Menu("Docks") {
            Section(d.name) {
                Button("Duplicate This Dock") { store.duplicateDock(dockID) }
                Button("Hide This Dock") { store.updateDock(dockID) { $0.enabled = false } }
                    .disabled(store.enabledDockCount <= 1)
            }
            Divider()
            Button("New Dock") {
                let id = store.addDock()
                AppDelegate.shared.openSettings(dock: id, page: .docks)
            }
            Button("Manage Docks…") { AppDelegate.shared.openSettings(dock: dockID, page: .docks) }
        }
        Divider()
        Button("Settings…") { AppDelegate.shared.openSettings(dock: dockID) }
        Button("Quit DockDock") { NSApp.terminate(nil) }
    }
}

// MARK: - Profile strip

struct ProfileStrip: View {
    let theme: Theme
    let dockID: UUID
    /// A vertical dock's panel is narrow: stack the pills and cut long names instead of running off the screen.
    var vertical = false
    var maxWidth: CGFloat? = nil
    @ObservedObject var store = Store.shared

    /// Pill width: the widest name (all pills match in a column), at most what the panel leaves.
    static func pillWidth(names: [String], maxWidth: CGFloat?) -> CGFloat {
        let widest = names.map { LabelFit.textWidth($0, size: 11, weight: .semibold) }.max() ?? 0
        let w = widest + 20
        guard let maxWidth else { return w }
        return min(w, max(40, maxWidth - 6))
    }

    var body: some View {
        let current = store.profile(forDock: dockID).id
        let pill = ProfileStrip.pillWidth(names: store.config.profiles.map(\.name), maxWidth: maxWidth)
        let pills = ForEach(store.config.profiles) { p in
                let on = p.id == current
                Text(p.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .frame(width: vertical ? pill : nil)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(Capsule().fill(on ? theme.accent.color : Color.primary.opacity(0.08)))
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.spring(duration: 0.3)) { store.setProfile(p.id, forDock: dockID) } }
                    .accessibilityLabel("Profile \(p.name)")
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        Group {
            if vertical { VStack(spacing: 3) { pills } } else { HStack(spacing: 3) { pills } }
        }
        .padding(3)
        .background(ThemedBackground(theme: theme.background == .transparent ? Theme.presets[3] : theme, radius: 14))
        .fixedSize()
    }
}
