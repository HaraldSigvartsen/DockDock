import AppKit
import SwiftUI

// The building blocks every Settings page is made of: one spacing scale, one card style, one section title, one row
// (a title, at most a short second line, a control on the right). Explanations are on demand: a row's `info` is its
// tooltip, and the card lists all of them behind a single help button.

/// The spacing scale and sizes of the Settings window.
enum SK {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 24
    /// Content never stretches wider than this, however wide the window gets.
    static let pageWidth: CGFloat = 640
    static let radius: CGFloat = 10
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

/// A value that lives as long as its view (the `@State` macro is not available to this build).
final class StateBox<T>: ObservableObject {
    @Published var value: T
    init(_ value: T) { self.value = value }
}

// MARK: - Card

/// One row's explanation, collected by its card.
struct RowHelp: Equatable {
    let title: String
    let text: String
}

struct RowHelpKey: PreferenceKey {
    static var defaultValue: [RowHelp] = []
    static func reduce(value: inout [RowHelp], nextValue: () -> [RowHelp]) { value += nextValue() }
}

/// A group of rows under a title. `accessory` sits at the right of the title (a button, a count). When any row
/// has an `info`, a single help button after the title lists them all.
struct Card<Content: View, Accessory: View>: View {
    var title: String?
    var accessory: Accessory
    var content: Content
    @StateObject private var helps = StateBox<[RowHelp]>([])

    init(title: String? = nil, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if title != nil || Accessory.self != EmptyView.self || !helps.value.isEmpty {
                HStack(alignment: .center, spacing: SK.s2) {
                    if let title { SectionHeader(text: title) }
                    if !helps.value.isEmpty { HelpButton(helps: helps.value) }
                    Spacer(minLength: SK.s2)
                    accessory
                }
                .padding(.bottom, SK.s2)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, SK.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: SK.radius, style: .continuous).fill(Color.primary.opacity(0.04)))
                .onPreferenceChange(RowHelpKey.self) { helps.value = $0 }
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
        Text(text).font(.system(size: 13, weight: .semibold))
    }
}

// MARK: - Help

/// The one help button of a card: a popover with each row's explanation.
struct HelpButton: View {
    let helps: [RowHelp]
    @StateObject private var open = StateBox(false)

    var body: some View {
        Button { open.value.toggle() } label: {
            Image(systemName: "questionmark.circle").font(.system(size: 13)).foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("What these settings do")
        .accessibilityLabel("What these settings do")
        .popover(isPresented: Binding(get: { open.value }, set: { open.value = $0 }), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: SK.s3) {
                ForEach(helps, id: \.title) { h in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.title).font(.system(size: 12, weight: .semibold))
                        Text(h.text).font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(width: 280, alignment: .leading)
            .padding(SK.s4)
        }
    }
}

/// A help button with its own text, for a card whose rows are not `Row`s.
struct InfoTip: View {
    let text: String
    var body: some View { HelpButton(helps: [RowHelp(title: "About this", text: text)]) }
}

// MARK: - Rows

/// A title with at most a short second line and the control on the right. `info` is the hover tooltip and is
/// listed in the card's help popover.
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
                    Text(title)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .help(info ?? "")
                Spacer(minLength: SK.s3)
                control
            }
            .padding(.vertical, SK.s2 + 2)
            if !last { RowSeparator() }
        }
        .preference(key: RowHelpKey.self, value: info.map { [RowHelp(title: title, text: $0)] } ?? [])
    }
}

/// The thin line between two rows.
struct RowSeparator: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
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

    /// The value rounded to the step. The slider itself is continuous: a stepped one draws a tick mark per step.
    static func snapped(_ v: Double, range: ClosedRange<Double>, step: Double) -> Double {
        guard step > 0 else { return v }
        let n = ((v - range.lowerBound) / step).rounded()
        return min(range.upperBound, max(range.lowerBound, range.lowerBound + n * step))
    }

    var body: some View {
        Row(title: title, subtitle: subtitle, info: info, last: last) {
            HStack(spacing: SK.s2) {
                Slider(value: Binding(get: { value }, set: { value = Self.snapped($0, range: range, step: step) }), in: range) { Text(title) }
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

// MARK: - Show more

/// Which "Show more" groups are open. Kept for the session, so a page you come back to looks as you left it.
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

/// Rows that almost nobody needs, folded away. Put it last in the card; the row above it is `last: true`.
struct AdvancedGroup<Content: View>: View {
    let id: String
    @ViewBuilder var content: Content
    @ObservedObject var ui = SettingsDisclosure.shared

    var body: some View {
        let open = ui.isOpen(id)
        VStack(alignment: .leading, spacing: 0) {
            RowSeparator()
            Button {
                withAnimation(.easeOut(duration: 0.18)) { ui.toggle(id) }
            } label: {
                HStack(spacing: 6) {
                    Text(open ? "Show less" : "Show more")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                    Spacer()
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.vertical, SK.s2 + 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content }
        }
    }
}

// MARK: - Checkbox grid

/// Several on/off choices as native checkboxes in 2 to 3 columns, instead of a tall list of switches.
struct ToggleGrid<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    var help: (Item) -> String? = { _ in nil }
    let isOn: (Item) -> Bool
    let set: (Item, Bool) -> Void
    var columns = 3

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: columns),
                  alignment: .leading, spacing: SK.s3) {
            ForEach(items) { item in
                Toggle(title(item), isOn: Binding(get: { isOn(item) }, set: { set(item, $0) }))
                    .toggleStyle(.checkbox)
                    .lineLimit(1)
                    .help(help(item) ?? title(item))
            }
        }
        .padding(.vertical, SK.s3)
    }
}
