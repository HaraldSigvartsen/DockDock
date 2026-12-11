import AppKit
import SwiftUI

// MARK: - Accessibility settings and VoiceOver

/// What the Accessibility settings in System Settings ask of the dock.
enum DockMotion {
    /// Reduce Motion: the dock fades in and out instead of sliding, icons don't bounce, items don't glide into place.
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The show/hide animation in use: Reduce Motion turns every kind into a plain fade.
    static func showAnimation(_ a: ShowAnimation, reduceMotion: Bool) -> ShowAnimation { reduceMotion ? .fade : a }

    /// The animation for showing or hiding a dock; `bounce` only matters for the springy slide.
    static func showCurve(speed: Double, slide: Bool) -> Animation {
        let s = min(4, max(0.2, speed))
        return reduced ? .easeOut(duration: 0.15 / s) : .spring(duration: 0.3 / s, bounce: slide ? 0.12 : 0)
    }
}

/// A dock item for VoiceOver: one button with a spoken name (and what it is doing), pressed with the usual action.
struct DockAccessible: ViewModifier {
    let label: String
    var hint: String?
    var value: String?
    var press: (() -> Void)?

    func body(content: Content) -> some View {
        let base = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint(hint ?? "")
            .accessibilityValue(value ?? "")
            .accessibilityAddTraits(.isButton)
        if let press { base.accessibilityAction(.default) { press() } } else { base }
    }
}

extension View {
    func dockAccessible(_ label: String, hint: String? = nil, value: String? = nil, press: (() -> Void)? = nil) -> some View {
        modifier(DockAccessible(label: label, hint: hint, value: value, press: press))
    }
}

// MARK: - Hover labels at the ends of the panel

/// Where the label of the item under the pointer sits along the bar, so it can be kept inside the panel.
struct LabelClamp: Equatable {
    /// The item's centre along the main axis, in panel coordinates.
    var center: CGFloat
    /// The panel's length along the main axis.
    var length: CGFloat
    var vertical: Bool
}

private struct LabelClampKey: EnvironmentKey { static let defaultValue: LabelClamp? = nil }

extension EnvironmentValues {
    /// Set on the item under the pointer; nil elsewhere (and in the Settings replica, where labels have room).
    var labelClamp: LabelClamp? {
        get { self[LabelClampKey.self] }
        set { self[LabelClampKey.self] = newValue }
    }
}

enum LabelFit {
    /// Widest a label pill gets; longer names are cut with an ellipsis.
    static let maxWidth: CGFloat = 240
    /// Horizontal padding inside the pill, and its height.
    static let padding: CGFloat = 20
    static let height: CGFloat = 26
    /// Room kept between the label and the panel's ends.
    static let margin: CGFloat = 6

    /// The text as the label draws it (12 pt medium).
    static func textWidth(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .medium) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    /// The pill's width for `text`, capped.
    static func pillWidth(_ text: String) -> CGFloat { min(maxWidth, textWidth(text) + padding) }

    /// How far to slide a label of `extent` points, centred on `center`, along the bar so that it stays between
    /// `margin` and `length - margin`. 0 when it fits where it is (or the panel is too short to matter).
    static func shift(center: CGFloat, extent: CGFloat, length: CGFloat) -> CGFloat {
        let lo = center - extent / 2, hi = center + extent / 2
        if extent + margin * 2 >= length { return length / 2 - center }
        if lo < margin { return margin - lo }
        if hi > length - margin { return length - margin - hi }
        return 0
    }
}
