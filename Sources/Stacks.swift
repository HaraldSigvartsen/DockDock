import AppKit
import SwiftUI

// MARK: - Stacks: folders in the dock behave like stacks in the macOS Dock

/// How a folder shows its contents. `automatic` follows the macOS rule: a fan when there are few items, a grid when
/// there are many, never a list. A fan only exists on a dock at the bottom; elsewhere it falls back to a grid.
enum StackStyle: String, Codable, CaseIterable, Identifiable {
    case automatic, fan, grid, list
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .fan: return "Fan"
        case .grid: return "Grid"
        case .list: return "List"
        }
    }
}

/// What a stack is sorted by. The macOS Dock lists names A to Z and dates newest first.
enum StackSort: String, Codable, CaseIterable, Identifiable {
    case name, dateAdded, dateModified, dateCreated, kind
    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return "Name"
        case .dateAdded: return "Date Added"
        case .dateModified: return "Date Modified"
        case .dateCreated: return "Date Created"
        case .kind: return "Kind"
        }
    }
}

extension DockItem {
    /// The style a folder uses when none is chosen (also what an old config.json without the field gets).
    var resolvedStackStyle: StackStyle { stackStyle ?? .automatic }
    var resolvedStackSort: StackSort { stackSort ?? .dateAdded }
}

/// One file in a stack, with just the fields sorting needs.
struct StackEntry: Equatable {
    var url: URL
    var name: String
    var kind = ""
    var added = Date.distantPast
    var modified = Date.distantPast
    var created = Date.distantPast
}

/// What a stack shows: the first `StackLogic.maxItems` entries in sort order and how many there are in all.
struct StackListing {
    var entries: [StackEntry] = []
    var total = 0
    /// Items that did not fit, shown as "N more in Finder".
    var more: Int { max(0, total - entries.count) }
}

/// The parts of stacks that need no screen: choosing the layout, sorting, listing a folder and the fan's geometry.
enum StackLogic {
    /// Most items a grid or list shows. The rest is one "N more in Finder" row.
    static let maxItems = 60
    /// Automatic switches from fan to grid above this many items.
    static let autoFanLimit = 10
    /// Most items a fan shows, however much room there is.
    static let fanLimit = 14
    /// Size of a fanned icon.
    static let fanIcon: CGFloat = 48

    enum Layout: Equatable { case fan, grid, list }

    /// The layout a folder with `count` items gets on a dock at `edge`.
    static func layout(style: StackStyle, count: Int, edge: DockEdge) -> Layout {
        let canFan = edge == .bottom && count > 0
        switch style {
        case .list: return .list
        case .grid: return .grid
        case .fan: return canFan ? .fan : .grid
        case .automatic: return canFan && count <= autoFanLimit ? .fan : .grid
        }
    }

    /// `entries` in the order `sort` asks for. Names and kinds go A to Z, dates newest first; ties fall back to the name.
    static func sorted(_ entries: [StackEntry], by sort: StackSort) -> [StackEntry] {
        func byName(_ a: StackEntry, _ b: StackEntry) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
        func newestFirst(_ date: @escaping (StackEntry) -> Date) -> (StackEntry, StackEntry) -> Bool {
            { a, b in date(a) != date(b) ? date(a) > date(b) : byName(a, b) }
        }
        switch sort {
        case .name: return entries.sorted(by: byName)
        case .dateAdded: return entries.sorted(by: newestFirst { $0.added })
        case .dateModified: return entries.sorted(by: newestFirst { $0.modified })
        case .dateCreated: return entries.sorted(by: newestFirst { $0.created })
        case .kind:
            return entries.sorted { a, b in
                let c = a.kind.localizedStandardCompare(b.kind)
                return c != .orderedSame ? c == .orderedAscending : byName(a, b)
            }
        }
    }

    /// Lists a folder (on open, never ahead of time): reads only the attributes `sort` needs, hides dot files, sorts
    /// and keeps the first `cap`.
    static func list(path: String, sort: StackSort, cap: Int = maxItems) -> StackListing {
        var keys: [URLResourceKey] = [.localizedNameKey]
        switch sort {
        case .name: break
        case .dateAdded: keys += [.addedToDirectoryDateKey, .contentModificationDateKey]
        case .dateModified: keys.append(.contentModificationDateKey)
        case .dateCreated: keys.append(.creationDateKey)
        case .kind: keys.append(.localizedTypeDescriptionKey)
        }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let all = urls.map { url -> StackEntry in
            let v = try? url.resourceValues(forKeys: Set(keys))
            var e = StackEntry(url: url, name: v?.localizedName ?? url.lastPathComponent)
            e.kind = v?.localizedTypeDescription ?? ""
            e.modified = v?.contentModificationDate ?? .distantPast
            e.created = v?.creationDate ?? .distantPast
            e.added = v?.addedToDirectoryDate ?? e.modified
            return e
        }
        return StackListing(entries: Array(sorted(all, by: sort).prefix(cap)), total: all.count)
    }

    // MARK: Fan geometry

    /// Where one fanned icon sits: its centre relative to the first icon's centre, x towards the side the fan leans to,
    /// y away from the dock.
    struct FanSlot: Equatable { var x: CGFloat; var y: CGFloat }

    /// Vertical distance between neighbouring fanned icons.
    static func fanStep(icon: CGFloat) -> CGFloat { icon * 0.8 }

    /// The slots of a fan of `count` icons: they rise in a line that bends gently sideways, the first one nearest the dock.
    static func fanSlots(count: Int, icon: CGFloat, direction: CGFloat = 1) -> [FanSlot] {
        let step = fanStep(icon: icon)
        return (0..<max(0, count)).map { i in
            FanSlot(x: direction * icon * 0.012 * CGFloat(i * i), y: step * CGFloat(i))
        }
    }

    /// How many icons fit in `height` points above the dock (at least one).
    static func fanCapacity(height: CGFloat, icon: CGFloat) -> Int {
        max(1, Int(((height - icon) / fanStep(icon: icon)).rounded(.down)) + 1)
    }

    /// How many items a fan shows: all of them up to `fanLimit`, fewer when the screen is short. One slot is kept for
    /// the "Open in Finder" row that ends the fan.
    static func fanShown(items: Int, height: CGFloat, icon: CGFloat) -> Int {
        guard items > 0 else { return 0 }
        return max(1, min(items, fanLimit, fanCapacity(height: height, icon: icon) - 1))
    }
}

/// Opens a stack item, or shows it in Finder when ⌥ or ⌘ is held (like the macOS Dock).
func stackActivate(_ url: URL) {
    let flags = NSEvent.modifierFlags
    if flags.contains(.option) || flags.contains(.command) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    } else {
        NSWorkspace.shared.open(url)
    }
}

/// A bool a view owns and redraws on (the codebase avoids @State: its macro plugin isn't in the command line tools).
final class StackFlag: ObservableObject { @Published var on = false }

// MARK: - Grid and list popover

/// The grid or list a folder opens in a popover. Everything is already listed; this only draws it.
struct FolderStackView: View {
    let path: String
    let listing: StackListing
    let asList: Bool
    let close: () -> Void
    private let cols = 5
    private let cell: CGFloat = 88

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if listing.entries.isEmpty {
                Text("Folder is empty").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if asList {
                list
            } else {
                grid
            }
            Divider()
            HStack {
                if listing.more > 0 {
                    Button("\(listing.more) more in Finder") { openFolder() }.buttonStyle(.link)
                }
                Spacer()
                Button("Open in Finder") { openFolder() }
            }
        }
        .padding(14)
        .frame(width: asList ? 280 : CGFloat(cols) * cell + CGFloat(cols - 1) * 6 + 28)
    }

    private func openFolder() { NSWorkspace.shared.open(URL(fileURLWithPath: path)); close() }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: 6), count: cols), spacing: 10) {
                ForEach(listing.entries, id: \.url) { e in
                    Button { stackActivate(e.url); close() } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path))
                                .resizable().interpolation(.high).frame(width: 52, height: 52)
                            Text(e.name)
                                .font(.system(size: 11))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: cell - 4, height: 28, alignment: .top)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .liveOnDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
                }
            }
        }
        .frame(height: min(420, CGFloat((listing.entries.count + cols - 1) / cols) * 98 + 4))
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(listing.entries, id: \.url) { e in
                    StackListRow(entry: e) { stackActivate(e.url); close() }
                        .liveOnDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
                }
            }
        }
        .frame(height: min(420, CGFloat(listing.entries.count) * 26 + 4))
    }
}

private struct StackListRow: View {
    let entry: StackEntry
    let action: () -> Void
    @StateObject private var hover = StackFlag()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                    .resizable().interpolation(.high).frame(width: 18, height: 18)
                Text(entry.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(hover.on ? Color.accentColor.opacity(0.85) : .clear))
            .foregroundStyle(hover.on ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
    }
}

// MARK: - Fan

/// The fan: a transparent panel above the tile with the icons on a rising arc and a name pill beside each one. It is
/// only on screen while its folder is open (`DockState.openPopover`); clicking elsewhere or pressing Esc closes it.
@MainActor final class StackFan {
    static let shared = StackFan()
    static let icon = StackLogic.fanIcon
    private static let gap: CGFloat = 8
    private static let side: CGFloat = 230   // room for the name pills, left of the icons
    private static let right: CGFloat = 130  // room for the bend

    private var panel: WPPanel?
    private var owner: String?
    private var monitors: [Any] = []

    var isShowing: Bool { panel?.isVisible ?? false }

    /// Shows the fan for `owner` above `anchor` (the tile's frame in screen coordinates). `close` is called when the
    /// user dismisses it.
    func show(owner: String, path: String, listing: StackListing, anchor: NSRect, screen: NSScreen?,
              close: @escaping () -> Void) {
        hide()
        self.owner = owner
        let icon = Self.icon
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let room = visible.maxY - anchor.maxY - Self.gap - 12
        let shown = StackLogic.fanShown(items: listing.entries.count, height: room, icon: icon)
        let entries = Array(listing.entries.prefix(shown))
        let more = listing.total - entries.count
        // The "Open in Finder" row is the last slot, like in the macOS Dock.
        let slots = StackLogic.fanSlots(count: entries.count + 1, icon: icon)
        let height = (slots.last?.y ?? 0) + icon + Self.gap
        let width = Self.side + icon + Self.right
        var frame = NSRect(x: anchor.midX - Self.side - icon / 2, y: anchor.maxY, width: width, height: height)
        frame.origin.x = min(max(frame.minX, visible.minX + 4), visible.maxX - width - 4)
        let local = anchor.midX - frame.minX
        let dismiss: () -> Void = { [weak self] in self?.hide(); close() }
        let view = StackFanView(entries: entries, more: more, slots: slots, icon: icon, anchorX: local,
                                height: height, gap: Self.gap,
                                activate: { url in stackActivate(url); dismiss() },
                                openFolder: { NSWorkspace.shared.open(URL(fileURLWithPath: path)); dismiss() },
                                dismiss: dismiss)
        let p = panel ?? WPPanel()
        let host = WPHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: frame.size)
        p.contentView = host
        p.setFrame(frame, display: false)
        p.orderFrontRegardless()
        panel = p
        monitors = [
            // Clicks in other apps. Clicks in our own windows come through the local monitor.
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in dismiss() } as Any,
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] e in
                if e.type == .keyDown {
                    guard e.keyCode == 53 else { return e }   // Esc
                    dismiss()
                    return nil
                }
                // The fan handles its own clicks; the dock's tiles toggle their own stack.
                if let w = e.window, w === self?.panel || w is DockPanel { return e }
                dismiss()
                return e
            } as Any,
        ]
    }

    /// Hides the fan, but only when `owner` is the folder it is showing (or `owner` is nil).
    func hide(owner: String? = nil) {
        if let owner, owner != self.owner { return }
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        panel?.orderOut(nil)
        panel?.contentView = nil
        self.owner = nil
    }
}

private struct StackFanView: View {
    let entries: [StackEntry]
    let more: Int
    let slots: [StackLogic.FanSlot]
    let icon: CGFloat
    let anchorX: CGFloat
    let height: CGFloat
    let gap: CGFloat
    let activate: (URL) -> Void
    let openFolder: () -> Void
    let dismiss: () -> Void
    @StateObject private var shown = StackFlag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Anywhere that is not an icon closes the fan.
            Color.clear.contentShape(Rectangle()).onTapGesture { dismiss() }
            ForEach(Array(slots.enumerated()), id: \.offset) { i, slot in
                let isFinder = i == entries.count
                FanItem(title: isFinder ? (more > 0 ? "\(more) more in Finder" : "Open in Finder") : entries[i].name,
                        image: isFinder ? NSWorkspace.shared.icon(for: .folder) : NSWorkspace.shared.icon(forFile: entries[i].url.path),
                        icon: icon) {
                    if isFinder { openFolder() } else { activate(entries[i].url) }
                }
                .position(x: anchorX + slot.x, y: height - gap - icon / 2 - slot.y)
                // Icons spring out of the tile one after the other.
                .offset(x: shown.on ? 0 : -slot.x, y: shown.on ? 0 : slot.y + icon / 2)
                .scaleEffect(shown.on ? 1 : 0.4, anchor: .bottom)
                .opacity(shown.on ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.18).delay(Double(i) * 0.012), value: shown.on)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { shown.on = true }
    }
}

private struct FanItem: View {
    let title: String
    let image: NSImage
    let icon: CGFloat
    let action: () -> Void
    @StateObject private var hover = StackFlag()

    var body: some View {
        Button(action: action) {
            Image(nsImage: image).resizable().interpolation(.high)
                .frame(width: icon, height: icon)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .overlay(alignment: .leading) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 200)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .foregroundStyle(hover.on ? Color.white : Color.primary)
                        .background(Capsule().fill(hover.on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.regularMaterial)))
                        .fixedSize()
                        .alignmentGuide(.leading) { d in d[.trailing] + 10 }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
    }
}

// MARK: - Finding the tile on screen

/// Reports the frame of the view it is the background of, in screen coordinates, when asked.
final class StackAnchor: ObservableObject {
    weak var view: NSView?
    var screenFrame: NSRect? {
        guard let v = view, let w = v.window else { return nil }
        return w.convertToScreen(v.convert(v.bounds, to: nil))
    }
}

struct StackAnchorView: NSViewRepresentable {
    let anchor: StackAnchor
    func makeNSView(context: Context) -> NSView { let v = NSView(); anchor.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { anchor.view = v }
}

// MARK: - Setting a folder's style and sort

func setStackStyle(_ id: UUID, _ style: StackStyle) {
    Store.shared.updateItem(id) { $0.stackStyle = style == .automatic ? nil : style }
}

func setStackSort(_ id: UUID, _ sort: StackSort) {
    Store.shared.updateItem(id) { $0.stackSort = sort == .dateAdded ? nil : sort }
}

/// "Display as" and "Sort by" as submenus, for the folder's right-click Options menu.
struct StackMenuItems: View {
    let item: DockItem
    var body: some View {
        Menu("Sort by") {
            ForEach(StackSort.allCases) { s in
                Button { setStackSort(item.id, s) } label: {
                    if item.resolvedStackSort == s { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                }
            }
        }
        Menu("Display as") {
            ForEach(StackStyle.allCases) { s in
                Button { setStackStyle(item.id, s) } label: {
                    if item.resolvedStackStyle == s { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                }
            }
        }
    }
}

/// "Display as" and "Sort by" pickers for one folder, for its card on the Content page.
struct StackSettingsRows: View {
    let itemID: UUID
    @ObservedObject var store = Store.shared

    private var item: DockItem? { store.config.profiles.lazy.flatMap(\.items).first { $0.id == itemID } }

    var body: some View {
        Row(title: "Display as", subtitle: "How the folder opens. A fan needs the Dock at the bottom; Automatic fans out few items and shows a grid for many") {
            Picker("", selection: Binding(get: { item?.resolvedStackStyle ?? .automatic },
                                          set: { setStackStyle(itemID, $0) })) {
                ForEach(StackStyle.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 140)
        }
        Row(title: "Sort by", subtitle: "The order of the items in the folder") {
            Picker("", selection: Binding(get: { item?.resolvedStackSort ?? .dateAdded },
                                          set: { setStackSort(itemID, $0) })) {
                ForEach(StackSort.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 140)
        }
    }
}
