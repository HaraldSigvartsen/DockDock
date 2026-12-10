import AppKit
import SwiftUI

// The Content page's "Add to Dock": real widget previews (the gallery's sample-data tiles, drawn in the dock's own theme
// on the wallpaper backdrop) in a strip you scroll sideways, one category at a time. Click a tile to add it at the end,
// or drag it into the replica above. The Widget Gallery is one button away for browsing, search and detail.

struct WidgetStrip: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var model = DEModel.shared

    static let tileWidth: CGFloat = 124
    static let previewHeight: CGFloat = 84

    /// The category shown: the chosen one, or the first if the choice no longer exists.
    static func shownCategory(_ chosen: String) -> String {
        DEModel.categories.contains(chosen) ? chosen : (DEModel.categories.first ?? "")
    }

    /// Two rows for a long category, one for a short one (a nearly empty second row looks lost).
    static func rows(for count: Int) -> Int { count > 6 ? 2 : 1 }

    var body: some View {
        let inDock = Set(store.profile(forDock: dockID).items.compactMap(\.widget))
        let cat = WidgetStrip.shownCategory(model.category)
        let d = store.dock(dockID)
        let kinds = WidgetKind.allCases.filter { $0.category == cat }
        let rows = WidgetStrip.rows(for: kinds.count)
        Card(title: "Add to Dock", accessory: {
            Button { WidgetGalleryWindow.shared.show(dock: dockID) } label: {
                Label("Widget Gallery…", systemImage: "square.grid.2x2")
            }
            .buttonStyle(.borderedProminent).controlSize(.small)
        }) {
            VStack(alignment: .leading, spacing: SK.s3) {
                tabs(cat, accent: d.theme.accent.color)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(WidgetStrip.previewHeight + 22), spacing: 6), count: rows),
                              spacing: 6) {
                        ForEach(kinds) { w in
                            StripTile(kind: w, theme: d.theme, added: inDock.contains(w))
                                .onTapGesture { model.insert(.widget(w), into: dockID, at: nil) }
                                .onDrag {
                                    DEModel.shared.beginDrag(.widget(w))
                                    return NSItemProvider(object: ("dockdock-widget:" + w.rawValue) as NSString)
                                }
                                .help("\(w.title): \(WidgetGalleryCatalog.blurb(w))")
                        }
                    }
                    .padding(SK.s2)
                }
                .frame(height: (WidgetStrip.previewHeight + 22) * CGFloat(rows) + 6 * CGFloat(rows - 1) + SK.s2 * 2)
                .background(Wallpaper())
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                HStack(spacing: SK.s2) {
                    Label("Separator", systemImage: "line.diagonal")
                        .font(.system(size: 12))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                        .contentShape(Capsule())
                        .onTapGesture { model.insert(.separator, into: dockID, at: nil) }
                        .onDrag {
                            DEModel.shared.beginDrag(.separator)
                            return NSItemProvider(object: "dockdock-separator" as NSString)
                        }
                        .help("Click to add a separator, or drag it into the Dock")
                    Button { AppDelegate.shared.pickAndAdd(dock: dockID) } label: {
                        Label("App or Folder…", systemImage: "app.badge.plus")
                    }
                    .controlSize(.small)
                    Spacer(minLength: 0)
                }
            }
            .padding(.vertical, SK.s3)
        }
    }

    private func tabs(_ cat: String, accent: Color) -> some View {
        HStack(spacing: 6) {
            ForEach(DEModel.categories, id: \.self) { c in
                let on = c == cat
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { model.category = c }
                } label: {
                    Text(c)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(Capsule().fill(on ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

/// One widget in the strip: its real tile on the wallpaper and its name.
private struct StripTile: View {
    let kind: WidgetKind
    let theme: Theme
    let added: Bool
    @StateObject private var hover = StackFlag()

    var body: some View {
        VStack(spacing: 3) {
            GalleryPreview(kind: kind, theme: theme, width: WidgetStrip.tileWidth, height: WidgetStrip.previewHeight, boost: 1.5,
                           wallpaper: false)
                .overlay(alignment: .topTrailing) {
                    if added {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white, Color.green)
                            .shadow(color: .black.opacity(0.3), radius: 2)
                            .padding(2)
                    }
                }
            Text(kind.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .lineLimit(1)
        }
        .frame(width: WidgetStrip.tileWidth + 4)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hover.on ? 0.16 : 0)))
        .scaleEffect(hover.on ? 1.03 : 1)
        .animation(.easeOut(duration: 0.12), value: hover.on)
        .onHover { hover.on = $0 }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title), \(kind.category)" + (added ? ", already in the Dock" : ""))
        .accessibilityAddTraits(.isButton)
    }
}
