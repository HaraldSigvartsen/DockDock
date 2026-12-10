import AppKit
import SwiftUI

// MARK: - Color

struct RGBA: Codable, Equatable, Hashable {
    var r: Double, g: Double, b: Double, a: Double

    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(hex: UInt32, a: Double = 1) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, a)
    }

    init(_ c: Color) {
        let ns = NSColor(c).usingColorSpace(.sRGB) ?? .black
        self.init(Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent), Double(ns.alphaComponent))
    }

    /// "#RRGGBB", "RRGGBB", "#RGB" or "#RRGGBBAA"; nil when it isn't a hex colour.
    init?(hexString: String) {
        var h = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        if h.count == 8 {
            self.init(hex: UInt32(v >> 8), a: Double(v & 0xFF) / 255)
        } else {
            self.init(hex: UInt32(v))
        }
    }

    /// "#RRGGBB" (alpha is dropped).
    var hexString: String {
        func c(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    func with(alpha: Double) -> RGBA { RGBA(r, g, b, alpha) }
}

// MARK: - Theme

enum BackgroundKind: String, Codable, CaseIterable, Identifiable {
    case liquidGlass, glass, solid, gradient, transparent
    var id: String { rawValue }
    var title: String {
        switch self {
        case .liquidGlass: return "Liquid Glass"
        case .glass: return "Frosted Glass"
        case .solid: return "Solid"
        case .gradient: return "Gradient"
        case .transparent: return "Transparent"
        }
    }
}

enum IconMode: String, Codable, CaseIterable, Identifiable {
    case original, monochrome, tinted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Original"
        case .monochrome: return "Monochrome"
        case .tinted: return "Tinted"
        }
    }
}

/// A mask that gives every icon the same outline (inside Apple's icon grid, so sizes match the originals).
enum IconShape: String, Codable, CaseIterable, Identifiable {
    case original, rounded, circle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Original"
        case .rounded: return "Rounded"
        case .circle: return "Circle"
        }
    }
}

enum IconShadowStyle: String, Codable, CaseIterable, Identifiable {
    case none, soft, strong, glow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "None"
        case .soft: return "Soft"
        case .strong: return "Strong"
        case .glow: return "Glow"
        }
    }
}

enum TextScheme: String, Codable, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct Theme: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = "Custom Theme"
    var background: BackgroundKind = .liquidGlass
    var color1 = RGBA(1, 1, 1, 0)
    var color2 = RGBA(0, 0, 0, 0.3)
    var showBorder: Bool = true
    var borderColor = RGBA(1, 1, 1, 0.25)
    var borderWidth: Double = 0.5
    var cornerRadius: Double = 0.32
    var shadow: Bool = true
    var iconMode: IconMode = .original
    var iconTint = RGBA(1, 1, 1)
    var iconOpacity: Double = 1
    /// Applied on top of the icon style: 0 = grey, 1 = unchanged, 2 = vivid.
    var iconSaturation: Double = 1
    /// Applied on top of the icon style: -0.5 … 0.5, 0 = unchanged.
    var iconBrightness: Double = 0
    /// Kept for older versions of the app; `iconShadowStyle` is what's drawn.
    var iconShadow: Bool = false
    var iconShadowStyle: IconShadowStyle = .none { didSet { iconShadow = iconShadowStyle != .none } }
    var iconShape: IconShape = .original
    /// A faint mirror image of each icon on the bar, towards the screen edge.
    var iconReflection: Bool = false
    var autoIndicator: Bool = true
    var indicatorColor = RGBA(1, 1, 1, 0.85)
    var accent = RGBA(hex: 0x0A84FF)
    var text: TextScheme = .auto
    var tileBackgrounds: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { c.lenient(k, d) }   // counts what it can't read, so the loader backs the file up
        let d = Theme()
        id = v(.id, d.id); name = v(.name, d.name); background = v(.background, d.background)
        color1 = v(.color1, d.color1); color2 = v(.color2, d.color2)
        showBorder = v(.showBorder, d.showBorder)
        borderColor = v(.borderColor, d.borderColor); borderWidth = v(.borderWidth, d.borderWidth)
        cornerRadius = v(.cornerRadius, d.cornerRadius); shadow = v(.shadow, d.shadow)
        iconMode = v(.iconMode, d.iconMode); iconTint = v(.iconTint, d.iconTint)
        iconOpacity = v(.iconOpacity, d.iconOpacity); iconShadow = v(.iconShadow, d.iconShadow)
        iconShadowStyle = v(.iconShadowStyle, iconShadow ? .soft : .none)
        iconShadow = iconShadowStyle != .none
        iconShape = v(.iconShape, d.iconShape); iconReflection = v(.iconReflection, d.iconReflection)
        iconSaturation = v(.iconSaturation, d.iconSaturation); iconBrightness = v(.iconBrightness, d.iconBrightness)
        autoIndicator = v(.autoIndicator, d.autoIndicator); indicatorColor = v(.indicatorColor, d.indicatorColor)
        accent = v(.accent, d.accent); text = v(.text, d.text); tileBackgrounds = v(.tileBackgrounds, d.tileBackgrounds)
        // Old configs store a copy of a built-in theme with its former Norwegian name; use the current preset name.
        if let preset = Theme.presets.first(where: { $0.id == id }) { name = preset.name }
    }

    var isPreset: Bool { id.hasPrefix("preset.") }

    static let presets: [Theme] = {
        func t(_ id: String, _ name: String, _ f: (inout Theme) -> Void) -> Theme {
            var th = Theme(); th.id = "preset." + id; th.name = name; f(&th); return th
        }
        return [
            t("liquid", "Liquid Glass") { _ in },
            t("clear", "Transparent") {
                $0.background = .transparent; $0.borderWidth = 0; $0.shadow = false
                $0.iconShadowStyle = .soft; $0.tileBackgrounds = false
            },
            t("frostlight", "Frost Light") {
                $0.background = .glass; $0.text = .light; $0.color1 = RGBA(1, 1, 1, 0.35)
                $0.borderColor = RGBA(1, 1, 1, 0.7)
            },
            t("frostdark", "Frost Dark") {
                $0.background = .glass; $0.text = .dark; $0.color1 = RGBA(0, 0, 0, 0.25)
                $0.borderColor = RGBA(1, 1, 1, 0.14)
            },
            t("midnight", "Midnight") {
                $0.background = .solid; $0.text = .dark; $0.color1 = RGBA(hex: 0x0E1222, a: 0.94)
                $0.borderColor = RGBA(hex: 0x5B8CFF, a: 0.35); $0.accent = RGBA(hex: 0x5B8CFF)
                $0.autoIndicator = false; $0.indicatorColor = RGBA(hex: 0x7EA6FF)
            },
            t("mono", "Monochrome") {
                $0.background = .glass; $0.text = .dark; $0.color1 = RGBA(0, 0, 0, 0.35)
                $0.iconMode = .monochrome; $0.accent = RGBA(0.85, 0.85, 0.85)
                $0.borderColor = RGBA(1, 1, 1, 0.12)
            },
            t("neon", "Neon") {
                $0.background = .solid; $0.text = .dark; $0.color1 = RGBA(hex: 0x07070F, a: 0.92)
                $0.borderColor = RGBA(hex: 0x00F0FF, a: 0.9); $0.borderWidth = 1.5
                $0.accent = RGBA(hex: 0xFF2BD6); $0.autoIndicator = false; $0.indicatorColor = RGBA(hex: 0x00F0FF)
            },
            t("fjord", "Fjord") {
                $0.background = .gradient; $0.text = .dark
                $0.color1 = RGBA(hex: 0x0F3443, a: 0.95); $0.color2 = RGBA(hex: 0x34E89E, a: 0.85)
                $0.borderColor = RGBA(1, 1, 1, 0.18); $0.iconMode = .tinted; $0.iconTint = RGBA(hex: 0xD8FFF0)
                $0.accent = RGBA(hex: 0x34E89E)
            },
            t("sunset", "Sunset") {
                $0.background = .gradient; $0.text = .light
                $0.color1 = RGBA(hex: 0xFF7E5F, a: 0.92); $0.color2 = RGBA(hex: 0xFEB47B, a: 0.92)
                $0.borderColor = RGBA(1, 1, 1, 0.45); $0.accent = RGBA(hex: 0xC2410C)
                $0.autoIndicator = false; $0.indicatorColor = RGBA(1, 1, 1, 0.95)
            },
            t("paper", "Paper") {
                $0.background = .solid; $0.text = .light; $0.color1 = RGBA(hex: 0xF7F5F0, a: 0.97)
                $0.borderColor = RGBA(0, 0, 0, 0.08); $0.accent = RGBA(hex: 0x1F2937)
            },
        ]
    }()
}

// MARK: - Rendering

struct ThemedBackground: View {
    let theme: Theme
    let radius: CGFloat
    var withinWindow = false
    /// The bar runs top-to-bottom (left/right docks): gradients follow it.
    var vertical = false
    /// System Settings → Accessibility → Display → Reduce transparency: blur and glass give way to a plain surface.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        fill(shape)
            .overlay {
                if theme.showBorder && theme.borderWidth > 0 {
                    shape.strokeBorder(theme.borderColor.color, lineWidth: theme.borderWidth)
                }
            }
            .shadow(color: .black.opacity(theme.shadow ? 0.22 : 0), radius: theme.shadow ? 10 : 0, y: theme.shadow ? 3 : 0)
    }

    @ViewBuilder private func fill(_ shape: RoundedRectangle) -> some View {
        switch theme.background {
        case .liquidGlass where reduceTransparency, .glass where reduceTransparency:
            shape.fill(scheme == .dark ? Color(white: 0.17) : Color(white: 0.95))
                .overlay(shape.fill(theme.color1.color))
        case .liquidGlass where OffscreenRender.active, .glass where OffscreenRender.active:
            // ImageRenderer can't draw blur: a light frosted stand-in for README images.
            shape.fill(Color.white.opacity(0.16))
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                                   startPoint: .top, endPoint: .bottom)))
                .overlay(shape.fill(theme.color1.color))
        case .liquidGlass:
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(theme.color1.a > 0.01 ? .regular.tint(theme.color1.color) : .regular, in: shape)
            } else {
                VisualEffectBlur(material: .hudWindow, appearance: nil, withinWindow: withinWindow).clipShape(shape)
            }
        case .glass:
            VisualEffectBlur(material: .hudWindow, appearance: appearance, withinWindow: withinWindow).clipShape(shape)
                .overlay(shape.fill(theme.color1.color))
        case .solid:
            shape.fill(theme.color1.color)
        case .gradient:
            shape.fill(LinearGradient(colors: [theme.color1.color, theme.color2.color],
                                      startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing))
        case .transparent:
            shape.fill(Color.black.opacity(0.001))
        }
    }

    private var appearance: NSAppearance? {
        switch theme.text {
        case .auto: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let appearance: NSAppearance?
    var withinWindow = false
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = withinWindow ? .withinWindow : .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.appearance = appearance
    }
}

/// One item's own look on top of its dock's theme (from the item's `config`).
struct IconStyle: Equatable {
    var tint: RGBA?
    /// Multiplies the theme's saturation (1 = unchanged).
    var saturation: Double = 1
    /// Added to the theme's brightness (0 = unchanged).
    var brightness: Double = 0
}

extension View {
    /// The theme's icon style. `tint` (an item's own colour) tints just this icon, keeping its shading
    /// like the Tinted style. The theme's saturation and brightness apply on top of either.
    func themedIcon(_ t: Theme, tint: RGBA? = nil) -> some View {
        themedIcon(t, style: IconStyle(tint: tint))
    }

    /// The theme's icon style plus an item's own tint, saturation and brightness; then the theme's shape,
    /// opacity and shadow.
    func themedIcon(_ t: Theme, style: IconStyle) -> some View {
        let mode: IconMode = style.tint != nil ? .tinted : t.iconMode
        return saturation(mode == .original ? 1 : 0)
            .brightness(mode == .tinted ? 0.08 : 0)
            .colorMultiply(mode == .tinted ? (style.tint ?? t.iconTint).color : .white)
            .saturation(min(3, max(0, t.iconSaturation * style.saturation)))
            .brightness(min(0.8, max(-0.8, t.iconBrightness + style.brightness)))
            .modifier(IconShapeModifier(shape: t.iconShape))
            .opacity(t.iconOpacity)
            .modifier(IconShadowModifier(style: t.iconShadowStyle, accent: t.accent.color))
    }

    /// A faint mirror image towards the screen edge (`side`), fading out over `length` points.
    func iconReflection(_ on: Bool, side: Edge, length: CGFloat) -> some View {
        modifier(IconReflectionModifier(on: on, side: side, length: length))
    }

    func themeScheme(_ t: Theme) -> some View { modifier(SchemeModifier(scheme: t.text.colorScheme)) }
}

struct SchemeModifier: ViewModifier {
    let scheme: ColorScheme?
    func body(content: Content) -> some View {
        if let scheme { content.environment(\.colorScheme, scheme) } else { content }
    }
}

// MARK: - Icon shape, shadow and reflection

/// Apple's icon grid: the icon body is 824 of 1024 points, centred.
struct IconMask: Shape {
    let shape: IconShape
    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: rect.width * 100 / 1024, dy: rect.height * 100 / 1024)
        switch shape {
        case .circle: return Path(ellipseIn: body)
        case .rounded, .original:
            return RoundedRectangle(cornerRadius: body.width * 0.2237, style: .continuous).path(in: body)
        }
    }
}

struct IconShapeModifier: ViewModifier {
    let shape: IconShape
    func body(content: Content) -> some View {
        if shape == .original {
            content
        } else {
            content
                // A light plate fills the outline behind icons that don't cover it (older, irregular icons),
                // inset a hair so it never shows as a rim around the ones that do.
                .background(IconMask(shape: shape).inset(by: 0.75).fill(Color(white: 0.94)))
                .clipShape(IconMask(shape: shape))
        }
    }
}

extension IconMask: InsettableShape {
    func inset(by amount: CGFloat) -> some InsettableShape { InsetIconMask(shape: shape, amount: amount) }
}

struct InsetIconMask: InsettableShape {
    let shape: IconShape
    var amount: CGFloat
    func path(in rect: CGRect) -> Path { IconMask(shape: shape).path(in: rect.insetBy(dx: amount, dy: amount)) }
    func inset(by more: CGFloat) -> some InsettableShape { InsetIconMask(shape: shape, amount: amount + more) }
}

struct IconShadowModifier: ViewModifier {
    let style: IconShadowStyle
    let accent: Color
    func body(content: Content) -> some View {
        switch style {
        case .none: content
        case .soft: content.shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)
        case .strong:
            content
                .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
                .shadow(color: .black.opacity(0.45), radius: 7, y: 4)
        case .glow:
            content
                .shadow(color: accent.opacity(0.9), radius: 4)
                .shadow(color: accent.opacity(0.55), radius: 10)
        }
    }
}

struct IconReflectionModifier: ViewModifier {
    let on: Bool
    let side: Edge
    /// How far past the icon's visible edge the reflection fades out.
    let length: CGFloat

    func body(content: Content) -> some View {
        if on {
            content.overlay {
                GeometryReader { geo in
                    let horizontal = side == .leading || side == .trailing
                    let extent = max(1, horizontal ? geo.size.width : geo.size.height)
                    // Icons sit inside Apple's grid with an empty margin; mirror about the visible edge, not the frame.
                    let margin = extent * 100 / 1024
                    let shift = extent - 2 * margin
                    let startAt = margin / extent
                    let endAt = min(1, (margin + max(1, length)) / extent)
                    content
                        .scaleEffect(x: horizontal ? -1 : 1, y: horizontal ? 1 : -1)
                        .mask(LinearGradient(stops: [.init(color: .black.opacity(0.36), location: 0),
                                                     .init(color: .black.opacity(0.36), location: startAt),
                                                     .init(color: .clear, location: endAt)],
                                             startPoint: start, endPoint: end))
                        .offset(x: side == .leading ? -shift : side == .trailing ? shift : 0,
                                y: side == .bottom ? shift : side == .top ? -shift : 0)
                }
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }

    /// The gradient starts where the reflection touches the icon.
    private var start: UnitPoint {
        switch side {
        case .bottom: return .top
        case .top: return .bottom
        case .leading: return .trailing
        case .trailing: return .leading
        }
    }
    private var end: UnitPoint {
        switch side {
        case .bottom: return .bottom
        case .top: return .top
        case .leading: return .leading
        case .trailing: return .trailing
        }
    }
}
