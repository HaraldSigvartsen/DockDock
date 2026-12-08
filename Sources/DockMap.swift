import AppKit
import SwiftUI

// MARK: - Map of all docks

/// Every connected display at its real arrangement, with every dock drawn where it sits.
/// Drag a dock to another edge or display (floating docks: anywhere on a display); click one to
/// select it and edit it in the card below the map.
struct DockMapView: View {
    var onEdit: (UUID) -> Void = { _ in }
    @ObservedObject var store = Store.shared
    @ObservedObject var model = DMModel.shared

    var body: some View {
        let selected = store.dock(model.selected ?? SettingsNav.shared.selectedDock).id
        let offline = store.config.docks.filter { Displays.screen(for: $0) == nil }
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    SectionHeader(text: NSScreen.screens.count == 1 ? "Your Display" : "Your Displays")
                    Spacer()
                    Button {
                        let id = store.addDock()
                        withAnimation(.easeOut(duration: 0.15)) { model.select(id) }
                    } label: { Label("Add Dock", systemImage: "plus") }
                }
                DMCanvas(selected: selected)
                if !offline.isEmpty { offlineTray(offline, selected: selected) }
            }
            DMDockCard(dockID: selected, onEdit: onEdit)
        }
    }

    /// Docks whose display isn't connected can't be drawn on the map; list them so they can still be selected.
    private func offlineTray(_ docks: [DockConfig], selected: UUID) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "display.trianglebadge.exclamationmark").foregroundStyle(.orange)
            Text("On a display that isn't connected:").font(.caption).foregroundStyle(.secondary)
            ForEach(docks) { d in
                let on = d.id == selected
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { model.select(d.id) }
                } label: {
                    Text(d.name)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(Capsule().fill(on ? AnyShapeStyle(d.theme.accent.color) : AnyShapeStyle(Color.primary.opacity(0.07))))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - State

final class DMModel: ObservableObject {
    static let shared = DMModel()
    @Published var selected: UUID?
    private var token: NSObjectProtocol?

    private init() {
        // Redraw when displays are connected, removed or rearranged.
        token = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                       object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// Selects a dock here and on the per-dock settings pages.
    func select(_ id: UUID) {
        selected = id
        SettingsNav.shared.selectedDock = id
    }
}

/// The dock being dragged on the map (kept apart so drag moves only redraw the map).
final class DMDragModel: ObservableObject {
    static let shared = DMDragModel()
    @Published var drag: DMDrag?
}

struct DMDrag: Equatable {
    var id: UUID
    /// Cursor in map coordinates.
    var point: CGPoint
    /// Cursor offset from the bar's top-left corner when the drag began.
    var grab: CGSize
}

/// Where a dragged dock would land.
private struct DMTarget: Equatable {
    var screen: Int
    var edge: DockEdge
    var align: DockAlign
    var floatPos: FloatPos?
    /// The bar at its new place, in map coordinates.
    var rect: CGRect
    /// The edge came from an edge drop zone (not just the display under the cursor).
    var fromZone: Bool
}

/// A dock's real bar size in points (length along its edge, thickness across it).
private struct DMMetrics {
    var length: CGFloat
    var thickness: CGFloat
}

private extension DockEdge {
    /// Left and right docks (added by vertical-dock support; compared by raw value so this builds without them).
    var dmVertical: Bool { rawValue == "left" || rawValue == "right" }
}

/// The vertical edges this build supports.
private let dmVerticalEdges: [DockEdge] = ["left", "right"].compactMap { DockEdge(rawValue: $0) }

private func dmClamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), max(lo, hi)) }

// MARK: - Layout

private struct DMLayout {
    struct Screen {
        let screen: NSScreen
        let index: Int
        /// The display's tile in map coordinates.
        let rect: CGRect
        /// Height of the menu-bar strip in map points.
        let menuH: CGFloat
        let name: String
        let isMain: Bool
        let displayID: CGDirectDisplayID
        var top: CGFloat { rect.minY + menuH }
    }

    struct Zone {
        let edge: DockEdge
        /// Where the zone takes the cursor (horizontal zones span the corners; the nearest edge wins).
        let hit: CGRect
        /// Where the zone is drawn.
        let draw: CGRect
        let screen: Screen

        func distance(_ p: CGPoint) -> CGFloat {
            if edge == .bottom { return screen.rect.maxY - p.y }
            if edge == .top { return p.y - screen.top }
            if edge.rawValue == "left" { return p.x - screen.rect.minX }
            return screen.rect.maxX - p.x
        }
    }

    static let padX: CGFloat = 24, padTop: CGFloat = 22, padBottom: CGFloat = 52

    var screens: [Screen] = []
    var scale: CGFloat = 0.1
    let metrics: [UUID: DMMetrics]

    init(size: CGSize, metrics: [UUID: DMMetrics]) {
        self.metrics = metrics
        let all = NSScreen.screens
        let union = all.reduce(CGRect.null) { $0.union($1.frame) }
        guard !union.isNull, union.width > 1, union.height > 1 else { return }
        let availW = size.width - DMLayout.padX * 2, availH = size.height - DMLayout.padTop - DMLayout.padBottom
        scale = max(0.01, min(availW / union.width, availH / union.height))
        let ox = (size.width - union.width * scale) / 2
        let oy = DMLayout.padTop + (availH - union.height * scale) / 2
        let sc = scale
        screens = all.enumerated().map { i, s in
            let f = s.frame
            let rect = CGRect(x: ox + (f.minX - union.minX) * sc + 2, y: oy + (union.maxY - f.maxY) * sc + 2,
                              width: f.width * sc - 4, height: f.height * sc - 4)
            // Every display gets a menu-bar strip, also when the menu bar hides itself.
            let menu = max(f.maxY - s.visibleFrame.maxY, 24)
            return Screen(screen: s, index: i, rect: rect, menuH: max(4, menu * sc), name: Displays.name(s),
                          isMain: i == 0, displayID: Displays.displayID(s))
        }
    }

    /// Map height for the current displays at the usual settings width.
    static func height() -> CGFloat {
        let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        guard !union.isNull, union.width > 1 else { return 240 }
        let s = (564 - padX * 2) / union.width
        return min(360, max(230, union.height * s + padTop + padBottom))
    }

    func screenIndex(for d: DockConfig) -> Int? {
        guard let s = Displays.screen(for: d) else { return nil }
        let id = Displays.displayID(s)
        return screens.firstIndex { $0.displayID == id }
    }

    /// The bar's size on the map: true scale, drawn a little larger so bars stay readable.
    func barSize(_ d: DockConfig, vertical: Bool, on s: Screen) -> CGSize {
        let m = metrics[d.id] ?? DMMetrics(length: 500, thickness: 64)
        let thick = max(9, m.thickness * scale * 1.35)
        let len = max(28, m.length * scale * 1.1)
        if vertical { return CGSize(width: thick, height: min(len, s.rect.maxY - s.top - 6)) }
        return CGSize(width: min(len, s.rect.width - 6), height: thick)
    }

    func barRect(_ d: DockConfig, edge: DockEdge, align: DockAlign, float: FloatPos?, on s: Screen) -> CGRect {
        let r = s.rect
        let size = barSize(d, vertical: edge.dmVertical, on: s)
        let gap = max(1.5, CGFloat(d.distance) * scale)
        if edge == .floating {
            // Same fractions of the visible frame as the real dock: bar centre x and bottom y.
            let f = s.screen.frame, vf = s.screen.visibleFrame, p = float ?? .standard
            let cx = r.minX + (vf.minX - f.minX + CGFloat(p.x) * vf.width) * scale
            let bottom = r.minY + (f.maxY - (vf.minY + CGFloat(p.y) * vf.height)) * scale
            return CGRect(x: dmClamp(cx - size.width / 2, r.minX + 3, r.maxX - size.width - 3),
                          y: dmClamp(bottom - size.height, s.top + 2, r.maxY - size.height - 2),
                          width: size.width, height: size.height)
        }
        if edge.dmVertical {
            // Leading = top, trailing = bottom.
            let x = edge.rawValue == "left" ? r.minX + gap : r.maxX - size.width - gap
            let y: CGFloat
            switch align {
            case .leading: y = s.top + 3
            case .center: y = s.top + (r.maxY - s.top - size.height) / 2
            case .trailing: y = r.maxY - size.height - 3
            }
            return CGRect(x: x, y: y, width: size.width, height: size.height)
        }
        let x: CGFloat
        switch align {
        case .leading: x = r.minX + 3
        case .center: x = r.midX - size.width / 2
        case .trailing: x = r.maxX - size.width - 3
        }
        let y = edge == .top ? s.top + gap : r.maxY - size.height - gap
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    func zones(for s: Screen) -> [Zone] {
        let r = s.rect
        let z = dmClamp(min(r.width, r.height) * 0.2, 14, 40)
        let inset: CGFloat = dmVerticalEdges.isEmpty ? 0 : z
        let full = r.maxY - s.top
        var out = [
            Zone(edge: .top, hit: CGRect(x: r.minX, y: s.top, width: r.width, height: z),
                 draw: CGRect(x: r.minX + inset, y: s.top, width: r.width - inset * 2, height: z), screen: s),
            Zone(edge: .bottom, hit: CGRect(x: r.minX, y: r.maxY - z, width: r.width, height: z),
                 draw: CGRect(x: r.minX + inset, y: r.maxY - z, width: r.width - inset * 2, height: z), screen: s),
        ]
        for e in dmVerticalEdges {
            let rect = CGRect(x: e.rawValue == "left" ? r.minX : r.maxX - z, y: s.top, width: z, height: full)
            out.append(Zone(edge: e, hit: rect, draw: rect, screen: s))
        }
        return out
    }

    /// Where `d` lands if dropped now: edge docks snap to the nearest edge zone (alignment from where
    /// along the edge the cursor is) or keep their edge on the display under the cursor; floating docks
    /// go wherever they are dropped.
    func target(for drag: DMDrag, dock d: DockConfig) -> DMTarget? {
        guard let s = screens.first(where: { $0.rect.insetBy(dx: -4, dy: -4).contains(drag.point) }) else { return nil }
        let r = s.rect
        if d.edge == .floating {
            let size = barSize(d, vertical: false, on: s)
            let f = s.screen.frame, vf = s.screen.visibleFrame
            var x = dmClamp(drag.point.x - drag.grab.width, r.minX + 3, r.maxX - size.width - 3)
            let y = dmClamp(drag.point.y - drag.grab.height, s.top + 2, r.maxY - size.height - 2)
            // Snap to the horizontal centre, like the real dock.
            let mid = r.minX + (vf.midX - f.minX) * scale
            if abs(x + size.width / 2 - mid) < 6 { x = mid - size.width / 2 }
            let cx = f.minX + (x + size.width / 2 - r.minX) / scale
            let bottom = f.maxY - (y + size.height - r.minY) / scale
            let pos = FloatPos(x: Double(dmClamp((cx - vf.minX) / max(1, vf.width), 0, 1)),
                               y: Double(dmClamp((bottom - vf.minY) / max(1, vf.height), 0, 1)))
            return DMTarget(screen: s.index, edge: .floating, align: d.align, floatPos: pos,
                            rect: CGRect(x: x, y: y, width: size.width, height: size.height), fromZone: false)
        }
        var edge = d.edge, align = d.align, fromZone = false
        if let z = zones(for: s).filter({ $0.hit.contains(drag.point) }).min(by: { $0.distance(drag.point) < $1.distance(drag.point) }) {
            edge = z.edge
            fromZone = true
            let t = edge.dmVertical ? (drag.point.y - s.top) / max(1, r.maxY - s.top) : (drag.point.x - r.minX) / max(1, r.width)
            align = t < 1.0 / 3 ? .leading : (t > 2.0 / 3 ? .trailing : .center)
        }
        return DMTarget(screen: s.index, edge: edge, align: align, floatPos: nil,
                        rect: barRect(d, edge: edge, align: align, float: nil, on: s), fromZone: fromZone)
    }

    /// Saves a drop: edge and alignment, the floating position for that display, and the display itself.
    /// Moving to another display picks it as `.main` (the display with the menu bar) or `.specific`;
    /// staying on the same display keeps the dock's screen mode (e.g. "follows the pointer").
    func apply(_ t: DMTarget, to id: UUID) {
        let s = screens[t.screen]
        let store = Store.shared
        let current = Displays.screen(for: store.dock(id)).map(Displays.displayID)
        let key = Displays.uuid(s.screen) ?? "default"
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            store.updateDock(id) { c in
                c.edge = t.edge
                c.align = t.align
                if let p = t.floatPos { c.floatPositions[key] = p }
                guard current != s.displayID else { return }
                if s.isMain {
                    c.screenMode = .main
                } else if let uuid = Displays.uuid(s.screen) {
                    c.screenMode = .specific
                    c.screenID = uuid
                    c.screenName = s.name
                }
            }
        }
    }
}

// MARK: - Canvas

private struct DMCanvas: View {
    let selected: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var dragModel = DMDragModel.shared
    @ObservedObject var model = DMModel.shared

    var body: some View {
        GeometryReader { geo in
            canvas(DMLayout(size: geo.size, metrics: metrics()))
        }
        .frame(height: DMLayout.height())
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }

    /// Real bar sizes: from the running dock when there is one, otherwise estimated from its items.
    private func metrics() -> [UUID: DMMetrics] {
        var out: [UUID: DMMetrics] = [:]
        for d in store.config.docks {
            let size = CGFloat(d.iconSize)
            let pad = max(6, (size * 0.14).rounded())
            let e = buildEntries(dock: d, profile: store.profile(forDock: d.id), running: [], size: size)
            var m = DMMetrics(length: e.reduce(0) { $0 + $1.baseWidth } + CGFloat(d.spacing) * CGFloat(max(0, e.count - 1)) + pad * 2,
                              thickness: size + pad * 2)
            if let live = AppDelegate.shared?.controllers[d.id]?.state.geo, live.baseBarWidth > 0 {
                m = DMMetrics(length: live.baseBarWidth, thickness: live.barHeight)
            }
            out[d.id] = m
        }
        return out
    }

    private func canvas(_ L: DMLayout) -> some View {
        let drag = dragModel.drag
        let dragged = drag.flatMap { dr in store.config.docks.first { $0.id == dr.id } }
        let target: DMTarget? = {
            guard let drag, let dragged else { return nil }
            return L.target(for: drag, dock: dragged)
        }()
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(L.screens, id: \.index) { s in
                let hot = dragged?.edge == .floating && target?.screen == s.index
                DMScreenTile(index: s.index, size: s.rect.size, menuH: s.menuH, highlighted: hot)
                    .offset(x: s.rect.minX, y: s.rect.minY)
            }
            ForEach(L.screens, id: \.index) { s in screenLabel(s, L) }
            if let dragged, dragged.edge != .floating {
                ForEach(L.screens, id: \.index) { s in
                    ForEach(L.zones(for: s), id: \.edge) { z in
                        zone(z, hot: target?.fromZone == true && target?.screen == s.index && target?.edge == z.edge,
                             accent: dragged.theme.accent.color)
                    }
                }
            }
            ForEach(store.config.docks) { d in
                if let i = L.screenIndex(for: d) { bar(d, on: L.screens[i], L) }
            }
            if let drag, let dragged { ghost(dragged, drag: drag, target: target, L) }
        }
        .coordinateSpace(name: "DMMap")
        .overlay(alignment: .bottom) { hint(dragged, target: target, L) }
    }

    private func screenLabel(_ s: DMLayout.Screen, _ L: DMLayout) -> some View {
        // Under the display, unless another display sits right below it.
        let below = CGRect(x: s.rect.minX, y: s.rect.maxY + 2, width: s.rect.width, height: 18)
        let inside = L.screens.contains { $0.index != s.index && $0.rect.intersects(below) }
        let f = s.screen.frame
        let main = Text("Main").font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(inside ? 0 : 0.08)))
        let name = HStack(spacing: 5) {
            Image(systemName: s.isMain ? "menubar.rectangle" : "display").font(.system(size: 9, weight: .semibold))
            Text(s.name).font(.system(size: 11, weight: .semibold))
        }
        // Drops the resolution, then the "Main" badge, when the display is drawn narrow.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                name
                Text("\(Int(f.width)) × \(Int(f.height))").font(.system(size: 10)).opacity(0.65)
                if s.isMain { main }
            }
            HStack(spacing: 5) {
                name
                if s.isMain { main }
            }
            name
        }
        .lineLimit(1)
        .foregroundStyle(inside ? Color.white : Color.secondary)
        .padding(.horizontal, inside ? 8 : 0).padding(.vertical, inside ? 2 : 0)
        .background(Capsule().fill(Color.black.opacity(inside ? 0.3 : 0)))
        .frame(width: max(40, s.rect.width), height: 16)
        .offset(x: s.rect.minX, y: inside ? s.rect.midY - 8 : s.rect.maxY + 7)
        .allowsHitTesting(false)
    }

    private func zone(_ z: DMLayout.Zone, hot: Bool, accent: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return shape
            .fill(hot ? accent.opacity(0.5) : Color.white.opacity(0.14))
            .overlay(shape.strokeBorder(Color.white.opacity(hot ? 0.95 : 0.6), style: StrokeStyle(lineWidth: 1, dash: hot ? [] : [4, 3])))
            .frame(width: max(0, z.draw.width - 4), height: max(0, z.draw.height - 4))
            .offset(x: z.draw.minX + 2, y: z.draw.minY + 2)
            .allowsHitTesting(false)
    }

    private func bar(_ d: DockConfig, on s: DMLayout.Screen, _ L: DMLayout) -> some View {
        let rect = L.barRect(d, edge: d.edge, align: d.align, float: d.floatPos(on: s.screen), on: s)
        let dragging = dragModel.drag?.id == d.id
        return DMBar(dock: d, items: store.profile(forDock: d.id).items, size: rect.size,
                     vertical: d.edge.dmVertical, selected: d.id == selected, showName: !dragging)
            .opacity(dragging ? 0.3 : 1)
            .offset(x: rect.minX, y: rect.minY)
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { DMModel.shared.select(d.id) } }
            .gesture(dragGesture(d, rect: rect, L))
            .help("\(d.name): click to select, drag to move")
    }

    private func dragGesture(_ d: DockConfig, rect: CGRect, _ L: DMLayout) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("DMMap"))
            .onChanged { v in
                let dm = DMDragModel.shared
                if dm.drag?.id == d.id {
                    dm.drag?.point = v.location
                } else {
                    DMModel.shared.select(d.id)
                    dm.drag = DMDrag(id: d.id, point: v.location,
                                     grab: CGSize(width: v.startLocation.x - rect.minX, height: v.startLocation.y - rect.minY))
                }
            }
            .onEnded { v in
                let dm = DMDragModel.shared
                if var drag = dm.drag, drag.id == d.id {
                    drag.point = v.location
                    if let t = L.target(for: drag, dock: d) { L.apply(t, to: d.id) }
                }
                dm.drag = nil
            }
    }

    @ViewBuilder
    private func ghost(_ d: DockConfig, drag: DMDrag, target: DMTarget?, _ L: DMLayout) -> some View {
        let items = store.profile(forDock: d.id).items
        if let t = target {
            DMBar(dock: d, items: items, size: t.rect.size, vertical: t.edge.dmVertical, selected: true, showName: true)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .offset(x: t.rect.minX, y: t.rect.minY)
                .animation(.spring(duration: 0.18), value: t.rect)
                .allowsHitTesting(false)
        } else if let s = L.screenIndex(for: d).map({ L.screens[$0] }) ?? L.screens.first {
            let size = L.barSize(d, vertical: d.edge.dmVertical, on: s)
            DMBar(dock: d, items: items, size: size, vertical: d.edge.dmVertical, selected: false, showName: false)
                .opacity(0.6)
                .offset(x: drag.point.x - drag.grab.width, y: drag.point.y - drag.grab.height)
                .allowsHitTesting(false)
        }
    }

    private func hint(_ dragged: DockConfig?, target: DMTarget?, _ L: DMLayout) -> some View {
        let text: String
        if let d = dragged {
            if let t = target {
                let screen = L.screens[t.screen].name
                if t.edge == .floating {
                    text = "Release to place “\(d.name)” here on \(screen)"
                } else {
                    text = "Release to move “\(d.name)” to \(t.edge.title) · \(t.align.title) on \(screen)"
                }
            } else {
                text = "Drop on a display"
            }
        } else {
            text = "Click a Dock to select it. Drag it to another edge or display."
        }
        return Text(text)
            .font(.caption)
            .foregroundStyle(dragged == nil ? Color.secondary : Color.primary)
            .lineLimit(1)
            .padding(.bottom, 9)
            .allowsHitTesting(false)
    }
}

// MARK: - Pieces

private struct DMScreenTile: View {
    let index: Int
    let size: CGSize
    let menuH: CGFloat
    let highlighted: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack(alignment: .top) {
            Wallpaper().hueRotation(.degrees(Double(index) * 55))
            menuBar
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(highlighted ? 0.95 : 0.35),
                                    style: StrokeStyle(lineWidth: highlighted ? 2 : 1, dash: highlighted ? [5, 3] : [])))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
    }

    private var menuBar: some View {
        let bar = max(1.5, menuH * 0.26)
        return HStack(spacing: max(3, menuH * 0.6)) {
            if menuH >= 6 {
                Image(systemName: "apple.logo").font(.system(size: menuH * 0.62))
                ForEach(0..<3, id: \.self) { i in
                    Capsule().frame(width: menuH * (i == 0 ? 1.8 : 1.3), height: bar)
                }
                Spacer(minLength: 0)
                Capsule().frame(width: menuH * 2.4, height: bar)
            }
        }
        .foregroundStyle(Color.black.opacity(0.45))
        .padding(.horizontal, menuH * 0.7)
        .frame(width: size.width, height: menuH)
        .background(Color.white.opacity(0.5))
    }
}

/// A small themed bar with the dock's first items; vertical for left/right docks.
private struct DMBar: View {
    let dock: DockConfig
    let items: [DockItem]
    let size: CGSize
    let vertical: Bool
    let selected: Bool
    var showName = true

    var body: some View {
        let t = dock.theme
        let thick = vertical ? size.width : size.height
        let radius = thick * min(0.5, max(0.15, t.cornerRadius))
        let glyph = thick * 0.66
        let room = (vertical ? size.height : size.width) - 8
        let shown = Array(items.filter { $0.kind != .separator }.prefix(max(0, Int(room / (glyph + 2)))))
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            ThemedBackground(theme: t, radius: radius, withinWindow: true)
            if glyph >= 6 {
                if vertical {
                    VStack(spacing: 2) { glyphs(shown, glyph) }
                } else {
                    HStack(spacing: 2) { glyphs(shown, glyph) }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .themeScheme(t)
        .opacity(dock.enabled ? 1 : 0.45)
        .overlay {
            if !dock.enabled {
                shape.strokeBorder(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .padding(-2.5)
                    .shadow(color: .black.opacity(0.25), radius: 2)
            }
        }
        .overlay(alignment: tagAlignment) { if showName { placedTag } }
        .contentShape(Rectangle())
    }

    private func glyphs(_ items: [DockItem], _ size: CGFloat) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            ItemGlyph(item: item, size: size, theme: dock.theme)
        }
    }

    private var tagAlignment: Alignment {
        if dock.edge.rawValue == "left" { return .trailing }
        if dock.edge.rawValue == "right" { return .leading }
        // Left/right-aligned bars keep their tag on the same side, so it stays on the display.
        let h: HorizontalAlignment = dock.edge == .floating ? .center
            : (dock.align == .leading ? .leading : (dock.align == .trailing ? .trailing : .center))
        return Alignment(horizontal: h, vertical: dock.edge == .top ? .bottom : .top)
    }

    /// The name tag sits just outside the bar, on the side facing the middle of the display
    /// (a zero-sized frame on that edge, with the tag overflowing outwards).
    @ViewBuilder private var placedTag: some View {
        if dock.edge.rawValue == "left" {
            tag.frame(width: 0, alignment: .leading).offset(x: 4)
        } else if dock.edge.rawValue == "right" {
            tag.frame(width: 0, alignment: .trailing).offset(x: -4)
        } else if dock.edge == .top {
            tag.frame(height: 0, alignment: .top).offset(y: 3)
        } else {
            tag.frame(height: 0, alignment: .bottom).offset(y: -3)
        }
    }

    private var tag: some View {
        HStack(spacing: 3) {
            Text(dock.name)
            if !dock.enabled { Text("· Off").opacity(0.8) }
        }
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(Color.white)
        .lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 1.5)
        .background(Capsule().fill(selected ? AnyShapeStyle(dock.theme.accent.color) : AnyShapeStyle(Color.black.opacity(0.4))))
        .fixedSize()
    }
}

/// A tiny display with the dock's bar at its edge and alignment (vertical bar for left/right docks).
private struct DMGlyph: View {
    let edge: DockEdge
    let align: DockAlign
    let color: Color

    var body: some View {
        let vertical = edge.dmVertical
        let along: Alignment = align == .leading ? .leading : (align == .center ? .center : .trailing)
        let h: HorizontalAlignment = vertical ? (edge.rawValue == "left" ? .leading : .trailing)
            : (edge == .floating ? .center : along.horizontal)
        let v: VerticalAlignment = vertical ? (align == .leading ? .top : (align == .center ? .center : .bottom))
            : (edge == .top ? .top : (edge == .bottom ? .bottom : .center))
        ZStack(alignment: Alignment(horizontal: h, vertical: v)) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(color.opacity(0.9), lineWidth: 1.3)
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(color)
                .frame(width: vertical ? 3 : 11, height: vertical ? 8 : 3)
                .padding(3)
        }
        .frame(width: 24, height: 17)
    }
}

// MARK: - Selected dock card

private struct DMDockCard: View {
    let dockID: UUID
    var onEdit: (UUID) -> Void
    @ObservedObject var store = Store.shared

    var body: some View {
        let d = store.dock(dockID)
        let profile = store.profile(forDock: dockID)
        let shared = store.config.docks.filter { $0.id != dockID && store.profile(forDock: $0.id).id == profile.id }.map(\.name)
        Card(title: "Selected Dock") {
            HStack(spacing: 12) {
                DMGlyph(edge: d.edge, align: d.align, color: d.theme.accent.color)
                TextField("Name", text: Binding(get: { store.dock(dockID).name },
                                                set: { v in store.updateDock(dockID) { $0.name = String(v.prefix(24)) } }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                Text(d.enabled ? "On" : "Off").font(.caption).foregroundStyle(.secondary)
                Toggle("", isOn: Binding(get: { store.dock(dockID).enabled },
                                         set: { v in withAnimation(.easeOut(duration: 0.2)) { store.updateDock(dockID) { $0.enabled = v } } }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(d.enabled && store.enabledDockCount <= 1)
                    .help(d.enabled && store.enabledDockCount <= 1 ? "The last Dock that is on can't be turned off"
                          : (d.enabled ? "Turn Off Dock" : "Turn On Dock"))
            }
            .padding(.vertical, 11)
            Divider().opacity(0.6)
            Row(title: "Profile", subtitle: shared.isEmpty ? nil : "Also shown in " + shared.joined(separator: ", ")) {
                Picker("", selection: Binding(get: { store.profile(forDock: dockID).id },
                                              set: { store.setProfile($0, forDock: dockID) })) {
                    ForEach(store.config.profiles) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .frame(width: 180)
            }
            Row(title: "Position") {
                Picker("", selection: Binding(get: { store.dock(dockID).edge },
                                              set: { v in withAnimation(.spring(duration: 0.35)) { store.updateDock(dockID) { $0.edge = v } } })) {
                    ForEach(DockEdge.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: CGFloat(DockEdge.allCases.count) * 76)
            }
            Row(title: "Display", subtitle: Displays.screen(for: d) == nil ? "Hidden until the display is connected again" : nil) {
                Text(Displays.describe(d)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button { onEdit(dockID) } label: { Label("Edit Dock…", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.borderedProminent)
                Button {
                    let id = store.duplicateDock(dockID)
                    withAnimation(.easeOut(duration: 0.15)) { DMModel.shared.select(id) }
                } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Spacer()
                Button(role: .destructive) { confirmDelete(d) } label: { Label("Delete…", systemImage: "trash") }
                    .disabled(store.config.docks.count <= 1)
                    .help(store.config.docks.count <= 1 ? "The last Dock can't be deleted" : "Delete this Dock")
            }
            .padding(.vertical, 12)
        }
    }

    private func confirmDelete(_ d: DockConfig) {
        guard store.config.docks.count > 1 else { return }
        let a = NSAlert()
        a.messageText = "Delete “\(d.name)”?"
        a.informativeText = "The Dock will be removed. The Profile it shows is kept."
        a.addButton(withTitle: "Delete")
        a.addButton(withTitle: "Cancel")
        a.buttons.first?.hasDestructiveAction = true
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let next = store.config.docks.first { $0.id != d.id }?.id
        withAnimation { store.deleteDock(d.id) }
        if let next { DMModel.shared.select(next) }
    }
}
