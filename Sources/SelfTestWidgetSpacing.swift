import AppKit

/// Self-test checks for the room around widgets, a widget's own options (Size, Style, accent, name) and how the layout
/// copes with the new widths. Called from `SelfTest.run`.
enum SelfTestWidgetSpacing {
    private static func dock(_ edge: DockEdge, _ w: WidgetSpacing, icon: Double = 50) -> DockConfig {
        var d = SelfTestGeometry.dock(edge: edge, align: .center, icon: icon)
        d.widgetSpacing = w
        return d
    }

    private static func profile(_ configure: (inout [DockItem]) -> Void = { _ in }) -> Profile {
        var items: [DockItem] = [.app("/A.app"), .app("/B.app"), .widget(.nowPlaying), .widget(.nextEvent), .app("/C.app")]
        configure(&items)
        return Profile(name: "t", items: items)
    }

    static func run(_ check: (Bool, String) -> Void) {
        config(check)
        spacing(check)
        options(check)
        layout(check)
    }

    private static func config(_ check: (Bool, String) -> Void) {
        let empty = Data("{}".utf8)
        check((try? JSONDecoder().decode(DockConfig.self, from: empty))?.widgetSpacing == .normal,
              "widget spacing: a config from before it existed loads as Normal")
        var d = DockConfig()
        d.widgetSpacing = .roomy
        let again = (try? JSONEncoder().encode(d)).flatMap { try? JSONDecoder().decode(DockConfig.self, from: $0) }
        check(again?.widgetSpacing == .roomy, "widget spacing: the choice is remembered per dock")
        let junk = Data(#"{"widgetSpacing":"gigantic"}"#.utf8)
        check((try? JSONDecoder().decode(DockConfig.self, from: junk))?.widgetSpacing == .normal,
              "widget spacing: an unknown value falls back to Normal")
    }

    /// Gaps around widgets are clearly bigger than between icons, never below 10 pt at the default size, and scale with the icons.
    private static func spacing(_ check: (Bool, String) -> Void) {
        var ok = true, scaled = true, ordered = true, whole = true
        for icon in [28.0, 36, 50, 64, 80, 96] {
            let size = CGFloat(icon)
            var last: CGFloat = -1
            for w in WidgetSpacing.allCases {
                let d = dock(.bottom, w, icon: icon)
                let m = DockLayout.widgetMargin(d, size: size)
                if w == .compact { ok = ok && m == 0 }
                if w == .normal && icon == 50 { ok = ok && CGFloat(d.spacing) + m >= 10 && m >= 4 }
                if w == .normal { ok = ok && CGFloat(d.spacing) + m >= CGFloat(d.spacing) * 1.5 }
                whole = whole && m == m.rounded()
                ordered = ordered && m >= last
                last = m
            }
            let a = DockLayout.widgetMargin(dock(.bottom, .roomy, icon: 50), size: size)
            let b = DockLayout.widgetMargin(dock(.bottom, .roomy, icon: 50), size: size * 1.5)
            scaled = scaled && b >= a
        }
        check(ok, "widget spacing: Normal leaves at least 10 pt between an icon and a card at 50 pt icons, Compact adds nothing")
        check(ordered && whole, "widget spacing: Compact < Normal < Roomy at every icon size, in whole points")
        check(scaled, "widget spacing: the room grows with the icon size")

        for edge in [DockEdge.bottom, .left, .right] {
            let lengths = WidgetSpacing.allCases.map { w -> CGFloat in
                let es = buildEntries(dock: dock(edge, w), profile: profile(), running: [], size: 50)
                return es.reduce(0) { $0 + $1.baseWidth }
            }
            check(lengths[0] < lengths[1] && lengths[1] < lengths[2], "widget spacing: the bar gets longer from Compact to Roomy (\(edge.rawValue))")
            let es = buildEntries(dock: dock(edge, .normal), profile: profile(), running: [], size: 50)
            let apps = es.filter { $0.pinnedItem?.kind == .app }, cards = es.filter { $0.pinnedItem?.isCardWidget == true }
            check(apps.allSatisfy { $0.margin == 0 } && cards.allSatisfy { $0.margin > 0 }, "widget spacing: only widgets get the extra room (\(edge.rawValue))")
        }
        // The Trash is an icon (it magnifies): no extra room.
        let trash = buildEntries(dock: dock(.bottom, .roomy), profile: profile { $0.append(.widget(.trash)) }, running: [], size: 50).last
        check(trash?.margin == 0 && trash?.baseWidth == 50, "widget spacing: the Trash keeps an icon's slot")
    }

    private static func options(_ check: (Bool, String) -> Void) {
        var item = DockItem.widget(.nextEvent)
        check(item.widgetSizeTier == .wide && item.widgetLook == nil && item.widgetTitleOverride == nil && !item.hasWidgetCustomisation
              && item.effectiveWidthFactor == WidgetKind.nextEvent.widthFactor && item.widgetWidthRatio == 1,
              "widget options: an untouched widget looks as before")
        var factors: [CGFloat] = []
        for t in WidgetSizeTier.allCases {
            item.config = t == .wide ? nil : ["wsize": t.rawValue]
            factors.append(item.effectiveWidthFactor)
        }
        check(factors[0] >= 1 && factors[0] < factors[1] && factors[1] < factors[2] && factors[2] <= 4,
              "widget options: Small < Wide < Large, between 1× and 4× the icon")
        var square = DockItem.widget(.screenshot)
        square.config = ["wsize": "large"]
        check(!square.supportsWidgetSize && square.effectiveWidthFactor == 1, "widget options: a square widget has no Size")
        var junk = DockItem.widget(.clock)
        junk.config = ["wsize": "huge", "wlook": "neon", "wtitle": "maybe"]
        check(junk.widgetSizeTier == .wide && junk.widgetLook == nil, "widget options: unknown values are ignored")
        // Options live in `config`, next to the existing keys, and come out again when cleared.
        let id = UUID()
        var store = DockItem.widget(.clock)
        store.id = id
        store.config = ["tint": "#FF453A"]
        deSetConfigOn(&store, "wlook", "bare"); deSetConfigOn(&store, "wsize", "large"); deSetConfigOn(&store, "wtitle", "1")
        let data = try? JSONEncoder().encode(store)
        let back = data.flatMap { try? JSONDecoder().decode(DockItem.self, from: $0) }
        check(back?.widgetLook == .bare && back?.widgetSizeTier == .large && back?.widgetTitleOverride == true && back?.tint != nil,
              "widget options: Size, Style, name and accent are saved with the item and read back")
        for k in ["wsize", "wlook", "wtitle", "tint"] { deSetConfigOn(&store, k, nil) }
        check(store.config == nil && !store.hasWidgetCustomisation, "widget options: clearing them all leaves the item as it was")
    }

    private static func deSetConfigOn(_ it: inout DockItem, _ key: String, _ value: String?) {
        var c = it.config ?? [:]
        c[key] = value
        it.config = c.isEmpty ? nil : c
    }

    /// The hover and wave maths on bars with the new slot widths: every slot is found under its own centre, the bar stays put
    /// while the pointer sweeps along it, and nothing leaves the panel.
    private static func layout(_ check: (Bool, String) -> Void) {
        var found = true, still = true, inside = true, flat = true
        var checked = 0
        for edge in [DockEdge.bottom, .left, .right] {
            for w in WidgetSpacing.allCases {
                for tier in WidgetSizeTier.allCases {
                    for icon in [36.0, 50, 72] {
                        let d = dock(edge, w, icon: icon)
                        let prof = profile { items in
                            for i in items.indices where items[i].widget == .nowPlaying { items[i].config = ["wsize": tier.rawValue] }
                        }
                        let screen = SelfTestGeometry.screens[0]
                        let p = DockLayout.plan(dock: d, profile: prof, running: [], profileCount: 1, frame: screen.frame,
                                                visible: screen.visible, floatPos: .standard)
                        var x = p.geo.baseStart + p.geo.pad
                        for (i, e) in p.entries.enumerated() {
                            let lay = computeLayout(entries: p.entries, g: p.geo, mag: MagState(x: x + e.baseWidth / 2, amount: 1, inBand: true))
                            found = found && lay.hoveredIndex == i
                            if !e.magnifies { flat = flat && lay.scales[i] == 1 }
                            x += e.baseWidth + p.geo.spacing
                        }
                        var left: CGFloat?
                        for px in stride(from: p.geo.baseStart, through: p.geo.baseStart + p.geo.baseLength, by: 7) {
                            let lay = computeLayout(entries: p.entries, g: p.geo, mag: MagState(x: px, amount: 1, inBand: true))
                            let len = zip(p.entries, lay.scales).reduce(0) { $0 + $1.0.baseWidth * $1.1 }
                                + p.geo.spacing * CGFloat(max(0, p.entries.count - 1)) + p.geo.pad * 2
                            inside = inside && lay.left >= -0.01 && lay.left + len <= p.geo.panelLength + 0.5
                            // Centred bar: it grows on both sides, so its centre stays where it was.
                            let centre = lay.left + len / 2
                            if let l = left { still = still && abs(centre - l) < 0.75 } else { left = centre }
                        }
                        checked += 1
                    }
                }
            }
        }
        check(found, "widget layout: the slot under the pointer is the one hovered, with every Size and spacing (\(checked) bars)")
        check(still, "widget layout: the bar's centre doesn't move while the pointer sweeps along it, with margins and sizes")
        check(inside, "widget layout: the bar stays inside its panel while hovering, with margins and sizes")
        check(flat, "widget layout: widgets never magnify")
    }
}
