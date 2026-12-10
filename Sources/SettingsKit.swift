import AppKit
import SwiftUI

// The building blocks every Settings page is made of, so they all share one rhythm: one spacing scale, one card
// style, one section label, one row (a title, at most a short second line, a control on the right) and one way
// to tuck long explanations away (an (i) button that opens a popover, also the tooltip) or rarely used knobs
// (an "Advanced" disclosure at the bottom of a card).

/// The spacing scale and sizes of the Settings window.
enum SK {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 24
    /// Content never stretches wider than this, however wide the window gets.
    static let pageWidth: CGFloat = 640
    static let radius: CGFloat = 14
    /// Width of a slider in a row, and of the value beside it.
    static let slider: CGFloat = 200
    static let sliderValue: CGFloat = 52
}

// MARK: - Contrast

extension RGBA {
    /// WCAG relative luminance (0 black ... 1 white).
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio against another luminance (1 ... 21).
    func contrast(withLuminance other: Double) -> Double {
        let a = luminance, b = other
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Text on a fill of this colour: white (as on the system accent), or black when white would be hard to read.
    var readableText: Color { contrast(withLuminance: 1) >= 3 ? .white : .black }

    /// The colour Settings tints its controls with: the dock's accent, unless that is too faint on the window
    /// (a light grey accent on white, a dark one on a dark window), when the system accent takes over.
    func settingsTint(dark: Bool) -> Color {
        contrast(withLuminance: dark ? 0.02 : 1) >= 3 ? color : .accentColor
    }
}

// MARK: - Flow

/// Lays its children out left to right and wraps to a new row when the next one doesn't fit (chips, tags), so a long
/// list of them never squeezes each one narrower.
struct FlowLayout: Layout {
    var spacing: CGFloat = SK.s2
    var rowSpacing: CGFloat = SK.s2

    /// The frames of the children for a given width, and the size they fill.
    static func arrange(sizes: [CGSize], width: CGFloat, spacing: CGFloat, rowSpacing: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in sizes {
            if x > 0, x + s.width > width { x = 0; y += rowH + rowSpacing; rowH = 0 }
            frames.append(CGRect(x: x, y: y, width: s.width, height: s.height))
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, s.height)
        }
        return (frames, CGSize(width: maxX, height: sizes.isEmpty ? 0 : y + rowH))
    }

    private func sizes(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { v in
            let s = v.sizeThatFits(.unspecified)
            return CGSize(width: min(s.width, width), height: s.height)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        return Self.arrange(sizes: sizes(subviews, width: w), width: w, spacing: spacing, rowSpacing: rowSpacing).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sz = sizes(subviews, width: bounds.width)
        let a = Self.arrange(sizes: sz, width: bounds.width, spacing: spacing, rowSpacing: rowSpacing)
        for (v, f) in zip(subviews, a.frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }
}

// MARK: - Card

/// A group of rows under one small label. `accessory` sits at the right of the label (a button, a count).
struct Card<Content: View, Accessory: View>: View {
    var title: String?
    var accessory: Accessory
    var content: Content

    init(title: String? = nil, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .center) {
                    if let title { SectionHeader(text: title) }
                    Spacer(minLength: SK.s2)
                    accessory
                }
                .padding(.bottom, SK.s2)
                .padding(.horizontal, SK.s1)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, SK.s3 + 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: SK.radius, style: .continuous).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: SK.radius, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}

extension Card where Accessory == EmptyView {
    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

struct SectionHeader: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
    }
}

// MARK: - Info

/// A small (i) that explains a setting in a popover (and as a tooltip), so rows stay one line.
struct InfoTip: View {
    let text: String
    @StateObject private var open = StackFlag()

    var body: some View {
        Button { open.on.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(text)
        .accessibilityLabel("More information")
        .accessibilityHint(text)
        .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 250, alignment: .leading)
                .padding(SK.s3)
        }
    }
}

// MARK: - Rows

/// A title with at most a short second line, an optional (i), and the control on the right.
struct Row<Control: View>: View {
    let title: String
    var subtitle: String?
    var info: String?
    var last = false
    @ViewBuilder var control: Control
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: SK.s3) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title)
                        if let info { InfoTip(text: info) }
                    }
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: SK.s3)
                control
            }
            .padding(.vertical, 9)
            if !last { Divider().opacity(0.6) }
        }
    }
}

/// An on/off row.
struct ToggleRow: View {
    let title: String
    var subtitle: String?
    var info: String?
    var last = false
    let isOn: Binding<Bool>
    var body: some View {
        Row(title: title, subtitle: subtitle, info: info, last: last) {
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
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
    var info: String? = nil
    var body: some View {
        Row(title: title, subtitle: subtitle, info: info, last: last) {
            HStack(spacing: SK.s2) {
                Slider(value: $value, in: range, step: step) { Text(title) }
                    .labelsHidden()
                    .accessibilityValue(format(value))
                    .frame(width: SK.slider)
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: SK.sliderValue, alignment: .trailing)
            }
        }
    }
}

/// A small label over a control, for controls that sit side by side with a picture (not in a Row).
struct Field<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: SK.s1 + 2) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            content
        }
    }
}

// MARK: - Advanced

/// Which "Advanced" groups are open. Kept for the session, so a page you come back to looks as you left it.
final class SettingsDisclosure: ObservableObject {
    static let shared = SettingsDisclosure()
    @Published var open: Set<String> = []
    /// Snapshot runs with `--advanced` show every group open.
    let forceOpen = CommandLine.arguments.contains("--advanced")

    func isOpen(_ id: String) -> Bool { forceOpen || open.contains(id) }
    func toggle(_ id: String) {
        if open.contains(id) { open.remove(id) } else { open.insert(id) }
    }
}

/// The rarely used rows of a card, folded away. Put it last in the card; the row above it is `last: true`.
struct AdvancedGroup<Content: View>: View {
    let id: String
    @ViewBuilder var content: Content
    @ObservedObject var ui = SettingsDisclosure.shared

    var body: some View {
        let open = ui.isOpen(id)
        VStack(alignment: .leading, spacing: 0) {
            Divider().opacity(0.6)
            Button {
                withAnimation(.easeOut(duration: 0.18)) { ui.toggle(id) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text("Advanced").font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content }
        }
    }
}

// MARK: - Visual controls

/// A tiny screen with four clickable edges and a centre for a floating dock: the Position picker.
struct EdgePicker: View {
    @Binding var edge: DockEdge
    var accent: Color

    private let w: CGFloat = 164, h: CGFloat = 104

    var body: some View {
        ZStack {
            Wallpaper().clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.18))
            VStack(spacing: 0) {
                zone(.top).frame(height: 30)
                HStack(spacing: 0) {
                    zone(.left).frame(width: 34)
                    zone(.floating)
                    zone(.right).frame(width: 34)
                }
                zone(.bottom).frame(height: 30)
            }
        }
        .frame(width: w, height: h)
        .animation(.easeOut(duration: 0.15), value: edge)
        .accessibilityElement(children: .contain)
    }

    private func zone(_ e: DockEdge) -> some View {
        let on = edge == e
        return Button { edge = e } label: {
            ZStack {
                Color.clear
                bar(e, on: on)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(e.title)
        .accessibilityLabel(e.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func bar(_ e: DockEdge, on: Bool) -> some View {
        let fill = on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.42))
        let ring = on ? accent.opacity(0.9) : Color.clear
        switch e {
        case .top, .bottom:
            Capsule().fill(fill).frame(width: 64, height: 9)
                .overlay(Capsule().strokeBorder(ring, lineWidth: 2))
                .frame(maxHeight: .infinity, alignment: e == .top ? .top : .bottom)
                .padding(e == .top ? .top : .bottom, 5)
        case .left, .right:
            Capsule().fill(fill).frame(width: 9, height: 42)
                .overlay(Capsule().strokeBorder(ring, lineWidth: 2))
                .frame(maxWidth: .infinity, alignment: e == .left ? .leading : .trailing)
                .padding(e == .left ? .leading : .trailing, 5)
        case .floating:
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill).frame(width: 38, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(ring, lineWidth: 2))
        }
    }
}

/// The four size presets as little docks of growing icons.
struct SizeChips: View {
    let selection: DockSizePreset
    let choose: (DockSizePreset) -> Void
    var accent: Color

    var body: some View {
        HStack(spacing: SK.s2) {
            ForEach(DockSizePreset.presets + (selection == .custom ? [.custom] : [])) { p in
                let on = p == selection
                Button { if p != .custom { choose(p) } } label: {
                    VStack(spacing: 5) {
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(0..<3, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(on ? accent : Color.primary.opacity(0.35))
                                    .frame(width: glyph(p), height: glyph(p))
                            }
                        }
                        .frame(height: 26, alignment: .bottom)
                        Text(p.title).font(.system(size: 11, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.primary : Color.secondary)
                    }
                    .frame(width: 66, height: 56)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(on ? accent.opacity(0.14) : Color.primary.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(on ? accent : Color.primary.opacity(0.08), lineWidth: on ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(p.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func glyph(_ p: DockSizePreset) -> CGFloat {
        switch p {
        case .small: return 8
        case .medium: return 11
        case .large: return 14
        case .huge: return 18
        case .custom: return 12
        }
    }
}

/// Several on/off choices as a grid of checkbox chips (2 to 3 columns), instead of a tall list of switches.
struct ToggleGrid<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    var help: (Item) -> String? = { _ in nil }
    let isOn: (Item) -> Bool
    let set: (Item, Bool) -> Void
    var columns = 3

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SK.s2), count: columns), spacing: SK.s2) {
            ForEach(items) { item in
                let on = isOn(item)
                Button { set(item, !on) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13))
                            .foregroundStyle(on ? Color.accentColor : Color.secondary)
                        Text(title(item)).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(on ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(on ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(help(item) ?? title(item))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, SK.s3)
    }
}
