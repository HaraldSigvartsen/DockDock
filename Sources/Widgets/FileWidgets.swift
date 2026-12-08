import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// Widgets in the "Files & Content" group:
//   FileShelfWidget  (+ FileShelfWidgetMenu, FileShelfWidgetPopover)
//   RecentFileWidget (+ RecentFileWidgetMenu)
//   EmojiWidget      (+ EmojiWidgetPopover)
//   ConverterWidget  (+ ConverterWidgetPopover)

// MARK: - Shared helpers

/// Loads dropped file URLs (path-based, never file-reference URLs) and calls back on the main queue.
fileprivate func fwLoadFileURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    let lock = NSLock()
    for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url, url.isFileURL {
                let u = (url as NSURL).filePathURL ?? url
                lock.lock(); urls.append(u); lock.unlock()
            }
            group.leave()
        }
    }
    group.notify(queue: .main) { completion(urls) }
}

/// True unless the path is definitely gone. A permission error (e.g. TCC on ~/Desktop) counts as "exists"
/// so files are never dropped from a list just because the app can't stat them right now.
fileprivate func fwFileExists(_ path: String) -> Bool {
    var st = stat()
    if lstat(path, &st) == 0 { return true }
    return errno != ENOENT && errno != ENOTDIR
}

fileprivate func fwReveal(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    NSWorkspace.shared.activateFileViewerSelecting(urls)
}

fileprivate func fwCopyString(_ s: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
}

/// Copies a file like Finder does (file URL), plus the image data for images so it can be pasted into chats/documents.
fileprivate func fwCopyFile(_ url: URL) {
    let item = NSPasteboardItem()
    item.setString(url.absoluteString, forType: .fileURL)
    if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        if size < 40_000_000 {
            if type.conforms(to: .png), let data = try? Data(contentsOf: url) {
                item.setData(data, forType: .png)
            } else if let img = NSImage(contentsOf: url), let tiff = img.tiffRepresentation {
                item.setData(tiff, forType: .tiff)
            }
        }
    }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.writeObjects([item])
}

fileprivate struct FWCountBadge: View {
    let count: Int
    let size: CGFloat
    let accent: Color
    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: size * 0.19, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.05)
            .frame(minWidth: size * 0.3, minHeight: size * 0.3)
            .background(Capsule().fill(accent))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: max(0.5, size * 0.016)))
            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
    }
}

// MARK: - File Shelf (FileShelfWidget)

fileprivate struct FWShelfEntry: Identifiable {
    let path: String
    let name: String
    let icon: NSImage
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }

    /// Static content for gallery previews (no file system access).
    static let samples: [FWShelfEntry] = {
        let list: [(String, UTType)] = [
            ("Report.pdf", .pdf), ("Project", .folder), ("Screenshot.png", .png),
            ("Notes.txt", .plainText), ("Presentation.key", .presentation),
        ]
        return list.map { FWShelfEntry(path: "/example/" + $0.0, name: $0.0, icon: NSWorkspace.shared.icon(for: $0.1)) }
    }()
}

final class FileShelfWidgetModel: ObservableObject {
    static let shared = FileShelfWidgetModel()

    /// Item id of the shelf currently under a file drag (drop highlight).
    @Published var targeted: UUID?
    /// Path of the file cell under the mouse in the popover.
    @Published var hoveredPath: String?
    @Published private var revision = 0

    /// Per instance (item id) list of held paths, newest first. Seeded lazily from `config["files"]`.
    private var cache: [UUID: [String]] = [:]
    private var icons: [String: NSImage] = [:]

    func paths(_ ctx: WidgetContext) -> [String] {
        if let c = cache[ctx.item.id] { return c }
        let p = Self.decode(ctx.config["files"])
        cache[ctx.item.id] = p
        return p
    }

    fileprivate func entries(_ ctx: WidgetContext) -> [FWShelfEntry] {
        paths(ctx).filter(fwFileExists).map {
            FWShelfEntry(path: $0, name: FileManager.default.displayName(atPath: $0), icon: icon($0))
        }
    }

    func add(_ urls: [URL], _ ctx: WidgetContext) {
        guard !urls.isEmpty else { return }
        var p = paths(ctx)
        for u in urls where u.isFileURL {
            let s = u.standardizedFileURL.path
            p.removeAll { $0 == s }
            p.insert(s, at: 0)
        }
        save(p, ctx)
    }

    func remove(_ path: String, _ ctx: WidgetContext) {
        icons[path] = nil
        save(paths(ctx).filter { $0 != path }, ctx)
    }

    func clear(_ ctx: WidgetContext) {
        icons.removeAll()
        save([], ctx)
    }

    /// Drops paths that no longer exist (and persists if anything changed).
    func prune(_ ctx: WidgetContext) {
        let p = paths(ctx)
        if p.contains(where: { !fwFileExists($0) }) { save(p, ctx) }
    }

    private func save(_ p: [String], _ ctx: WidgetContext) {
        let kept = p.filter(fwFileExists)
        cache[ctx.item.id] = kept
        revision &+= 1
        ctx.setConfig("files", kept.isEmpty ? nil : Self.encode(kept))
    }

    private func icon(_ path: String) -> NSImage {
        if let i = icons[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        icons[path] = i
        return i
    }

    private static func decode(_ s: String?) -> [String] {
        guard let s, let data = s.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list
    }

    private static func encode(_ list: [String]) -> String? {
        guard let data = try? JSONEncoder().encode(list) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Inner drop target: `.fileURL` only, so the dock's reorder drags (`.text`) fall through to the outer handler.
fileprivate struct FWShelfDropModifier: ViewModifier {
    let ctx: WidgetContext
    var highlight = true

    func body(content: Content) -> some View {
        if ctx.interactive {
            let m = FileShelfWidgetModel.shared
            let id = ctx.item.id
            content.onDrop(of: [.fileURL], isTargeted: highlight ? Binding(
                get: { m.targeted == id },
                set: { on in
                    if on { m.targeted = id } else if m.targeted == id { m.targeted = nil }
                }) : nil
            ) { providers in
                fwLoadFileURLs(providers) { m.add($0, ctx) }
                return true
            }
        } else {
            content
        }
    }
}

fileprivate struct FWShelfStack: View {
    let entries: [FWShelfEntry]
    let size: CGFloat

    var body: some View {
        let layers = Array(entries.prefix(3).enumerated().reversed())
        ZStack {
            ForEach(layers, id: \.element.id) { i, e in
                Image(nsImage: e.icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * 0.58, height: size * 0.58)
                    .rotationEffect(.degrees(i == 0 ? 0 : (i == 1 ? -11 : 11)))
                    .offset(x: i == 0 ? 0 : (i == 1 ? -size * 0.11 : size * 0.11), y: i == 0 ? size * 0.04 : -size * 0.01)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
            }
        }
    }
}

struct FileShelfWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = FileShelfWidgetModel.shared

    var body: some View {
        let s = ctx.size
        let targeted = m.targeted == ctx.item.id
        let entries = ctx.interactive ? m.entries(ctx) : Array(FWShelfEntry.samples.prefix(3))
        let shape = RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
        ZStack {
            if entries.isEmpty || targeted {
                Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray")
                    .font(.system(size: s * 0.38, weight: .medium))
                    .foregroundStyle(targeted ? ctx.accent : Color.primary)
            } else {
                FWShelfStack(entries: entries, size: s)
            }
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .background { if targeted { shape.fill(ctx.accent.opacity(0.18)) } }
        .overlay { if targeted { shape.strokeBorder(ctx.accent, lineWidth: max(1.5, s * 0.04)) } }
        .overlay(alignment: .topTrailing) {
            if !entries.isEmpty {
                FWCountBadge(count: entries.count, size: s, accent: ctx.accent).padding(s * 0.02)
            }
        }
        .scaleEffect(targeted ? 1.06 : 1)
        .animation(.spring(duration: 0.25), value: targeted)
        .onTapGesture { ctx.openPopover() }
        .modifier(FWShelfDropModifier(ctx: ctx))
        .onAppear { if ctx.interactive { m.prune(ctx) } }
    }
}

struct FileShelfWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = FileShelfWidgetModel.shared

    var body: some View {
        let entries = ctx.interactive ? m.entries(ctx) : []
        Button("Show Shelf") { ctx.openPopover() }
        Button("Show All in Finder") { fwReveal(entries.map(\.url)) }
            .disabled(entries.isEmpty)
        Button("Clear Shelf") { m.clear(ctx) }
            .disabled(entries.isEmpty)
        Divider()
    }
}

struct FileShelfWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = FileShelfWidgetModel.shared
    private let cols = 4
    private let cell: CGFloat = 80

    var body: some View {
        let entries = ctx.interactive ? m.entries(ctx) : FWShelfEntry.samples
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full").foregroundStyle(ctx.accent)
                Text("File Shelf").font(.headline)
                if !entries.isEmpty {
                    Text("\(entries.count) \(entries.count == 1 ? "file" : "files")")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Clear Shelf") { m.clear(ctx) }
                    .disabled(entries.isEmpty)
            }
            if entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("The shelf is empty").font(.system(size: 13, weight: .semibold))
                    Text("Drop files on the shelf in the Dock, or here, to keep them within reach. The files stay where they are.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 140)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                let rows = (entries.count + cols - 1) / cols
                let grid = LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: 6), count: cols), spacing: 8) {
                    ForEach(entries) { e in cellView(e) }
                }
                if ctx.interactive {
                    ScrollView { grid.padding(.vertical, 2) }
                        .frame(height: min(340, CGFloat(rows) * 92 + 6))
                } else {
                    grid
                }
                HStack {
                    Text("Drag files out, or click to open.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show All in Finder") { fwReveal(entries.map(\.url)) }
                        .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(width: CGFloat(cols) * cell + CGFloat(cols - 1) * 6 + 28)
        .modifier(FWShelfDropModifier(ctx: ctx, highlight: false))
        .onAppear { if ctx.interactive { m.prune(ctx) } }
    }

    private func cellView(_ e: FWShelfEntry) -> some View {
        let hovered = m.hoveredPath == e.path
        return ZStack(alignment: .top) {
            Button {
                guard ctx.interactive else { return }
                NSWorkspace.shared.open(e.url)
                ctx.closePopover()
            } label: {
                VStack(spacing: 4) {
                    Image(nsImage: e.icon)
                        .resizable().interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 46, height: 46)
                    Text(e.name)
                        .font(.system(size: 11))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(width: cell - 8, height: 28, alignment: .top)
                }
                .padding(.top, 6)
                .frame(width: cell)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(hovered ? 0.08 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
            .help(e.path)
            .contextMenu {
                Button("Open") { NSWorkspace.shared.open(e.url) }
                Button("Show in Finder") { fwReveal([e.url]) }
                Button("Copy File Path") { fwCopyString(e.path) }
                Divider()
                Button("Remove from Shelf") { m.remove(e.path, ctx) }
            }

            HStack {
                Button { fwReveal([e.url]) } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Show in Finder")
                .opacity(hovered ? 1 : 0)
                Spacer()
                Button { m.remove(e.path, ctx) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove from Shelf")
                .opacity(hovered ? 1 : 0.45)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: cell)
        .onHover { h in
            if h { m.hoveredPath = e.path } else if m.hoveredPath == e.path { m.hoveredPath = nil }
        }
    }
}

// MARK: - Recent File (RecentFileWidget)

fileprivate enum FWRecentSource: String, CaseIterable {
    case screenshots, downloads, desktop

    var title: String {
        switch self {
        case .screenshots: return "Screenshots"
        case .downloads: return "Downloads"
        case .desktop: return "Desktop"
        }
    }

    var symbol: String {
        switch self {
        case .screenshots: return "camera.viewfinder"
        case .downloads: return "arrow.down"
        case .desktop: return "menubar.dock.rectangle"
        }
    }

    /// Resolves the folder path. Reads the screencapture defaults – only call when interactive.
    var path: String {
        switch self {
        case .screenshots: return Self.screenshotFolder()
        case .downloads: return Self.dir(.downloadsDirectory, "Downloads")
        case .desktop: return Self.dir(.desktopDirectory, "Desktop")
        }
    }

    static func from(_ ctx: WidgetContext) -> FWRecentSource {
        FWRecentSource(rawValue: ctx.config["folder"] ?? "") ?? .screenshots
    }

    private static func dir(_ d: FileManager.SearchPathDirectory, _ fallback: String) -> String {
        FileManager.default.urls(for: d, in: .userDomainMask).first?.path ?? (NSHomeDirectory() + "/" + fallback)
    }

    private static func screenshotFolder() -> String {
        let desktop = dir(.desktopDirectory, "Desktop")
        guard let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return desktop }
        let p = (raw as NSString).expandingTildeInPath
        return fwFileExists(p) ? p : desktop
    }
}

fileprivate struct FWRecentThumb {
    let image: NSImage
    let isThumbnail: Bool
    let date: Date?
}

/// Watches a directory for added/removed entries; falls back to polling every 5 s if it can't be opened.
fileprivate final class FWFolderWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private let onChange: () -> Void

    init(path: String, onChange: @escaping () -> Void) {
        self.onChange = onChange
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { startPolling(); return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            if !src.data.isDisjoint(with: [.rename, .delete]) {
                // The folder itself moved or vanished – the descriptor is stale.
                self.source?.cancel()
                self.source = nil
                self.startPolling()
            }
            self.onChange()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func startPolling() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.onChange() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func cancel() {
        source?.cancel()
        source = nil
        timer?.invalidate()
        timer = nil
    }

    deinit { cancel() }
}

final class RecentFileWidgetModel: ObservableObject {
    static let shared = RecentFileWidgetModel()

    /// Folder path → newest file in it.
    @Published fileprivate var latest: [String: URL] = [:]
    /// File path → thumbnail (or icon fallback).
    @Published fileprivate var thumbs: [String: FWRecentThumb] = [:]

    private var watchers: [String: FWFolderWatcher] = [:]
    private var users: [UUID: String] = [:]
    private var pendingScan: Set<String> = []
    private var pendingThumbs: Set<String> = []
    private let queue = DispatchQueue(label: "dockdock.widget.recentfile", qos: .utility)

    /// Starts watching `folder` for widget instance `id` (idempotent; switches folder if it changed).
    func start(_ id: UUID, folder: String) {
        guard !folder.isEmpty else { return }
        if users[id] == folder { return }
        stop(id)
        users[id] = folder
        if watchers[folder] == nil {
            watchers[folder] = FWFolderWatcher(path: folder) { [weak self] in self?.scheduleScan(folder) }
        }
        scheduleScan(folder, delay: 0)
    }

    func stop(_ id: UUID) {
        guard let folder = users.removeValue(forKey: id) else { return }
        if !users.values.contains(folder) {
            watchers[folder]?.cancel()
            watchers[folder] = nil
        }
    }

    func refresh(_ folder: String) { scheduleScan(folder, delay: 0) }

    private func scheduleScan(_ folder: String, delay: Double = 0.4) {
        guard !pendingScan.contains(folder) else { return }
        pendingScan.insert(folder)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.pendingScan.remove(folder)
            self.queue.async {
                let newest = Self.newestFile(in: folder)
                DispatchQueue.main.async { self.apply(newest, folder: folder) }
            }
        }
    }

    private func apply(_ newest: URL?, folder: String) {
        if latest[folder] != newest { latest[folder] = newest }
        if let newest { makeThumb(newest) }
        let keep = Set(latest.values.map(\.path))
        if thumbs.keys.contains(where: { !keep.contains($0) }) {
            thumbs = thumbs.filter { keep.contains($0.key) }
        }
    }

    private func makeThumb(_ url: URL) {
        let key = url.path
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let t = thumbs[key], t.date == date { return }
        guard !pendingThumbs.contains(key) else { return }
        pendingThumbs.insert(key)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 128, height: 128),
                                               scale: scale, representationTypes: .all)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingThumbs.remove(key)
                guard self.latest.values.contains(url) else { return }
                if let rep {
                    self.thumbs[key] = FWRecentThumb(image: rep.nsImage, isThumbnail: rep.type == .thumbnail, date: date)
                } else {
                    self.thumbs[key] = FWRecentThumb(image: NSWorkspace.shared.icon(forFile: key), isThumbnail: false, date: date)
                }
            }
        }
    }

    fileprivate static func newestFile(in folder: String) -> URL? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isPackageKey, .addedToDirectoryDateKey,
                                      .creationDateKey, .contentModificationDateKey]
        guard let list = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants, .skipsSubdirectoryDescendants]) else { return nil }
        let partial: Set<String> = ["crdownload", "part", "partial", "download", "tmp"]
        var best: (url: URL, date: Date)?
        for u in list where !partial.contains(u.pathExtension.lowercased()) {
            guard let v = try? u.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true || v.isPackage == true else { continue }
            let d = v.addedToDirectoryDate ?? v.creationDate ?? v.contentModificationDate ?? .distantPast
            if best == nil || d > best!.date { best = (u, d) }
        }
        return best?.url
    }
}

/// Representative static content for gallery previews.
fileprivate struct FWMockScreenshot: View {
    let size: CGFloat
    var body: some View {
        let w = size * 0.74, h = size * 0.48
        let r = RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
        ZStack {
            r.fill(LinearGradient(colors: [Color(red: 0.22, green: 0.52, blue: 0.96), Color(red: 0.64, green: 0.38, blue: 0.92)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 0) {
                HStack(spacing: w * 0.022) {
                    ForEach([Color.red, Color.yellow, Color.green], id: \.self) { c in
                        Circle().fill(c).frame(width: w * 0.04, height: w * 0.04)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, w * 0.035)
                .frame(height: h * 0.15)
                .background(Color(white: 0.9))
                VStack(alignment: .leading, spacing: h * 0.06) {
                    ForEach([0.8, 0.55, 0.68], id: \.self) { f in
                        Capsule().fill(Color(white: 0.8)).frame(width: w * 0.5 * f, height: h * 0.05)
                    }
                }
                .padding(w * 0.04)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.white)
            }
            .frame(width: w * 0.64, height: h * 0.66)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.02, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
        }
        .frame(width: w, height: h)
        .clipShape(r)
        .overlay(r.strokeBorder(Color.white.opacity(0.85), lineWidth: max(0.5, size * 0.02)))
        .shadow(color: .black.opacity(0.25), radius: size * 0.04, y: size * 0.02)
    }
}

fileprivate struct FWRecentInteraction: ViewModifier {
    let url: URL?
    let folder: String

    func body(content: Content) -> some View {
        if let url {
            content
                .onTapGesture { NSWorkspace.shared.open(url) }
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                .help(url.lastPathComponent)
        } else if !folder.isEmpty {
            content.onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: folder, isDirectory: true)) }
        } else {
            content
        }
    }
}

struct RecentFileWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = RecentFileWidgetModel.shared

    var body: some View {
        let s = ctx.size
        let source = FWRecentSource.from(ctx)
        let folder = ctx.interactive ? source.path : ""
        let url = ctx.interactive ? m.latest[folder] : nil
        ZStack {
            if !ctx.interactive {
                FWMockScreenshot(size: s)
            } else if let url {
                let thumb = m.thumbs[url.path]
                let isThumb = thumb?.isThumbnail ?? false
                let r = RoundedRectangle(cornerRadius: s * 0.05, style: .continuous)
                Image(nsImage: thumb?.image ?? NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(isThumb ? AnyShape(r) : AnyShape(Rectangle()))
                    .overlay { if isThumb { r.strokeBorder(Color.white.opacity(0.85), lineWidth: max(0.5, s * 0.02)) } }
                    .shadow(color: .black.opacity(isThumb ? 0.25 : 0.15), radius: s * 0.04, y: s * 0.02)
                    .frame(width: s * (isThumb ? 0.74 : 0.66), height: s * (isThumb ? 0.74 : 0.66))
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: s * 0.34, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: source.symbol)
                .font(.system(size: s * 0.14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: s * 0.26, height: s * 0.26)
                .background(Circle().fill(ctx.accent))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: max(0.5, s * 0.016)))
                .padding(s * 0.05)
        }
        .modifier(FWRecentInteraction(url: url, folder: folder))
        .onAppear { if ctx.interactive { m.start(ctx.item.id, folder: folder) } }
        .onDisappear { m.stop(ctx.item.id) }
        .onChange(of: folder) { _, f in if ctx.interactive { m.start(ctx.item.id, folder: f) } }
    }
}

struct RecentFileWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = RecentFileWidgetModel.shared

    var body: some View {
        let source = FWRecentSource.from(ctx)
        let folder = ctx.interactive ? source.path : ""
        let url = ctx.interactive ? m.latest[folder] : nil
        Button("Open") { if let url { NSWorkspace.shared.open(url) } }
            .disabled(url == nil)
        Button("Show in Finder") {
            if let url { fwReveal([url]) } else if !folder.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: folder)) }
        }
        Button("Copy") { if let url { fwCopyFile(url) } }
            .disabled(url == nil)
        Divider()
        Menu("Folder") {
            ForEach(FWRecentSource.allCases, id: \.self) { src in
                Button {
                    ctx.setConfig("folder", src.rawValue)
                } label: {
                    if src == source { Label(src.title, systemImage: "checkmark") } else { Text(src.title) }
                }
            }
        }
        Button("Open Folder") { if !folder.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: folder)) } }
        Button("Refresh") { if !folder.isEmpty { m.refresh(folder) } }
        Divider()
    }
}

// MARK: - Emoji (EmojiWidget)

fileprivate struct FWEmoji: Identifiable {
    let char: String
    let keywords: String
    var id: String { char }
}

fileprivate struct FWEmojiCategory {
    let name: String
    let icon: String
    let items: [FWEmoji]
}

fileprivate func fwParseEmoji(_ s: String) -> [FWEmoji] {
    var seen = Set<String>()
    return s.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: " ", maxSplits: 1)
        guard let first = parts.first else { return nil }
        let char = String(first)
        guard seen.insert(char).inserted else { return nil }
        let own = parts.count > 1 ? parts[1].lowercased() : ""
        return FWEmoji(char: char, keywords: own + " " + fwUnicodeName(char))
    }
}

/// The emoji's official English Unicode name(s), e.g. "😉" → "winking face", so search finds
/// every emoji by its proper name on top of the short hand-picked keywords.
fileprivate func fwUnicodeName(_ s: String) -> String {
    let m = NSMutableString(string: s)
    CFStringTransform(m, nil, kCFStringTransformToUnicodeName, false)
    return (m as String)
        .replacingOccurrences(of: "\\N{", with: " ", options: .literal)
        .replacingOccurrences(of: "}", with: " ")
        .replacingOccurrences(of: "VARIATION SELECTOR-16", with: "")
        .replacingOccurrences(of: "ZERO WIDTH JOINER", with: "")
        .lowercased()
}

fileprivate let fwEmojiCategories: [FWEmojiCategory] = [
    FWEmojiCategory(name: "Smileys", icon: "😀", items: fwParseEmoji("""
    😀 grin smile happy
    😃 smile happy
    😄 smile laugh
    😁 grin beam teeth
    😆 laugh squint
    😅 sweat relief
    🤣 rofl lol
    😂 lol joy tears
    🙂 smile slight
    🙃 upside down
    😉 wink
    😊 blush smile
    😇 angel halo innocent
    🥰 love hearts
    😍 heart eyes love
    🤩 star struck wow
    😘 kiss blow
    😗 kiss
    😋 yum tongue
    😛 tongue
    😜 tongue wink crazy
    🤪 zany crazy goofy
    🤑 money rich
    🤗 hug hugging
    🤭 giggle oops
    🤫 shush quiet
    🤔 hmm thinking
    🤐 zipper mouth
    🤨 raised eyebrow skeptical
    😐 neutral
    😑 expressionless
    😶 no mouth silent
    😏 smirk
    😒 unamused
    🙄 eye roll
    😬 grimace awkward
    😮‍💨 exhale sigh
    😌 relieved
    😔 pensive sad
    😪 sleepy
    🤤 drool
    😴 sleeping zzz
    😷 mask sick
    🤒 fever sick
    🤕 hurt injured
    🤢 nauseated
    🤮 vomit puke sick
    🤧 sneeze cold
    🥵 hot
    🥶 cold freezing
    🥴 woozy
    🤯 mind blown
    🤠 cowboy
    🥳 party celebrate
    😎 cool sunglasses
    🤓 nerd glasses
    🧐 monocle
    😕 confused
    😟 worried
    🙁 sad frown
    😮 surprised
    😲 astonished
    😳 flushed embarrassed
    🥺 pleading
    😨 fearful scared
    😰 anxious
    😢 cry tear
    😭 sobbing cry
    😱 scream
    😞 disappointed
    😩 weary
    😫 tired
    🥱 yawn
    😤 huff triumph
    😡 angry pouting
    😠 angry
    🤬 swear cursing
    😈 devil
    💀 skull dead
    💩 poop
    🤡 clown
    👻 ghost
    👽 alien
    🤖 robot
    😺 cat
    😻 cat love
    🙈 see no evil monkey
    🙉 hear no evil
    🙊 speak no evil
    """)),
    FWEmojiCategory(name: "People", icon: "👋", items: fwParseEmoji("""
    👋 wave hello
    🤚 stop raised back hand
    ✋ stop high five raised hand
    👌 ok perfect hand
    🤌 pinched
    🤏 pinch small
    ✌️ peace victory
    🤞 fingers crossed luck
    🤟 love you
    🤘 rock horns metal
    🤙 call me shaka
    👈 point left
    👉 point right
    👆 point up
    👇 point down
    ☝️ index up
    👍 like thumbs up yes
    👎 dislike thumbs down no
    ✊ fist
    👊 fist bump punch
    👏 clap applause
    🙌 raise hands celebrate
    👐 open hands
    🤲 palms up
    🤝 handshake deal
    🙏 please thanks pray
    ✍️ write
    💅 nail polish
    💪 strong muscle flex
    🧠 brain
    👀 eyes look
    👄 mouth lips
    👶 baby
    🧒 child kid
    👦 boy
    👧 girl
    🧑 person
    👨 man
    👩 woman
    👴 old man grandpa
    👵 old woman grandma
    🧑‍💻 developer coder laptop
    🧑‍🏫 teacher
    🧑‍⚕️ doctor health
    🧑‍🍳 chef cook
    🧑‍🚀 astronaut
    🦸 superhero
    🧙 wizard
    🧑‍🎄 santa claus christmas
    🤷 shrug
    🤦 facepalm
    🙋 raise hand
    🙅 no gesture
    🙆 ok gesture
    💁 tipping hand
    🏃 run running
    🚶 walk
    💃 dance
    🕺 dance man disco
    👫 couple
    👪 family
    🗣️ speaking
    """)),
    FWEmojiCategory(name: "Nature", icon: "🐶", items: fwParseEmoji("""
    🐶 dog puppy
    🐱 cat
    🐭 mouse
    🐹 hamster
    🐰 rabbit bunny
    🦊 fox
    🐻 bear
    🐼 panda
    🐨 koala
    🐯 tiger
    🦁 lion
    🐮 cow
    🐷 pig
    🐸 frog
    🐵 monkey
    🐔 chicken
    🐧 penguin
    🐦 bird
    🦆 duck
    🦅 eagle
    🦉 owl
    🐺 wolf
    🐴 horse
    🦄 unicorn
    🐝 bee
    🦋 butterfly
    🐌 snail
    🐞 ladybug
    🐢 turtle
    🐍 snake
    🐙 octopus
    🦀 crab
    🐟 fish
    🐬 dolphin
    🐳 whale
    🦈 shark
    🦌 deer reindeer moose
    🐘 elephant
    🌵 cactus
    🎄 christmas tree
    🌲 evergreen tree
    🌳 tree
    🌴 palm
    🍀 clover luck
    🍁 maple autumn
    🍂 fallen leaves autumn
    🌷 tulip
    🌹 rose
    🌻 sunflower
    🌸 blossom
    💐 bouquet flowers
    🍄 mushroom
    🌍 globe earth world
    🌙 moon
    ⭐ star
    🌟 glowing star
    ☀️ sun
    ⛅ partly cloudy
    ☁️ sky cloud
    🌧️ rain
    ⛈️ storm thunder
    ❄️ snowflake snow
    ☃️ snowman
    🌈 rainbow
    ⚡ lightning
    🔥 fire hot lit
    💧 drop water
    🌊 wave ocean
    """)),
    FWEmojiCategory(name: "Food", icon: "🍎", items: fwParseEmoji("""
    🍎 apple
    🍐 pear
    🍊 orange
    🍋 lemon
    🍌 banana
    🍉 watermelon
    🍇 grapes
    🍓 strawberry
    🫐 blueberries
    🍒 cherries
    🍑 peach
    🥭 mango
    🍍 pineapple
    🥥 coconut
    🥝 kiwi
    🍅 tomato
    🥑 avocado
    🥦 broccoli
    🥕 carrot
    🌽 corn
    🌶️ chili pepper
    🥔 potato
    🧄 garlic
    🧅 onion
    🥐 croissant
    🍞 bread
    🥖 baguette
    🧀 cheese
    🥚 egg
    🍳 egg cooking breakfast
    🥓 bacon
    🥞 pancakes
    🧇 waffle
    🍗 chicken leg
    🍔 hamburger burger
    🍟 fries
    🍕 pizza
    🌭 hot dog
    🥪 sandwich
    🌮 taco
    🌯 burrito
    🥗 salad
    🍝 pasta
    🍜 ramen noodles
    🍣 sushi
    🍤 shrimp
    🍦 ice cream
    🍰 cake
    🎂 birthday cake
    🧁 cupcake
    🍪 cookie
    🍫 chocolate
    🍬 candy
    🍭 lollipop
    🍿 popcorn
    ☕ coffee tea
    🍵 tea green tea
    🧃 juice
    🥤 soda drink
    🍺 beer
    🍻 cheers beers
    🥂 champagne cheers
    🍷 wine
    🍸 cocktail drink
    🧊 ice
    """)),
    FWEmojiCategory(name: "Activities", icon: "⚽", items: fwParseEmoji("""
    ⚽ soccer football
    🏀 basketball
    🏈 football
    ⚾ baseball
    🎾 tennis
    🏐 volleyball
    🏓 ping pong
    🏸 badminton
    🏒 hockey
    ⛳ golf
    🎣 fishing
    🎿 ski skiing
    ⛷️ skier
    🏂 snowboard
    ⛸️ ice skate
    🏋️ weight lifting gym
    🚴 bike cycling
    🏊 swim
    🧘 yoga meditation
    🏆 trophy winner
    🥇 gold medal first
    🥈 silver medal
    🥉 bronze medal
    🏅 medal
    🎉 party popper tada
    🎊 confetti
    🎈 balloon
    🎁 present gift
    🎃 halloween pumpkin
    🎆 fireworks
    🎮 gaming video game
    🕹️ joystick
    🎲 dice game
    ♟️ chess
    🧩 puzzle
    🎯 target bullseye
    🎨 art palette
    🎭 theater
    🎬 movie
    🎤 karaoke microphone
    🎧 headphones music
    🎵 music
    🎶 music notes
    🎸 guitar
    🎹 piano keyboard
    🥁 drum
    🎻 violin
    🎺 trumpet
    """)),
    FWEmojiCategory(name: "Travel", icon: "✈️", items: fwParseEmoji("""
    🚗 car
    🚕 taxi cab
    🚌 bus
    🏎️ race car
    🚓 police car
    🚑 ambulance
    🚒 fire engine
    🚚 truck
    🚜 tractor
    🛴 scooter
    🚲 bicycle bike
    🏍️ motorcycle
    🚨 siren
    🚂 train locomotive
    🚆 train
    🚇 metro subway
    🚊 tram
    ✈️ fly airplane plane flight
    🛫 takeoff departure
    🛬 arrival
    🚀 rocket launch
    🛸 ufo flying saucer
    🚁 helicopter
    ⛵ sailboat
    🚤 speedboat
    🛳️ ship
    ⛴️ ferry
    ⚓ anchor
    ⛽ fuel gas
    🗺️ map
    🧭 compass
    🏔️ mountain snow
    ⛰️ mountain
    🏕️ camping tent
    🏖️ beach
    🏝️ island
    🏠 house home
    🏡 house garden
    🏢 office building
    🏥 hospital
    🏫 school
    🏰 castle
    ⛪ church
    🗼 tower
    🌉 bridge
    🌃 night city
    🌅 sunrise
    🧳 luggage
    🎡 ferris wheel
    """)),
    FWEmojiCategory(name: "Objects", icon: "💡", items: fwParseEmoji("""
    ⌚ watch
    📱 mobile phone iphone
    💻 laptop mac computer
    ⌨️ keyboard
    🖥️ desktop computer
    🖨️ printer
    🖱️ mouse
    💾 save floppy
    💿 cd disk
    📷 camera
    📸 camera flash photo
    🎥 video camera
    📺 tv television
    📻 radio
    🔋 battery
    🔌 plug
    💡 idea bulb
    🔦 flashlight
    🕯️ candle
    🗑️ trash bin
    💰 money bag
    💵 dollar money
    💳 credit card
    🧾 receipt
    ✉️ envelope mail email
    📧 email
    📦 package box
    📝 memo
    ✏️ pencil
    🖊️ pen
    📌 pin
    📎 paperclip
    ✂️ scissors
    📁 folder
    📂 open folder
    📅 calendar date
    📊 chart bar
    📈 chart up increase
    📉 chart down decrease
    📋 clipboard
    📚 books
    📖 book read
    🔖 bookmark
    🏷️ label tag
    🔒 lock locked
    🔓 unlock
    🔑 key
    🔨 hammer tool
    🔧 wrench tool
    ⚙️ gear settings
    🧲 magnet
    🧪 test tube lab
    🔬 microscope
    🔭 telescope
    💊 pill medicine
    🩹 bandage
    🛒 shopping cart
    🎒 backpack
    👓 glasses
    👕 shirt
    👟 sneaker shoe
    🧢 cap
    ☂️ umbrella
    🔔 bell notification
    ⏰ alarm clock
    ⏳ hourglass
    🧸 teddy bear
    """)),
    FWEmojiCategory(name: "Symbols", icon: "❤️", items: fwParseEmoji("""
    ❤️ heart love red
    🧡 orange heart
    💛 yellow heart
    💚 green heart
    💙 blue heart
    💜 purple heart
    🖤 black heart
    🤍 white heart
    💔 broken heart
    💕 two hearts
    💖 sparkling heart
    💯 100 perfect
    ✅ ok check done
    ☑️ checkbox
    ✔️ check mark
    ❌ cross wrong no
    ❗ exclamation important
    ❓ question
    ‼️ double exclamation
    ⚠️ warning
    🚫 prohibited no
    ⛔ no entry
    ♻️ recycle
    ✨ sparkles magic
    💥 boom collision
    💫 dizzy
    💬 speech bubble message
    💭 thought bubble
    💤 zzz sleep
    🔴 red circle
    🟠 orange circle
    🟡 yellow circle
    🟢 green circle
    🔵 blue circle
    🟣 purple circle
    ⚫ black circle
    ⚪ white circle
    ➕ plus
    ➖ minus
    ➗ divide
    ✖️ multiply
    🔁 repeat
    🔄 refresh
    ➡️ arrow right
    ⬅️ arrow left
    ⬆️ arrow up
    ⬇️ arrow down
    🆗 ok
    🆕 new
    🆓 free
    ©️ copyright
    ®️ registered
    ™️ trademark
    #️⃣ hash
    ☮️ peace
    ☯️ yin yang
    """)),
    FWEmojiCategory(name: "Flags", icon: "🏳️", items: fwParseEmoji("""
    🇳🇴 norway norwegian
    🇸🇪 sweden swedish
    🇩🇰 denmark danish
    🇫🇮 finland finnish
    🇮🇸 iceland
    🇬🇧 england uk britain
    🇺🇸 united states
    🇨🇦 canada
    🇩🇪 germany
    🇫🇷 france
    🇪🇸 spain
    🇮🇹 italy
    🇳🇱 netherlands
    🇵🇱 poland
    🇺🇦 ukraine
    🇬🇷 greece
    🇵🇹 portugal
    🇯🇵 japan
    🇨🇳 china
    🇮🇳 india
    🇧🇷 brazil
    🇦🇺 australia
    🇪🇺 eu europe
    🏳️‍🌈 pride rainbow
    🏴‍☠️ pirate
    🏁 finish checkered
    🚩 red flag
    🏳️ white flag
    🏴 black flag
    """)),
]

fileprivate let fwEmojiIndex: [String: FWEmoji] = {
    var d: [String: FWEmoji] = [:]
    for c in fwEmojiCategories { for e in c.items where d[e.char] == nil { d[e.char] = e } }
    return d
}()

fileprivate func fwEmojiSearch(_ query: String) -> [FWEmoji] {
    let words = query.lowercased().split(separator: " ").map(String.init)
    guard !words.isEmpty else { return [] }
    var seen = Set<String>()
    var out: [FWEmoji] = []
    for c in fwEmojiCategories {
        let cat = c.name.lowercased()
        for e in c.items where !seen.contains(e.char) {
            let hay = e.keywords + " " + cat
            if words.allSatisfy({ hay.contains($0) || e.char == $0 }) {
                seen.insert(e.char)
                out.append(e)
            }
        }
    }
    return out
}

final class EmojiWidgetModel: ObservableObject {
    static let shared = EmojiWidgetModel()
    @Published var query = ""
    @Published var category = 0
    @Published var hovered: String?
    @Published private var revision = 0
    private var recentCache: [UUID: [String]] = [:]
    static let maxRecent = 9

    func recent(_ ctx: WidgetContext) -> [String] {
        if let r = recentCache[ctx.item.id] { return r }
        let r = (ctx.config["recent"] ?? "").split(separator: " ").map(String.init)
        recentCache[ctx.item.id] = r
        return r
    }

    func pick(_ e: String, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        fwCopyString(e)
        var r = recent(ctx)
        r.removeAll { $0 == e }
        r.insert(e, at: 0)
        if r.count > Self.maxRecent { r = Array(r.prefix(Self.maxRecent)) }
        recentCache[ctx.item.id] = r
        revision &+= 1
        ctx.setConfig("recent", r.joined(separator: " "))
        hovered = nil
        ctx.closePopover()
    }
}

struct EmojiWidget: View {
    let ctx: WidgetContext
    var body: some View {
        Text("😀")
            .font(.system(size: ctx.size * 0.5))
            .tile(width: ctx.size, height: ctx.size, enabled: ctx.tiles)
            .onTapGesture { ctx.openPopover() }
    }
}

struct EmojiWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = EmojiWidgetModel.shared
    private static let cell: CGFloat = 34
    private static let count = 9
    private let cols = Array(repeating: GridItem(.fixed(EmojiWidgetPopover.cell), spacing: 2), count: EmojiWidgetPopover.count)

    var body: some View {
        let q = m.query.trimmingCharacters(in: .whitespaces)
        let cat = fwEmojiCategories[min(max(m.category, 0), fwEmojiCategories.count - 1)]
        let items = q.isEmpty ? cat.items : fwEmojiSearch(q)
        let recent = ctx.interactive ? m.recent(ctx) : ["👍", "😂", "❤️", "🎉", "🙏", "😅", "🔥"]
        VStack(alignment: .leading, spacing: 8) {
            searchField(items)
            if q.isEmpty {
                tabs
                if !recent.isEmpty {
                    sectionTitle("Recently Used")
                    HStack(spacing: 2) {
                        ForEach(recent.prefix(EmojiWidgetModel.maxRecent), id: \.self) { e in cellView(e) }
                    }
                }
                sectionTitle(cat.name)
            } else {
                sectionTitle(items.isEmpty ? "No Results" : "Results for “\(q)”")
            }
            gridContainer(items)
            footer
        }
        .padding(12)
        .frame(width: CGFloat(Self.count) * Self.cell + CGFloat(Self.count - 1) * 2 + 24)
        .onAppear {
            if ctx.interactive { m.query = ""; m.hovered = nil }
        }
    }

    private func searchField(_ items: [FWEmoji]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search – e.g. heart, happy, pizza", text: Binding(get: { m.query }, set: { m.query = $0 }))
                .textFieldStyle(.plain)
                .onSubmit { if let first = items.first { m.pick(first.char, ctx) } }
            if !m.query.isEmpty {
                Button { m.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(fwEmojiCategories.indices, id: \.self) { i in
                let selected = i == m.category
                Button { m.category = i } label: {
                    Text(fwEmojiCategories[i].icon)
                        .font(.system(size: 16))
                        .frame(width: Self.cell, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selected ? ctx.accent.opacity(0.22) : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(selected ? ctx.accent.opacity(0.6) : Color.clear, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(fwEmojiCategories[i].name)
            }
        }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    @ViewBuilder private func gridContainer(_ items: [FWEmoji]) -> some View {
        let grid = LazyVGrid(columns: cols, spacing: 2) {
            ForEach(items) { e in cellView(e.char) }
        }
        if ctx.interactive {
            ScrollView { grid }.frame(height: 214)
        } else {
            grid.frame(height: 214, alignment: .top).clipped()
        }
    }

    private func cellView(_ e: String) -> some View {
        let hovered = m.hovered == e
        return Button { m.pick(e, ctx) } label: {
            Text(e)
                .font(.system(size: 22))
                .frame(width: Self.cell, height: Self.cell)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovered ? ctx.accent.opacity(0.2) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            if h { m.hovered = e } else if m.hovered == e { m.hovered = nil }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let h = m.hovered {
                Text(h).font(.system(size: 18))
                Text((fwEmojiIndex[h]?.keywords ?? "").split(separator: " ").prefix(4).joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Image(systemName: "doc.on.clipboard").font(.system(size: 11)).foregroundStyle(.secondary)
                Text("Click to copy to the clipboard")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 22)
    }
}

// MARK: - Converter (ConverterWidget)

fileprivate struct FWUnit {
    let name: String
    let short: String
    let unit: Dimension
}

fileprivate struct FWUnitCategory {
    let name: String
    let symbol: String
    let units: [FWUnit]
    let from: Int
    let to: Int
}

fileprivate let fwConverterCategories: [FWUnitCategory] = [
    FWUnitCategory(name: "Length", symbol: "ruler", units: [
        FWUnit(name: "Millimeter", short: "mm", unit: UnitLength.millimeters),
        FWUnit(name: "Centimeter", short: "cm", unit: UnitLength.centimeters),
        FWUnit(name: "Meter", short: "m", unit: UnitLength.meters),
        FWUnit(name: "Kilometer", short: "km", unit: UnitLength.kilometers),
        FWUnit(name: "Scandinavian Mile (10 km)", short: "smi", unit: UnitLength.scandinavianMiles),
        FWUnit(name: "Inch", short: "in", unit: UnitLength.inches),
        FWUnit(name: "Foot", short: "ft", unit: UnitLength.feet),
        FWUnit(name: "Yard", short: "yd", unit: UnitLength.yards),
        FWUnit(name: "Mile", short: "mi", unit: UnitLength.miles),
        FWUnit(name: "Nautical Mile", short: "nmi", unit: UnitLength.nauticalMiles),
    ], from: 2, to: 6),
    FWUnitCategory(name: "Weight", symbol: "scalemass", units: [
        FWUnit(name: "Milligram", short: "mg", unit: UnitMass.milligrams),
        FWUnit(name: "Gram", short: "g", unit: UnitMass.grams),
        FWUnit(name: "Kilogram", short: "kg", unit: UnitMass.kilograms),
        FWUnit(name: "Metric Ton", short: "t", unit: UnitMass.metricTons),
        FWUnit(name: "Ounce", short: "oz", unit: UnitMass.ounces),
        FWUnit(name: "Pound", short: "lb", unit: UnitMass.pounds),
        FWUnit(name: "Stone", short: "st", unit: UnitMass.stones),
    ], from: 2, to: 5),
    FWUnitCategory(name: "Temperature", symbol: "thermometer.medium", units: [
        FWUnit(name: "Celsius", short: "°C", unit: UnitTemperature.celsius),
        FWUnit(name: "Fahrenheit", short: "°F", unit: UnitTemperature.fahrenheit),
        FWUnit(name: "Kelvin", short: "K", unit: UnitTemperature.kelvin),
    ], from: 0, to: 1),
    FWUnitCategory(name: "Volume", symbol: "drop", units: [
        FWUnit(name: "Milliliter", short: "ml", unit: UnitVolume.milliliters),
        FWUnit(name: "Centiliter", short: "cl", unit: UnitVolume.centiliters),
        FWUnit(name: "Deciliter", short: "dl", unit: UnitVolume.deciliters),
        FWUnit(name: "Liter", short: "l", unit: UnitVolume.liters),
        FWUnit(name: "Cubic Meter", short: "m³", unit: UnitVolume.cubicMeters),
        FWUnit(name: "Teaspoon (US)", short: "tsp", unit: UnitVolume.teaspoons),
        FWUnit(name: "Tablespoon (US)", short: "tbsp", unit: UnitVolume.tablespoons),
        FWUnit(name: "Cup (US)", short: "cup", unit: UnitVolume.cups),
        FWUnit(name: "Fluid Ounce (US)", short: "fl oz", unit: UnitVolume.fluidOunces),
        FWUnit(name: "Pint (US)", short: "pt", unit: UnitVolume.pints),
        FWUnit(name: "Gallon (US)", short: "gal", unit: UnitVolume.gallons),
        FWUnit(name: "Gallon (UK)", short: "imp gal", unit: UnitVolume.imperialGallons),
    ], from: 2, to: 7),
    FWUnitCategory(name: "Speed", symbol: "speedometer", units: [
        FWUnit(name: "Meter per Second", short: "m/s", unit: UnitSpeed.metersPerSecond),
        FWUnit(name: "Kilometer per Hour", short: "km/h", unit: UnitSpeed.kilometersPerHour),
        FWUnit(name: "Miles per Hour", short: "mph", unit: UnitSpeed.milesPerHour),
        FWUnit(name: "Knot", short: "kn", unit: UnitSpeed.knots),
    ], from: 1, to: 2),
    FWUnitCategory(name: "Area", symbol: "square.dashed", units: [
        FWUnit(name: "Square Centimeter", short: "cm²", unit: UnitArea.squareCentimeters),
        FWUnit(name: "Square Meter", short: "m²", unit: UnitArea.squareMeters),
        FWUnit(name: "Decare", short: "daa", unit: UnitArea(symbol: "daa", converter: UnitConverterLinear(coefficient: 1000))),
        FWUnit(name: "Hectare", short: "ha", unit: UnitArea.hectares),
        FWUnit(name: "Square Kilometer", short: "km²", unit: UnitArea.squareKilometers),
        FWUnit(name: "Square Inch", short: "in²", unit: UnitArea.squareInches),
        FWUnit(name: "Square Foot", short: "ft²", unit: UnitArea.squareFeet),
        FWUnit(name: "Acre", short: "ac", unit: UnitArea.acres),
        FWUnit(name: "Square Mile", short: "mi²", unit: UnitArea.squareMiles),
    ], from: 1, to: 6),
    FWUnitCategory(name: "Data", symbol: "externaldrive", units: [
        FWUnit(name: "Bit", short: "bit", unit: UnitInformationStorage.bits),
        FWUnit(name: "Byte", short: "B", unit: UnitInformationStorage.bytes),
        FWUnit(name: "Kilobyte", short: "kB", unit: UnitInformationStorage.kilobytes),
        FWUnit(name: "Megabyte", short: "MB", unit: UnitInformationStorage.megabytes),
        FWUnit(name: "Gigabyte", short: "GB", unit: UnitInformationStorage.gigabytes),
        FWUnit(name: "Terabyte", short: "TB", unit: UnitInformationStorage.terabytes),
        FWUnit(name: "Kibibyte", short: "KiB", unit: UnitInformationStorage.kibibytes),
        FWUnit(name: "Mebibyte", short: "MiB", unit: UnitInformationStorage.mebibytes),
        FWUnit(name: "Gibibyte", short: "GiB", unit: UnitInformationStorage.gibibytes),
        FWUnit(name: "Tebibyte", short: "TiB", unit: UnitInformationStorage.tebibytes),
        FWUnit(name: "Megabit", short: "Mbit", unit: UnitInformationStorage.megabits),
        FWUnit(name: "Gigabit", short: "Gbit", unit: UnitInformationStorage.gigabits),
    ], from: 4, to: 8),
]

fileprivate func fwParseNumber(_ s: String) -> Double? {
    let cleaned = s.trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "\u{00A0}", with: "")
        .replacingOccurrences(of: "\u{202F}", with: "")
        .replacingOccurrences(of: " ", with: "")
        .replacingOccurrences(of: "−", with: "-")
        .replacingOccurrences(of: ",", with: ".")
    guard !cleaned.isEmpty, let v = Double(cleaned), v.isFinite else { return nil }
    return v
}

fileprivate func fwFormatNumber(_ v: Double, grouping: Bool = true) -> String {
    guard v.isFinite else { return "–" }
    let f = NumberFormatter()
    f.locale = appLocale
    let a = abs(v)
    if a != 0 && (a >= 1e15 || a < 1e-6) {
        f.numberStyle = .scientific
        f.maximumFractionDigits = 6
    } else {
        f.numberStyle = .decimal
        f.usesSignificantDigits = true
        f.minimumSignificantDigits = 1
        f.maximumSignificantDigits = 9
        f.usesGroupingSeparator = grouping
    }
    return f.string(from: NSNumber(value: v)) ?? String(v)
}

fileprivate struct FWConverterState {
    var cat: Int
    var from: Int
    var to: Int
    var input: String
}

final class ConverterWidgetModel: ObservableObject {
    static let shared = ConverterWidgetModel()
    @Published fileprivate var states: [UUID: FWConverterState] = [:]
    /// Item id whose result was just copied (shows a check mark briefly).
    @Published var copied: UUID?

    fileprivate func state(_ ctx: WidgetContext) -> FWConverterState {
        if let s = states[ctx.item.id] { return s }
        let parts = (ctx.config["units"] ?? "").split(separator: ",").compactMap { Int($0) }
        if parts.count == 3, fwConverterCategories.indices.contains(parts[0]) {
            let n = fwConverterCategories[parts[0]].units.count
            if (0..<n).contains(parts[1]), (0..<n).contains(parts[2]) {
                return FWConverterState(cat: parts[0], from: parts[1], to: parts[2], input: "1")
            }
        }
        let c = fwConverterCategories[0]
        return FWConverterState(cat: 0, from: c.from, to: c.to, input: "1")
    }

    fileprivate func update(_ ctx: WidgetContext, _ change: (inout FWConverterState) -> Void) {
        let old = state(ctx)
        var s = old
        change(&s)
        s.cat = min(max(s.cat, 0), fwConverterCategories.count - 1)
        let n = fwConverterCategories[s.cat].units.count
        s.from = min(max(s.from, 0), n - 1)
        s.to = min(max(s.to, 0), n - 1)
        states[ctx.item.id] = s
        if ctx.interactive, s.cat != old.cat || s.from != old.from || s.to != old.to {
            ctx.setConfig("units", "\(s.cat),\(s.from),\(s.to)")
        }
    }

    func selectCategory(_ i: Int, _ ctx: WidgetContext) {
        let c = fwConverterCategories[i]
        update(ctx) { $0.cat = i; $0.from = c.from; $0.to = c.to }
    }

    func swap(_ ctx: WidgetContext) {
        update(ctx) { s in let f = s.from; s.from = s.to; s.to = f }
    }

    func copy(_ text: String, _ ctx: WidgetContext) {
        guard ctx.interactive else { return }
        fwCopyString(text)
        let id = ctx.item.id
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            if self?.copied == id { self?.copied = nil }
        }
    }
}

struct ConverterWidget: View {
    let ctx: WidgetContext
    var body: some View {
        let s = ctx.size
        VStack(spacing: s * 0.06) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: s * 0.28, weight: .semibold))
                .foregroundStyle(ctx.accent)
            Text("Convert")
                .font(.system(size: s * 0.17, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .onTapGesture { ctx.openPopover() }
    }
}

struct ConverterWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = ConverterWidgetModel.shared

    var body: some View {
        let st = m.state(ctx)
        let cat = fwConverterCategories[st.cat]
        let from = cat.units[st.from]
        let to = cat.units[st.to]
        let value = fwParseNumber(st.input)
        let result = value.map { Measurement(value: $0, unit: from.unit).converted(to: to.unit).value }
        let copied = m.copied == ctx.item.id
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.arrow.right").foregroundStyle(ctx.accent)
                Text("Converter").font(.headline)
                Spacer()
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(fwConverterCategories.indices, id: \.self) { i in
                    categoryChip(i, selected: i == st.cat)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                fieldLabel("From")
                HStack(spacing: 8) {
                    TextField("Value", text: Binding(get: { m.state(ctx).input },
                                                     set: { v in m.update(ctx) { $0.input = v } }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                    unitPicker(cat, selection: Binding(get: { m.state(ctx).from },
                                                       set: { v in m.update(ctx) { $0.from = v } }))
                }
            }
            .padding(10)
            .background(card)

            HStack {
                Spacer()
                Button { m.swap(ctx) } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ctx.accent)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(ctx.accent.opacity(0.15)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Swap Units")
                Spacer()
            }
            .padding(.vertical, -6)

            VStack(alignment: .leading, spacing: 4) {
                fieldLabel("To")
                HStack(spacing: 8) {
                    Text(result.map { fwFormatNumber($0) } ?? "–")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(result == nil ? Color.secondary : ctx.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    unitPicker(cat, selection: Binding(get: { m.state(ctx).to },
                                                       set: { v in m.update(ctx) { $0.to = v } }))
                }
            }
            .padding(10)
            .background(card)

            HStack(spacing: 8) {
                Text(value.flatMap { v in result.map { "\(fwFormatNumber(v)) \(from.short) = \(fwFormatNumber($0)) \(to.short)" } }
                     ?? "Enter a number")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Button {
                    if let result { m.copy(fwFormatNumber(result, grouping: false), ctx) }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .controlSize(.small)
                .disabled(result == nil)
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06))
    }

    private func fieldLabel(_ s: String) -> some View {
        Text(s.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }

    private func categoryChip(_ i: Int, selected: Bool) -> some View {
        let c = fwConverterCategories[i]
        return Button { m.selectCategory(i, ctx) } label: {
            VStack(spacing: 3) {
                Image(systemName: c.symbol).font(.system(size: 13, weight: .medium))
                Text(c.name).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? ctx.accent : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? ctx.accent.opacity(0.16) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? ctx.accent.opacity(0.55) : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func unitPicker(_ cat: FWUnitCategory, selection: Binding<Int>) -> some View {
        Picker("", selection: selection) {
            ForEach(cat.units.indices, id: \.self) { i in
                Text("\(cat.units[i].name) (\(cat.units[i].short))").tag(i)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}
