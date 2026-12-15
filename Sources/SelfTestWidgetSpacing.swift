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
        blankSpace(check)
        backup(check)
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

    /// A separator can be a blank gap: same item kind, so everything that knows separators keeps working.
    private static func blankSpace(_ check: (Bool, String) -> Void) {
        let line = DockItem.separator, gap = DockItem.space
        check(!line.isBlankSpace && gap.isBlankSpace && gap.kind == .separator && gap.displayName == "Space", "blank space: a separator with gap set is a space")
        let back = (try? JSONEncoder().encode(gap)).flatMap { try? JSONDecoder().decode(DockItem.self, from: $0) }
        check(back?.isBlankSpace == true, "blank space: it is saved and read back")
        var ok = true, wider = true
        for edge in [DockEdge.bottom, .left] {
            for icon in [28.0, 50, 96] {
                let prof = Profile(name: "t", items: [.app("/A.app"), line, gap, .app("/B.app")])
                let es = buildEntries(dock: dock(edge, .normal, icon: icon), profile: prof, running: [], size: CGFloat(icon))
                ok = ok && es[1].baseWidth == 9 && es[2].baseWidth == DockItem.separatorLength(blank: true, size: CGFloat(icon)) && !es[2].magnifies
                wider = wider && es[2].baseWidth > es[1].baseWidth
            }
        }
        check(ok && wider, "blank space: it takes a slot of about half an icon, a line keeps its 9 pt, and neither magnifies")
        // Hover maths with a gap in the bar: the pointer over the gap belongs to the gap, not to a neighbour.
        let d = dock(.bottom, .normal)
        let screen = SelfTestGeometry.screens[0]
        let p = DockLayout.plan(dock: d, profile: Profile(name: "t", items: [.app("/A.app"), gap, .app("/B.app")]), running: [], profileCount: 1,
                                frame: screen.frame, visible: screen.visible, floatPos: .standard)
        let gx = p.geo.baseStart + p.geo.pad + p.entries[0].baseWidth + p.geo.spacing + p.entries[1].baseWidth / 2
        let lay = computeLayout(entries: p.entries, g: p.geo, mag: MagState(x: gx, amount: 1, inBand: true))
        check(lay.hoveredIndex == 1, "blank space: the pointer over the gap hovers the gap")
    }

    /// Back Up / Restore Settings: the file is a config, a restore refuses anything else, and what was in use is kept first.
    @MainActor private static func backupChecks(_ check: (Bool, String) -> Void) {
        let store = Store.shared
        let original = store.config
        guard let data = SettingsBackup.data(for: original) else { check(false, "backup: the settings can be written"); return }
        switch SettingsBackup.parse(data) {
        case .success(let r):
            check(r.summary.docks == original.docks.count && r.summary.profiles == original.profiles.count && !r.summary.repaired
                  && Store.encode(r.config) == Store.encode(Store.normalized(original)),
                  "backup: a backup file reads back as the same settings (\(r.summary.text))")
        case .failure: check(false, "backup: a backup file reads back as the same settings")
        }
        for (name, bytes) in [("an empty object", "{}"), ("a list", "[1,2,3]"), ("text", "hello"), ("unrelated JSON", #"{"name":"x"}"#), ("nothing", "")] {
            if case .failure = SettingsBackup.parse(Data(bytes.utf8)) { continue }
            check(false, "backup: \(name) is refused instead of replacing the settings")
            return
        }
        check(true, "backup: files that aren't settings are refused")
        // Damaged parts are dropped, the rest is kept.
        let partly = Data(#"{"docks":[{"name":"A"}],"profiles":[{"name":"P","items":[{"kind":"app","path":"/A.app"},{"kind":"nonsense"}]}],"settings":{}}"#.utf8)
        if case .success(let r) = SettingsBackup.parse(partly) {
            check(r.config.docks.first?.name == "A" && r.config.profiles.first?.items.count == 1, "backup: unreadable items are left out, the rest is restored")
        } else { check(false, "backup: unreadable items are left out, the rest is restored") }
        // Apply: the settings in use are copied aside first.
        var changed = original
        changed.profiles[0].name = "Restored " + changed.profiles[0].name
        let applied = SettingsBackup.apply(changed, to: store)
        let kept = (try? Data(contentsOf: SettingsBackup.beforeRestoreURL)).flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        check(applied && store.config.profiles[0].name == changed.profiles[0].name && kept?.profiles.first?.name == original.profiles[0].name,
              "backup: restoring keeps a copy of the settings in use and switches to the file's")
        store.config = original
        store.save()
        try? FileManager.default.removeItem(at: SettingsBackup.beforeRestoreURL)
    }

    private static func backup(_ check: (Bool, String) -> Void) {
        MainActor.assumeIsolated { backupChecks(check) }
    }
}
