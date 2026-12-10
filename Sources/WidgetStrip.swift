import AppKit
import SwiftUI

// The Content page's "Add to Dock": real widget previews (the gallery's sample-data tiles, drawn in the dock's own
// theme) in a grid three across, big enough to read what each widget shows. A tab per category with "Suggested" first,
// a search over all of them, and the first two rows of a long list with "Show all". Click a tile to add it at the end
// (a note says so, with Undo), or drag it into the replica above or onto the real Dock. The Widget Gallery is one
// button away for browsing, search and detail.

// MARK: - Dropping a palette entry on a Dock

/// A widget or separator dragged out of Settings travels as plain text. The replica in Settings reads it through
/// `DEModel.dragging`; the real Docks read it here, so a drop onto a Dock adds it too.
enum PaletteDrop {
    static let widgetPrefix = "dockdock-widget:"
    static let separator = "dockdock-separator"

    static func payload(_ w: WidgetKind) -> String { widgetPrefix + w.rawValue }

    /// The item a dropped string stands for; nil for anything else (an item id from another Dock, a file name).
    static func item(for s: String) -> DockItem? {
        if s == separator { return .separator }
        if s.hasPrefix(widgetPrefix), let w = WidgetKind(rawValue: String(s.dropFirst(widgetPrefix.count))) { return .widget(w) }
        return nil
    }

    /// Adds what the providers carry (if it is a palette entry) to the Dock; ignores everything else.
    static func accept(_ providers: [NSItemProvider], dockID: UUID, before: UUID?) {
        let group = DispatchGroup()
        var items: [DockItem] = []
        let lock = NSLock()
        for p in providers where p.canLoadObject(ofClass: NSString.self) {
            group.enter()
            _ = p.loadObject(ofClass: NSString.self) { s, _ in
                if let s = s as? String, let item = PaletteDrop.item(for: s) { lock.lock(); items.append(item); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            guard !items.isEmpty else { return }
            withAnimation(.spring(duration: 0.3)) { for i in items { Store.shared.add(i, toDock: dockID, before: before) } }
        }
    }
}

// MARK: - The note after adding

/// "Added Clock to Main Dock · Undo", for a few seconds. One note at a time; a new add replaces it.
final class AddToast: ObservableObject {
    static let shared = AddToast()
    @Published private(set) var text: String?
    @Published private(set) var canUndo = false
    private var undo: (() -> Void)?
    private var work: DispatchWorkItem?

    func show(_ text: String, undo: (() -> Void)? = nil) {
        work?.cancel()
        self.undo = undo
        canUndo = undo != nil
        withAnimation(.easeOut(duration: 0.15)) { self.text = text }
        let w = DispatchWorkItem { [weak self] in self?.dismiss() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    func performUndo() {
        let u = undo
        dismiss()
        u?()
    }

    func dismiss() {
        work?.cancel()
        work = nil
        undo = nil
        canUndo = false
        if text != nil { withAnimation(.easeOut(duration: 0.15)) { text = nil } }
    }
}

enum StripAdd {
    /// Adds the item to the end of the Dock's Profile, selects it in the replica and says so, with Undo.
    static func add(_ item: DockItem, to dockID: UUID, title: String) {
        DEModel.shared.insert(item, into: dockID, at: nil)
        let dock = Store.shared.dock(dockID).name
        AddToast.shared.show("Added \(title) to \(dock)") {
            if DEModel.shared.selection == .item(item.id) { DEModel.shared.select(nil) }
            withAnimation(.spring(duration: 0.3)) { Store.shared.remove(item.id) }
        }
    }
}

// MARK: - The strip

/// What the strip is showing besides the tab: its search and whether the long list is open.
final class StripState: ObservableObject {
    static let shared = StripState()
    @Published var query = ""
    @Published var expanded = false
}

struct WidgetStrip: View {
    let dockID: UUID
    @ObservedObject var store = Store.shared
    @ObservedObject var model = DEModel.shared
    @ObservedObject var state = StripState.shared
    @ObservedObject var toast = AddToast.shared

    static let columns = 3
    static let tileWidth: CGFloat = 188
    static let previewHeight: CGFloat = 104
    /// The first tab: a short list to start from.
    static let suggestedTab = "Suggested"
    /// Rows shown before "Show all".
    static let collapsedRows = 2

    static var tabs: [String] { [suggestedTab] + DEModel.categories }

    /// The category shown: the chosen one, or the first if the choice no longer exists.
    static func shownCategory(_ chosen: String) -> String {
        chosen == suggestedTab || DEModel.categories.contains(chosen) ? chosen : (DEModel.categories.first ?? "")
    }

    /// Two rows for a long category, one for a short one (a nearly empty second row looks lost).
    static func rows(for count: Int) -> Int { count > columns ? 2 : 1 }

    /// What a tab (or a search) lists, in order.
    static func kinds(category: String, query: String) -> [WidgetKind] {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return WidgetGalleryCatalog.search(query) }
        if category == suggestedTab { return WidgetGalleryCatalog.suggested }
        return WidgetKind.allCases.filter { $0.category == category }
    }

    /// How many tiles show: all when open (or when they fit anyway), else the first rows.
    static func shownCount(total: Int, expanded: Bool) -> Int { expanded ? total : min(total, columns * collapsedRows) }

    var body: some View {
        let inDock = Set(store.profile(forDock: dockID).items.compactMap(\.widget))
        let cat = WidgetStrip.shownCategory(model.category)
        let d = store.dock(dockID)
        let searching = !state.query.trimmingCharacters(in: .whitespaces).isEmpty
        let all = WidgetStrip.kinds(category: cat, query: state.query)
        let shown = Array(all.prefix(WidgetStrip.shownCount(total: all.count, expanded: state.expanded || searching)))
        Card(title: "Add to Dock", accessory: {
            Button { WidgetGalleryWindow.shared.show(dock: dockID) } label: {
                Label("Widget Gallery…", systemImage: "square.grid.2x2")
            }
            .buttonStyle(.borderedProminent).controlSize(.small)
        }) {
            VStack(alignment: .leading, spacing: SK.s3) {
                searchField
                if !searching { tabs(cat, accent: d.theme.accent) }
                if shown.isEmpty {
                    emptySearch
                } else {
                    grid(shown, theme: d.theme, inDock: inDock)
                    if !searching, all.count > shown.count || state.expanded, all.count > WidgetStrip.columns * WidgetStrip.collapsedRows {
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { state.expanded.toggle() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                                    .rotationEffect(.degrees(state.expanded ? 180 : 0))
                                Text(state.expanded ? "Show fewer" : "Show all \(all.count)").font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: SK.s2) {
                    Label("Separator", systemImage: "line.diagonal")
                        .font(.system(size: 12))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                        .contentShape(Capsule())
                        .onTapGesture { StripAdd.add(.separator, to: dockID, title: "a separator") }
                        .onDrag {
                            DEModel.shared.beginDrag(.separator)
                            return NSItemProvider(object: PaletteDrop.separator as NSString)
                        }
                        .help("Click to add a separator, or drag it into the Dock")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Separator")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: "Add to \(d.name)") { StripAdd.add(.separator, to: dockID, title: "a separator") }
                    Button { AppDelegate.shared.pickAndAdd(dock: dockID) } label: {
                        Label("App or Folder…", systemImage: "plus.app")
                    }
                    .controlSize(.small)
                    Spacer(minLength: 0)
                }
            }
            .padding(.vertical, SK.s3)
            .overlay(alignment: .bottom) { toastView.padding(.bottom, SK.s2) }
        }
    }

    // MARK: Pieces

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
            TextField("Search widgets", text: Binding(get: { state.query }, set: { state.query = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .accessibilityLabel("Search widgets")
            if !state.query.isEmpty {
                Button { state.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private var emptySearch: some View {
        VStack(spacing: 4) {
            Text("No widgets match “\(state.query.trimmingCharacters(in: .whitespaces))”").font(.system(size: 13, weight: .medium))
            Text("Try a word like clock, battery or backup.").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SK.s5)
    }

    private func grid(_ kinds: [WidgetKind], theme: Theme, inDock: Set<WidgetKind>) -> some View {
        let cols = Array(repeating: GridItem(.fixed(WidgetStrip.tileWidth), spacing: SK.s3), count: WidgetStrip.columns)
        return LazyVGrid(columns: cols, alignment: .leading, spacing: SK.s3) {
            ForEach(kinds) { w in
                StripTile(kind: w, theme: theme, added: inDock.contains(w), dockName: store.dock(dockID).name) {
                    StripAdd.add(.widget(w), to: dockID, title: w.title)
                }
                .onDrag {
                    DEModel.shared.beginDrag(.widget(w))
                    return NSItemProvider(object: PaletteDrop.payload(w) as NSString)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tabs(_ cat: String, accent: RGBA) -> some View {
        FlowLayout(spacing: 6, rowSpacing: 6) {
            ForEach(WidgetStrip.tabs, id: \.self) { c in
                let on = c == cat
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { model.category = c; state.expanded = false }
                } label: {
                    Text(c)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(on ? accent.readableText : Color.primary)
                        .background(Capsule().fill(on ? AnyShapeStyle(accent.color.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var toastView: some View {
        if let text = toast.text {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if toast.canUndo {
                    Button("Undo") { toast.performUndo() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }
}

/// One widget in the strip: its real tile on the wallpaper, its name below. Hover shows what a click does.
private struct StripTile: View {
    let kind: WidgetKind
    let theme: Theme
    let added: Bool
    let dockName: String
    let add: () -> Void
    @StateObject private var hover = StackFlag()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GalleryPreview(kind: kind, theme: theme, width: WidgetStrip.tileWidth, height: WidgetStrip.previewHeight, boost: 1.8)
                .overlay(alignment: .bottomTrailing) {
                    if hover.on {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                            Text("Add").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .padding(6)
                        .transition(.opacity)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if added {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white, Color.green)
                            .shadow(color: .black.opacity(0.3), radius: 2)
                            .padding(5)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(hover.on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: hover.on ? 2 : 1))
            HStack(spacing: 4) {
                Text(kind.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: WidgetStrip.tileWidth)
        .animation(.easeOut(duration: 0.12), value: hover.on)
        .onHover { hover.on = $0 }
        .contentShape(Rectangle())
        .onTapGesture(perform: add)
        .help("\(kind.title): \(WidgetGalleryCatalog.blurb(kind))")
        // Keyboard: Tab to a tile (with full keyboard access on), Return or Space adds it.
        .focusable()
        .onKeyPress(keys: [.return, .space]) { _ in add(); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title), \(kind.category)" + (added ? ", already in the Dock" : ""))
        .accessibilityHint(WidgetGalleryCatalog.blurb(kind))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Add to \(dockName)", add)
    }
}
