import AppKit
import ImageIO
import SwiftUI

// App widgets, part 3: Screenshots (a shelf of the latest ones), Downloads (what is coming in), Recent Documents (what you
// had open lately, any app) and Timesheet (a work timer with a weekly target). Registered in AppWidgets.swift.
// Files are read the way Recent File reads them (the Files & Folders prompt macOS already shows); no network.

// MARK: - Screenshots

enum AWShots {
    /// What macOS calls screen captures in the languages it ships in; the extended attribute is checked as well.
    static let prefixes = ["Screenshot", "Screen Shot", "Screen Recording", "Skjermbilde", "Skjermopptak", "Bildschirmfoto", "Bildschirmaufnahme",
                           "Capture d’écran", "Capture d'écran", "Enregistrement", "Captura de pantalla", "Grabación de pantalla", "Schermafbeelding",
                           "Schermopname", "Skärmavbild", "Skærmbillede", "Näyttökuva", "Istantanea", "Registrazione schermo"]
    static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "pdf"]
    static let videoTypes: Set<String> = ["mov", "mp4"]

    static func isScreenCapture(name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard imageTypes.contains(ext) || videoTypes.contains(ext) else { return false }
        return prefixes.contains { name.hasPrefix($0) }
    }

    /// macOS marks its own captures with this attribute, whatever language the file name is in.
    static func hasCaptureMark(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    struct File: Equatable, Identifiable {
        let url: URL
        let date: Date
        var id: String { url.path }
        var isVideo: Bool { videoTypes.contains(url.pathExtension.lowercased()) }
    }

    static func newest(_ files: [File], count: Int) -> [File] {
        Array(files.sorted { $0.date != $1.date ? $0.date > $1.date : $0.url.path < $1.url.path }.prefix(count))
    }

    /// "now", "5 min", "3 h", "2 d".
    static func age(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60) min" }
        if s < 86400 { return "\(s / 3600) h" }
        return "\(s / 86400) d"
    }

    /// The folder screenshots go to (System Settings ▸ Screenshot ▸ Save to), else the Desktop.
    static func folder() -> URL {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        guard let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return desktop }
        let p = (raw as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue ? URL(fileURLWithPath: p, isDirectory: true) : desktop
    }

    static func scan(_ dir: URL) -> [File] {
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return urls.compactMap { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            guard v?.isRegularFile == true, isScreenCapture(name: u.lastPathComponent) || (imageTypes.union(videoTypes).contains(u.pathExtension.lowercased()) && hasCaptureMark(u)) else { return nil }
            return File(url: u, date: v?.creationDate ?? v?.contentModificationDate ?? .distantPast)
        }
    }

    static func thumbnail(_ url: URL, maxPixel: Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

final class AWShotsModel: ObservableObject {
    static let shared = AWShotsModel()
    @Published private(set) var shots: [AWShots.File] = []
    @Published private(set) var thumbs: [String: NSImage] = [:]
    @Published private(set) var loaded = false
    private var sampler: NWSampler?
    private var busy = false
    var folder: URL { AWShots.folder() }

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 5, tick: { [weak self] in self?.refresh() }) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    func refresh() {
        guard !busy else { return }
        busy = true
        let dir = AWShots.folder()
        let have = Set(thumbs.keys)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let top = AWShots.newest(AWShots.scan(dir), count: 6)
            var made: [String: NSImage] = [:]
            for f in top where !have.contains(f.id) && !f.isVideo { if let t = AWShots.thumbnail(f.url, maxPixel: 300) { made[f.id] = t } }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if top != self.shots { withAnimation(WMMotion.ease(WMMotion.reduceMotion, .smooth(duration: 0.4))) { self.shots = top } }
                let keep = Set(top.map(\.id))
                var t = self.thumbs.filter { keep.contains($0.key) }
                for (k, v) in made { t[k] = v }
                if t.count != self.thumbs.count || !made.isEmpty { self.thumbs = t }
                self.loaded = true
            }
        }
    }
}

private struct AWShotThumb: View {
    let file: AWShots.File?
    let image: NSImage?
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat
    let mock: Int

    var body: some View {
        let r = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let file {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().aspectRatio(contentMode: .fit).padding(width * 0.12)
            } else {
                // A drawn stand-in for gallery previews: a window on a gradient.
                LinearGradient(colors: mock == 0 ? [.indigo, .teal] : (mock == 1 ? [.orange, .pink] : [.green, .cyan]), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius * 0.4, style: .continuous).fill(Color.white.opacity(0.7))
                            .frame(width: width * 0.62, height: height * 0.5).offset(x: width * 0.04, y: height * 0.05)
                    }
            }
        }
        .frame(width: width, height: height)
        .clipShape(r)
        .overlay(r.strokeBorder(Color.white.opacity(0.85), lineWidth: max(0.5, width * 0.025)))
        .shadow(color: .black.opacity(0.25), radius: width * 0.05, y: width * 0.025)
    }
}

struct ScreenshotsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWShotsModel.shared
    var body: some View {
        let s = ctx.size
        let live = ctx.interactive
        let shots = live ? Array(model.shots.prefix(3)) : []
        let h = s * 0.62, w = s * 0.65
        HStack(spacing: s * 0.07) {
            if !live {
                ForEach(0..<3, id: \.self) { i in AWShotThumb(file: nil, image: nil, width: w, height: h, radius: s * 0.1, mock: i) }
            } else if shots.isEmpty {
                Image(systemName: "camera.viewfinder").font(.system(size: s * 0.34)).foregroundStyle(.secondary)
                Text(model.loaded ? "No screenshots yet" : "Looking…").font(.system(size: s * 0.15, weight: .medium)).foregroundStyle(.secondary)
            } else {
                ForEach(shots) { f in
                    AWShotThumb(file: f, image: model.thumbs[f.id], width: w, height: h, radius: s * 0.1, mock: 0)
                        .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .opacity))
                        .onTapGesture { NSWorkspace.shared.open(f.url) }
                        .onDrag { NSItemProvider(contentsOf: f.url) ?? NSItemProvider() }
                        .help("\(f.url.lastPathComponent), \(AWShots.age(Date().timeIntervalSince(f.date)))")
                        .accessibilityLabel("Screenshot, \(AWShots.age(Date().timeIntervalSince(f.date))) old")
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .padding(.horizontal, s * 0.1)
        .frame(width: s * 2.3, height: s, alignment: shots.isEmpty && live ? .center : .leading)
        .tile(width: s * 2.3, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
    }
}

struct ScreenshotsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWShotsModel.shared
    var body: some View {
        Button("Open Latest") { if let f = model.shots.first { NSWorkspace.shared.open(f.url) } }.disabled(model.shots.isEmpty)
        Button("Copy Latest") { if let f = model.shots.first, let img = NSImage(contentsOf: f.url) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([img]) } }
            .disabled(model.shots.first?.isVideo ?? true)
        Button("Show in Finder") { if let f = model.shots.first { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } else { NSWorkspace.shared.open(model.folder) } }
        Button("Take a Screenshot…") { NW.openApp("/System/Applications/Utilities/Screenshot.app") }
        Button("Refresh") { model.refresh() }
    }
}

// MARK: - Downloads

enum AWDownloads {
    /// Browsers write to these names while a download runs: Chrome and Edge .crdownload, Safari .download, Firefox .part, Opera .opdownload.
    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial", "opdownload"]

    static func isPartial(_ name: String) -> Bool { partialExtensions.contains((name as NSString).pathExtension.lowercased()) }

    struct Entry: Equatable, Identifiable {
        let url: URL
        let size: Int64
        let date: Date
        var id: String { url.path }
        /// A leftover partial file that nothing has written to for ten minutes is not a download in progress.
        var partial: Bool { AWDownloads.isPartial(url.lastPathComponent) && date.timeIntervalSinceNow > -600 }
        var name: String { url.lastPathComponent }
    }

    /// Bytes per second from two looks at the unfinished files (only files present both times count; a file that
    /// shrank or finished is not a rate).
    static func speed(before: [String: Int64], now: [String: Int64], seconds: TimeInterval) -> Double {
        guard seconds > 0.2 else { return 0 }
        let grown = now.reduce(Int64(0)) { sum, e in
            guard let old = before[e.key], e.value > old else { return sum }
            return sum + (e.value - old)
        }
        return Double(grown) / seconds
    }

    /// "3.2 MB/s", "840 kB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond >= 1_000_000 ? NW.number(bytesPerSecond / 1_000_000, decimals: 1) + " MB/s" : "\(Int((bytesPerSecond / 1000).rounded())) kB/s"
    }

    /// Finished files that arrived on the day of `now`.
    static func finishedToday(_ entries: [Entry], now: Date, calendar: Calendar = appCalendar) -> Int {
        entries.filter { !$0.partial && calendar.isDate($0.date, inSameDayAs: now) }.count
    }

    static var folder: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Downloads") }

    static func scan(_ dir: URL) -> [Entry] {
        let keys: [URLResourceKey] = [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .isDirectoryKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return urls.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            var size = Int64(v?.fileSize ?? 0)
            // Safari's .download is a folder holding the growing file.
            if v?.isDirectory == true, isPartial(u.lastPathComponent) {
                size = ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                    .reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            }
            return Entry(url: u, size: size, date: v?.creationDate ?? v?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date != $1.date ? $0.date > $1.date : $0.url.path < $1.url.path }
    }

    static func sample() -> (entries: [Entry], speed: Double) {
        let now = Date()
        let d = URL(fileURLWithPath: "/Users/sample/Downloads", isDirectory: true)
        return ([Entry(url: d.appendingPathComponent("Report.pdf.crdownload"), size: 40_000_000, date: now),
                 Entry(url: d.appendingPathComponent("Invoice-1042.pdf"), size: 210_000, date: now.addingTimeInterval(-600)),
                 Entry(url: d.appendingPathComponent("Photos.zip"), size: 84_000_000, date: now.addingTimeInterval(-3600))], 3_200_000)
    }
}

final class AWDownloadsModel: ObservableObject {
    static let shared = AWDownloadsModel()
    @Published private(set) var entries: [AWDownloads.Entry] = []
    @Published private(set) var speed: Double = 0
    @Published private(set) var loaded = false
    private var sampler: NWSampler?
    private var busy = false
    private var lastSizes: [String: Int64] = [:]
    private var lastLook = Date()

    var active: [AWDownloads.Entry] { entries.filter(\.partial) }

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 4, tick: { [weak self] in self?.refresh() }) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    func refresh() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let list = AWDownloads.scan(AWDownloads.folder)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                let now = Date()
                let sizes = Dictionary(list.filter(\.partial).map { ($0.id, $0.size) }, uniquingKeysWith: { a, _ in a })
                let v = AWDownloads.speed(before: self.lastSizes, now: sizes, seconds: now.timeIntervalSince(self.lastLook))
                self.speed = sizes.isEmpty ? 0 : (v > 0 ? v : self.speed * 0.5)
                self.lastSizes = sizes
                self.lastLook = now
                if list != self.entries { self.entries = list }
                self.loaded = true
            }
        }
    }
}

struct DownloadsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWDownloadsModel.shared
    var body: some View {
        let sample = AWDownloads.sample()
        let live = ctx.interactive
        let entries = live ? model.entries : sample.entries
        let speed = live ? model.speed : sample.speed
        let active = entries.filter(\.partial)
        let s = ctx.size
        let today = AWDownloads.finishedToday(entries, now: Date())
        let busy = !active.isEmpty
        let count = busy ? "\(active.count)" : "\(today)"
        HStack(spacing: s * 0.1) {
            WMLive(interactive: ctx.interactive, fps: 12, active: busy) { f in
                let bob = f.animating ? sin(f.t * 5) * s * 0.035 : 0
                ZStack {
                    Circle().fill(ctx.accent.opacity(busy ? 0.2 : 0.12))
                    Image(systemName: busy ? "arrow.down" : "arrow.down.to.line").font(.system(size: s * 0.25, weight: .bold)).foregroundStyle(ctx.accent).offset(y: bob)
                }
                .frame(width: s * 0.52, height: s * 0.52)
            }
            VStack(alignment: .leading, spacing: s * 0.01) {
                Text(count).font(.system(size: s * 0.34, weight: .bold, design: .rounded)).monospacedDigit().wmRoll(count).wmPop(count, amount: 0.1)
                Text(busy ? (speed > 0 ? AWDownloads.rate(speed) : "Downloading") : (today == 1 ? "today" : "today")).font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s * 0.1)
        .tile(width: s * 1.5, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(busy ? "Downloads: \(active.count) in progress" : "Downloads: \(today) today")
    }
}

struct DownloadsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Open Downloads") { NSWorkspace.shared.open(AWDownloads.folder) }
        Button("Refresh") { AWDownloadsModel.shared.refresh() }
    }
}

struct DownloadsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWDownloadsModel.shared
    var body: some View {
        let sample = AWDownloads.sample()
        let live = ctx.interactive
        let entries = Array((live ? model.entries : sample.entries).prefix(7))
        let now = Date()
        VStack(alignment: .leading, spacing: 6) {
            nwPopoverHeader("Downloads", symbol: "arrow.down.circle", refresh: live ? { model.refresh() } : nil)
            if entries.isEmpty { Text("The Downloads folder is empty.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(entries) { e in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(e.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Text(e.partial ? "Downloading · \(NW.bytes(e.size))" : "\(NW.bytes(e.size)) · \(AWShots.age(now.timeIntervalSince(e.date)))")
                            .font(.system(size: 10)).foregroundStyle(e.partial ? ctx.accent : .secondary)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 8).padding(.vertical, 4).mwRow().contentShape(Rectangle())
                .onTapGesture { if live { NSWorkspace.shared.open(e.url) } }
                .onDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
            }
            nwAction("Open Downloads", symbol: "folder") { if live { NSWorkspace.shared.open(AWDownloads.folder) } }
        }
        .nwPopover(width: 290)
    }
}

// MARK: - Recent Documents

enum AWDocs {
    /// Keeps documents people care about: no apps, no hidden or library files, no build output.
    static func keep(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let rel = path.dropFirst(home.count + 1)
        if rel.hasPrefix("Library/") || rel.hasPrefix(".") || rel.hasPrefix("Applications/") { return false }
        for bad in ["/.", "/node_modules/", "/DerivedData/", "/.build/", "/Pods/", ".app/", "/Caches/"] where path.contains(bad) { return false }
        let ext = (path as NSString).pathExtension.lowercased()
        return !["app", "dmg", "pkg", "log", "tmp", "lock", "plist", "download", "crdownload", "part"].contains(ext)
    }

    struct Doc: Equatable, Identifiable {
        let url: URL
        let used: Date
        var id: String { url.path }
        var name: String { url.lastPathComponent }
        var folder: String { url.deletingLastPathComponent().lastPathComponent }
    }

    static func sorted(_ docs: [Doc], limit: Int) -> [Doc] {
        var seen = Set<String>()
        return Array(docs.sorted { $0.used != $1.used ? $0.used > $1.used : $0.url.path < $1.url.path }.filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    static func sample() -> [Doc] {
        let d = URL(fileURLWithPath: "/Users/sample/Documents", isDirectory: true), now = Date()
        return [Doc(url: d.appendingPathComponent("Budget 2027.xlsx"), used: now.addingTimeInterval(-300)),
                Doc(url: d.appendingPathComponent("Offer draft.docx"), used: now.addingTimeInterval(-3600)),
                Doc(url: d.appendingPathComponent("Board deck.pptx"), used: now.addingTimeInterval(-9000)),
                Doc(url: d.appendingPathComponent("Notes.md"), used: now.addingTimeInterval(-90000))]
    }
}

/// One Spotlight question every minute while a dock shows ("what was opened in the last week"), asked once and stopped,
/// not a live query that keeps updating.
final class AWDocsModel: NSObject, ObservableObject {
    static let shared = AWDocsModel()
    @Published private(set) var docs: [AWDocs.Doc] = []
    @Published private(set) var loaded = false
    private var sampler: NWSampler?
    private var query: NSMetadataQuery?

    func acquire() {
        if sampler == nil { sampler = NWSampler(interval: 60, tick: { [weak self] in self?.refresh() }, onStop: { [weak self] in self?.stopQuery() }) }
        sampler?.acquire()
    }
    func release() { sampler?.release() }

    func refresh() {
        guard query == nil else { return }
        let q = NSMetadataQuery()
        let since = Date().addingTimeInterval(-7 * 86400) as NSDate
        q.predicate = NSPredicate(format: "%K > %@ AND NOT (%K == 'public.folder') AND NOT (%K == 'com.apple.application')",
                                  NSMetadataItemLastUsedDateKey, since, NSMetadataItemContentTypeTreeKey, NSMetadataItemContentTypeTreeKey)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        NotificationCenter.default.addObserver(self, selector: #selector(finished(_:)), name: .NSMetadataQueryDidFinishGathering, object: q)
        query = q
        q.start()
    }

    @objc private func finished(_ n: Notification) {
        guard let q = n.object as? NSMetadataQuery else { return }
        q.disableUpdates()
        var found: [AWDocs.Doc] = []
        for i in 0..<min(q.resultCount, 400) {
            guard let item = q.result(at: i) as? NSMetadataItem, let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let used = item.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date, AWDocs.keep(path) else { continue }
            found.append(AWDocs.Doc(url: URL(fileURLWithPath: path), used: used))
        }
        let top = AWDocs.sorted(found, limit: 12)
        if top != docs { docs = top }
        loaded = true
        stopQuery()
    }

    private func stopQuery() {
        guard let q = query else { return }
        q.stop()
        NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
        query = nil
    }
}

struct RecentDocsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWDocsModel.shared
    var body: some View {
        let docs = ctx.interactive ? model.docs : AWDocs.sample()
        let s = ctx.size
        ZStack {
            if docs.isEmpty {
                Image(systemName: "doc.text.magnifyingglass").font(.system(size: s * 0.34)).foregroundStyle(.secondary)
            } else {
                // The latest document in front, the two before it peeking out behind.
                ForEach(Array(docs.prefix(3).enumerated().reversed()), id: \.element.id) { i, d in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: d.url.path)).resizable().interpolation(.high)
                        .frame(width: s * 0.5, height: s * 0.5)
                        .shadow(color: .black.opacity(0.2), radius: s * 0.03, y: s * 0.015)
                        .rotationEffect(.degrees(Double(i) * 9 * (i % 2 == 0 ? 1 : -1) + (i == 0 ? 0 : 0)))
                        .offset(x: CGFloat(i) * s * (i % 2 == 0 ? 0.06 : -0.06), y: -CGFloat(i) * s * 0.04 - s * 0.05)
                }
                Text(docs[0].name).font(.system(size: s * 0.12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, s * 0.08).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, s * 0.07)
            }
        }
        .frame(width: s, height: s)
        .tile(width: s, height: s, enabled: ctx.tiles)
        .nwLifecycle(ctx, start: { model.acquire() }, stop: { model.release() })
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(docs.first.map { "Recent documents, latest \($0.name)" } ?? "Recent documents, none")
    }
}

struct RecentDocsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWDocsModel.shared
    var body: some View {
        if let d = model.docs.first {
            Button("Open \(d.name)") { NSWorkspace.shared.open(d.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([d.url]) }
            Divider()
        }
        Button("Refresh") { model.refresh() }
    }
}

struct RecentDocsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var model = AWDocsModel.shared
    var body: some View {
        let live = ctx.interactive
        let docs = live ? model.docs : AWDocs.sample()
        let now = Date()
        VStack(alignment: .leading, spacing: 4) {
            nwPopoverHeader("Recent documents", symbol: "doc.text", refresh: live ? { model.refresh() } : nil)
            if docs.isEmpty { Text(model.loaded ? "Nothing opened in the last week." : "Looking…").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(docs) { d in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: d.url.path)).resizable().frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(d.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Text("\(d.folder) · \(AWShots.age(now.timeIntervalSince(d.used)))").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 8).padding(.vertical, 4).mwRow().contentShape(Rectangle())
                .onTapGesture { if live { NSWorkspace.shared.open(d.url); ctx.closePopover() } }
                .onDrag { NSItemProvider(contentsOf: d.url) ?? NSItemProvider() }
                .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([d.url]) } }
            }
        }
        .nwPopover(width: 300)
    }
}

// MARK: - Timesheet

enum AWTimesheet {
    static let defaultTargetHours = 37.5   // the Norwegian standard week

    struct Sheet: Equatable {
        var days: [String: Double] = [:]
        var start: Date?
    }

    // MARK: Config round trip

    static func sheet(_ cfg: [String: String]) -> Sheet {
        var s = Sheet()
        for part in (cfg["ts"] ?? "").split(separator: ";") {
            let kv = part.split(separator: "=")
            if kv.count == 2, let v = Double(kv[1]), v > 0 { s.days[String(kv[0])] = v }
        }
        if let e = cfg["tsStart"], let t = TimeInterval(e) { s.start = Date(timeIntervalSince1970: t) }
        return s
    }

    static func encodeDays(_ s: Sheet) -> String? {
        let text = s.days.filter { $0.value >= 1 }.sorted { $0.key < $1.key }.map { "\($0.key)=\(Int($0.value))" }.joined(separator: ";")
        return text.isEmpty ? nil : text
    }

    static func target(_ cfg: [String: String]) -> Double {
        guard let t = cfg["tsTarget"].flatMap(Double.init), t > 0, t <= 100 else { return defaultTargetHours }
        return t
    }

    // MARK: Maths

    /// How a stretch from `start` to `end` splits over calendar days: (day key, seconds). A stretch is capped at 16 hours
    /// (a timer left running overnight must not eat the week).
    static func split(from start: Date, to end: Date, calendar: Calendar = appCalendar) -> [(String, Double)] {
        let capped = min(end, start.addingTimeInterval(16 * 3600))
        guard capped > start else { return [] }
        var out: [(String, Double)] = []
        var cursor = start
        while cursor < capped {
            let nextMidnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) ?? capped
            let stop = min(nextMidnight, capped)
            out.append((AWAppTime.dayKey(cursor, calendar: calendar), stop.timeIntervalSince(cursor)))
            cursor = stop
        }
        return out
    }

    static func seconds(on day: Date, _ s: Sheet, now: Date, calendar: Calendar = appCalendar) -> Double {
        let key = AWAppTime.dayKey(day, calendar: calendar)
        var t = s.days[key] ?? 0
        if let st = s.start { t += split(from: st, to: now, calendar: calendar).filter { $0.0 == key }.reduce(0) { $0 + $1.1 } }
        return t
    }

    /// The days of the week `now` is in, Monday first (the app calendar).
    static func weekDays(_ now: Date, calendar: Calendar = appCalendar) -> [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else { return [now] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    static func weekSeconds(_ s: Sheet, now: Date, calendar: Calendar = appCalendar) -> Double {
        weekDays(now, calendar: calendar).reduce(0) { $0 + seconds(on: $1, s, now: now, calendar: calendar) }
    }

    static func started(_ s: Sheet, at now: Date) -> Sheet { var n = s; if n.start == nil { n.start = now }; return n }

    static func stopped(_ s: Sheet, at now: Date, calendar: Calendar = appCalendar) -> Sheet {
        var n = s
        if let st = s.start { for (k, v) in split(from: st, to: now, calendar: calendar) { n.days[k, default: 0] += v } }
        n.start = nil
        return n.pruned(now: now, calendar: calendar)
    }

    /// Adds or takes off time on today (a forgotten stop, a meeting that wasn't timed). Never below zero.
    static func adjusted(_ s: Sheet, by delta: Double, now: Date, calendar: Calendar = appCalendar) -> Sheet {
        var n = s
        let k = AWAppTime.dayKey(now, calendar: calendar)
        n.days[k] = max(0, (n.days[k] ?? 0) + delta)
        return n
    }

    /// "7:30", "37:30".
    static func hm(_ seconds: Double) -> String {
        let m = Int(max(0, seconds) / 60)
        return "\(m / 60):" + String(format: "%02d", m % 60)
    }
}

extension AWTimesheet.Sheet {
    func pruned(now: Date, calendar: Calendar = appCalendar) -> AWTimesheet.Sheet {
        let keep = Set((0..<35).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map { AWAppTime.dayKey($0, calendar: calendar) })
        var n = self
        n.days = days.filter { keep.contains($0.key) }
        return n
    }
}

struct TimesheetWidget: View {
    let ctx: WidgetContext
    var body: some View {
        if ctx.interactive {
            VisibleTimeline(.everyMinute) { t in TimesheetContent(ctx: ctx, sheet: AWTimesheet.sheet(ctx.config), now: t.date, target: AWTimesheet.target(ctx.config)) }
        } else {
            let now = Date()
            TimesheetContent(ctx: ctx, sheet: AWTimesheet.Sheet(days: [AWAppTime.dayKey(now): 4 * 3600 + 12 * 60], start: now.addingTimeInterval(-600)), now: now, target: 37.5, sampleWeek: 21 * 3600 + 40 * 60)
        }
    }

    static func toggle(_ ctx: WidgetContext) {
        let now = Date()
        let s = AWTimesheet.sheet(ctx.config)
        let n = s.start == nil ? AWTimesheet.started(s, at: now) : AWTimesheet.stopped(s, at: now)
        save(n, ctx)
    }

    static func save(_ s: AWTimesheet.Sheet, _ ctx: WidgetContext) {
        // Both keys in one write: a second setConfig would read the item before the first one landed.
        Store.shared.updateItem(ctx.item.id) { it in
            var c = it.config ?? [:]
            c["ts"] = AWTimesheet.encodeDays(s)
            c["tsStart"] = s.start.map { String(Int($0.timeIntervalSince1970)) }
            it.config = c
        }
    }
}

private struct TimesheetContent: View {
    let ctx: WidgetContext
    let sheet: AWTimesheet.Sheet
    let now: Date
    let target: Double
    var sampleWeek: Double?

    var body: some View {
        let s = ctx.size
        let running = sheet.start != nil
        let today = AWTimesheet.hm(AWTimesheet.seconds(on: now, sheet, now: now))
        let week = sampleWeek ?? AWTimesheet.weekSeconds(sheet, now: now)
        let frac = week / (target * 3600)
        HStack(spacing: s * 0.1) {
            ZStack {
                WMRing(fraction: frac, color: frac >= 1 ? .green : ctx.accent, lineWidth: s * 0.065, glow: false)
                WMLive(interactive: ctx.interactive, fps: 8, active: running) { f in
                    let pulse = f.animating ? (sin(f.t * 3) + 1) / 2 : 0.5
                    Image(systemName: running ? "pause.fill" : "play.fill").font(.system(size: s * 0.2, weight: .bold))
                        .foregroundStyle(running ? ctx.accent : Color.primary)
                        .opacity(running ? 0.65 + 0.35 * pulse : 1)
                }
            }
            .frame(width: s * 0.58, height: s * 0.58)
            .contentShape(Circle())
            .onTapGesture { if ctx.interactive { TimesheetWidget.toggle(ctx) } }
            .help(running ? "Stop the timer" : "Start the timer")
            VStack(alignment: .leading, spacing: s * 0.01) {
                Text(today).font(.system(size: s * 0.3, weight: .bold, design: .rounded)).monospacedDigit().wmRoll(today).lineLimit(1).minimumScaleFactor(0.6)
                Text("Week \(AWTimesheet.hm(week)) of \(NW.number(target, decimals: 1))").font(.system(size: s * 0.115, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.55)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        }
        .padding(.horizontal, s * 0.1)
        .tile(width: s * 1.8, height: s, enabled: ctx.tiles)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timesheet: \(running ? "running" : "stopped"), today \(today), this week \(AWTimesheet.hm(week)) of \(NW.number(target, decimals: 1)) hours")
    }
}

struct TimesheetWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        let s = AWTimesheet.sheet(ctx.config)
        Button(s.start == nil ? "Start" : "Stop") { TimesheetWidget.toggle(ctx) }
        Menu("Weekly Target (\(NW.number(AWTimesheet.target(ctx.config), decimals: 1)) h)") {
            ForEach([20.0, 30.0, 37.5, 40.0], id: \.self) { h in
                Button { ctx.setConfig("tsTarget", h == AWTimesheet.defaultTargetHours ? nil : String(h)) } label: {
                    if AWTimesheet.target(ctx.config) == h { Label(NW.number(h, decimals: 1) + " h", systemImage: "checkmark") } else { Text(NW.number(h, decimals: 1) + " h") }
                }
            }
        }
        Button("Reset the Week…") {
            if awConfirm("Reset this timesheet?", message: "All recorded time in this widget is cleared.", button: "Reset") { TimesheetWidget.save(AWTimesheet.Sheet(), ctx) }
        }
    }
}

struct TimesheetWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        VisibleTimeline(.everyMinute) { t in
            let live = ctx.interactive
            let now = t.date
            let sheet = live ? AWTimesheet.sheet(ctx.config) : AWTimesheet.Sheet(days: [AWAppTime.dayKey(now): 15120], start: nil)
            let days = AWTimesheet.weekDays(now)
            let target = AWTimesheet.target(ctx.config)
            let secs = days.map { AWTimesheet.seconds(on: $0, sheet, now: now) }
            let peak = max(8 * 3600, secs.max() ?? 0)
            VStack(alignment: .leading, spacing: 6) {
                nwPopoverHeader("Timesheet", symbol: "clock.badge.checkmark")
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    HStack(spacing: 8) {
                        Text(NW5Forecast.weekday(d, now: now)).font(.system(size: 12, weight: appCalendar.isDate(d, inSameDayAs: now) ? .semibold : .regular)).frame(width: 40, alignment: .leading)
                        nwBar(secs[i] / peak, color: ctx.accent)
                        Text(AWTimesheet.hm(secs[i])).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                    }
                }
                Divider()
                nwRow("This week", "\(AWTimesheet.hm(secs.reduce(0, +))) of \(NW.number(target, decimals: 1)) h")
                HStack {
                    Button("–15 min") { if live { TimesheetWidget.save(AWTimesheet.adjusted(AWTimesheet.sheet(ctx.config), by: -900, now: Date()), ctx) } }
                    Button("+15 min") { if live { TimesheetWidget.save(AWTimesheet.adjusted(AWTimesheet.sheet(ctx.config), by: 900, now: Date()), ctx) } }
                    Spacer()
                    Text("on today").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .controlSize(.small)
                Text("Kept in this widget on your Mac. The timer keeps counting while the Mac sleeps, up to 16 hours.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .nwPopover(width: 280)
        }
    }
}
