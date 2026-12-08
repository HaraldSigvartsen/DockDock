import AppKit
import SwiftUI

/// Contract for add-on widgets (one file per widget group in `Sources/Widgets/`).
///
/// Each widget is a SwiftUI `View` with an initializer `init(ctx: WidgetContext)`.
/// Optional companions, also taking `ctx`:
///   - `<Name>Popover(ctx:)`  – content shown in a popover when the widget calls `ctx.openPopover()`
///   - `<Name>Menu(ctx:)`     – extra context-menu items (Buttons / Menus / Dividers only)
struct WidgetContext {
    /// The dock item. `item.id` is stable per widget instance; use it to key per-instance state.
    let item: DockItem
    /// Base tile height in points (= current icon size). Width = size * widthFactor.
    let size: CGFloat
    /// Draw the subtle tile background via `.tile(width:height:enabled: ctx.tiles)`.
    let tiles: Bool
    /// Theme accent colour – use for highlights, rings, progress.
    let accent: Color
    /// false in gallery previews: don't start timers, polling, network or permission prompts.
    let interactive: Bool
    /// Opens/closes this widget's popover (if it has one).
    let openPopover: () -> Void
    let closePopover: () -> Void

    /// Per-instance settings (strings), persisted in the config file.
    var config: [String: String] { item.config ?? [:] }

    func setConfig(_ key: String, _ value: String?) {
        Store.shared.updateItem(item.id) { it in
            var c = it.config ?? [:]
            c[key] = value
            it.config = c
        }
    }

    static func preview(_ kindRaw: String = "preview", size: CGFloat = 50, accent: Color = .blue, config: [String: String]? = nil) -> WidgetContext {
        var item = DockItem(kind: .widget)
        item.config = config
        return WidgetContext(item: item, size: size, tiles: true, accent: accent, interactive: true,
                             openPopover: {}, closePopover: {})
    }
}
