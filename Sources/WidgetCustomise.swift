import AppKit
import SwiftUI

// MARK: - Room around widgets

/// How much room widgets get on top of the dock's item spacing. Cards (Now Playing, Next Meeting …) are big, flat
/// shapes next to small, round icons: at the icon spacing they look glued together and to the bar's end.
enum WidgetSpacing: String, Codable, CaseIterable, Identifiable {
    case compact, normal, roomy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: return "Compact"
        case .normal: return "Normal"
        case .roomy: return "Roomy"
        }
    }

    /// Room added on each side of a widget, in points: a share of the item spacing, never less than a share of the icon
    /// size (so it still counts when the spacing is 0), in whole points so the pixel snapping of the wave stays exact.
    /// Between an icon and a widget the gap is `spacing + margin`; between two widgets `spacing + 2 × margin`.
    func margin(spacing: CGFloat, size: CGFloat) -> CGFloat {
        switch self {
        case .compact: return 0
        case .normal: return max(spacing * 0.75, size * 0.08).rounded()
        case .roomy: return max(spacing * 1.25, size * 0.14).rounded()
        }
    }

    /// Extra padding inside wide card widgets, as a share of the icon size (on top of what each widget pads itself).
    var cardInset: CGFloat {
        switch self {
        case .compact: return 0
        case .normal: return 0.05
        case .roomy: return 0.09
        }
    }
}

// MARK: - Per-widget options (stored in the item's `config`)

enum WidgetSizeTier: String, CaseIterable, Identifiable {
    case small, wide, large
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum WidgetLook: String, CaseIterable, Identifiable {
    case glass, flat, bare
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glass: return "Glass card"
        case .flat: return "Flat"
        case .bare: return "Bare"
        }
    }
}

extension DockItem {
    /// Keys in `config`: "wsize" (small | large; wide = unset), "wlook" (glass | flat | bare; unset = the theme's), "wtitle" ("1" | "0").
    var widgetSizeTier: WidgetSizeTier { config?["wsize"].flatMap(WidgetSizeTier.init(rawValue:)) ?? .wide }
    var widgetLook: WidgetLook? { config?["wlook"].flatMap(WidgetLook.init(rawValue:)) }
    /// nil = the widget's own default (a hover name for the ones that don't show text).
    var widgetTitleOverride: Bool? { config?["wtitle"].map { $0 == "1" } }

    /// Only wide widgets can be made narrower or wider (a square one has nothing to stretch).
    var supportsWidgetSize: Bool { kind == .widget && (widget?.widthFactor ?? 1) > 1.15 }

    /// The widget's length along the bar in icon sizes, with its Size option applied.
    var effectiveWidthFactor: CGFloat {
        let wf = max(0.2, (widget ?? .clock).widthFactor)
        guard supportsWidgetSize else { return wf }
        switch widgetSizeTier {
        case .small: return max(1, (wf * 0.7 * 20).rounded() / 20)
        case .wide: return wf
        case .large: return min(4, (wf * 1.4 * 20).rounded() / 20)
        }
    }

    /// How much wider (or narrower) the widget is drawn than its own default.
    var widgetWidthRatio: CGFloat { effectiveWidthFactor / max(0.2, (widget ?? .clock).widthFactor) }

    /// Whether this widget sits in the bar like a card (gets room around it) or like an icon (the Trash magnifies).
    var isCardWidget: Bool { kind == .widget && widget != .trash }

    /// The fields `Customise…` edits, all cleared (a widget with none of them set looks exactly as before).
    var hasWidgetCustomisation: Bool {
        guard let c = config else { return false }
        return ["wsize", "wlook", "wtitle", "tint"].contains { c[$0] != nil }
    }
}

extension Store {
    /// Sets or clears one of a widget's options. Setting a key to nil removes it, so an untouched widget stays as it was in the file.
    func setItemOption(_ id: UUID, _ key: String, _ value: String?) { deSetConfig(id, key, value) }

    func resetWidgetOptions(_ id: UUID) {
        updateItem(id) { it in
            var c = it.config ?? [:]
            for k in ["wsize", "wlook", "wtitle", "tint"] { c[k] = nil }
            it.config = c.isEmpty ? nil : c
        }
    }
}

// MARK: - Environment (read by `.tile`)

private struct WidgetWidthRatioKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
private struct WidgetLookKey: EnvironmentKey { static let defaultValue: WidgetLook? = nil }
private struct WidgetInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct WidgetCornerKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    /// Wide widgets stretch (or shrink) by this much; set from the item's Size option.
    var widgetWidthRatio: CGFloat { get { self[WidgetWidthRatioKey.self] } set { self[WidgetWidthRatioKey.self] = newValue } }
    /// nil = glass when the theme has tile backgrounds, bare otherwise.
    var widgetLook: WidgetLook? { get { self[WidgetLookKey.self] } set { self[WidgetLookKey.self] = newValue } }
    /// Extra padding inside wide cards, in points.
    var widgetInset: CGFloat { get { self[WidgetInsetKey.self] } set { self[WidgetInsetKey.self] = newValue } }
    /// Corner radius of a card's background; nil = the icon-like default.
    var widgetCorner: CGFloat? { get { self[WidgetCornerKey.self] } set { self[WidgetCornerKey.self] = newValue } }
}

/// The one place a widget's card background and frame are made (`View.tile`), so Size, Style, the inner padding and the
/// corner radius apply to every widget the same way.
struct WidgetTileFrame: ViewModifier {
    let width: CGFloat
    let height: CGFloat
    let enabled: Bool
    @Environment(\.widgetWidthRatio) private var ratio
    @Environment(\.widgetLook) private var look
    @Environment(\.widgetInset) private var inset
    @Environment(\.widgetCorner) private var corner

    func body(content: Content) -> some View {
        let wide = width > height * 1.05
        let w = wide ? (width * ratio * 2).rounded() / 2 : width
        let shape = RoundedRectangle(cornerRadius: corner ?? height * 0.24, style: .continuous)
        let style = look ?? (enabled ? .glass : .bare)
        content
            .padding(wide ? inset : 0)
            .frame(width: w, height: height)
            .background {
                switch style {
                case .glass:
                    shape.fill(Color.primary.opacity(0.07))
                        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                case .flat:
                    shape.fill(Color.primary.opacity(0.13))
                case .bare:
                    EmptyView()
                }
            }
            .contentShape(shape)
    }
}

extension View {
    /// Applies a widget's own options (Size and Style) to everything inside.
    func widgetOptions(_ item: DockItem) -> some View {
        environment(\.widgetWidthRatio, item.widgetWidthRatio)
            .environment(\.widgetLook, item.widgetLook)
    }

    /// The dock's part of a card's look: padding inside it and a corner radius that follows the bar's.
    func widgetCard(inset: CGFloat, corner: CGFloat?) -> some View {
        environment(\.widgetInset, inset).environment(\.widgetCorner, corner)
    }
}

// MARK: - Customise popover

/// Right-click a widget → Customise…: big, clear controls that apply as you click.
struct WidgetCustomiseView: View {
    let itemID: UUID
    let accent: Color
    let themeTiles: Bool
    @ObservedObject private var store = Store.shared

    private static let hourWidgets: Set<WidgetKind> = [.pixelClock, .overlapClock, .ringClock, .binaryClock]

    var body: some View {
        if let loc = store.locate(itemID) {
            let item = store.config.profiles[loc.profile].items[loc.item]
            let kind = item.widget ?? .clock
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: kind.symbol).font(.title3).foregroundStyle(accent)
                    Text("Customise \(kind.title)").font(.headline)
                    Spacer(minLength: 0)
                }
                if item.supportsWidgetSize {
                    section("Size") {
                        segmented(WidgetSizeTier.allCases, selected: item.widgetSizeTier) { t in
                            store.setItemOption(itemID, "wsize", t == .wide ? nil : t.rawValue)
                        }
                    }
                }
                section("Style") {
                    segmented(WidgetLook.allCases, selected: item.widgetLook ?? (themeTiles ? .glass : .bare)) { l in
                        store.setItemOption(itemID, "wlook", l.rawValue)
                    }
                }
                section("Accent colour") { swatches(item) }
                Toggle("Show name on hover", isOn: Binding(
                    get: { item.widgetTitleOverride ?? Self.defaultShowsTitle(kind) },
                    set: { store.setItemOption(itemID, "wtitle", $0 ? "1" : "0") }))
                    .toggleStyle(.switch).controlSize(.regular)
                if Self.hourWidgets.contains(kind) {
                    Toggle("24-hour time", isOn: Binding(
                        get: { NW5Clock.use24h(item.config ?? [:]) },
                        set: { store.setItemOption(itemID, "hours", $0 ? nil : "12") }))
                        .toggleStyle(.switch).controlSize(.regular)
                }
                HStack {
                    Spacer()
                    Button("Reset") { store.resetWidgetOptions(itemID) }
                        .disabled(!item.hasWidgetCustomisation)
                }
            }
            .padding(18)
            .frame(width: 320)
        } else {
            Text("This widget is gone.").padding(18)
        }
    }

    /// Widgets that already show their own text don't need a name over them.
    static func defaultShowsTitle(_ k: WidgetKind) -> Bool {
        k == .trash || k == .screenshot || k == .darkMode || k == .clipboard || k == .volume || k == .water || k.spec?.hoverLabel == true
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            content()
        }
    }

    private func segmented<T: Identifiable & Equatable>(_ all: [T], selected: T, pick: @escaping (T) -> Void) -> some View where T: RawRepresentable, T.RawValue == String {
        HStack(spacing: 6) {
            ForEach(all) { v in
                let on = v == selected
                Button { pick(v) } label: {
                    Text(label(v))
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(on ? accent.opacity(0.25) : Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(on ? accent : Color.clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func label<T: RawRepresentable>(_ v: T) -> String where T.RawValue == String {
        if let l = v as? WidgetLook { return l.title }
        if let s = v as? WidgetSizeTier { return s.title }
        return v.rawValue
    }

    private func swatches(_ item: DockItem) -> some View {
        let hex = item.config?["tint"]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(DETintPicker.presets, id: \.self) { h in
                    Button { store.setItemOption(itemID, "tint", h) } label: {
                        Circle().fill(deColor(h) ?? .gray)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.18)))
                            .padding(3)
                            .overlay(Circle().strokeBorder(hex?.uppercased() == h ? Color.primary.opacity(0.85) : Color.clear, lineWidth: 2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(h)
                }
            }
            Button { store.setItemOption(itemID, "tint", nil) } label: {
                HStack(spacing: 6) {
                    Image(systemName: hex == nil ? "checkmark.circle.fill" : "circle").foregroundStyle(hex == nil ? accent : .secondary)
                    Text("Match theme")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
