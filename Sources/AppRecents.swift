import AppKit

/// One entry of an app's "Recent Items" list as macOS stores it (`SFLListItem` in a `.sfl3` file). Only the bookmark
/// is read; the class exists so the archive can be decoded without the private framework that owns it.
final class RecentListItem: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let bookmark: Data?
    init(bookmark: Data?) { self.bookmark = bookmark }
    required init?(coder: NSCoder) { bookmark = coder.decodeObject(of: NSData.self, forKey: "Bookmark") as Data? }
    func encode(with coder: NSCoder) { if let b = bookmark { coder.encode(b as NSData, forKey: "Bookmark") } }
}

/// The documents an app opened recently, for the "Recents" part of its dock menu (like the macOS Dock's).
/// macOS keeps them per app in `~/Library/Application Support/com.apple.sharedfilelist/`; reading is quiet:
/// no file, no permission or an unknown format simply gives an empty list.
enum AppRecents {
    static let limit = 8
    static let className = "SFLListItem"

    static func sflURL(bundleID: String, folder: URL? = nil) -> URL {
        let base = folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments")
        return base.appendingPathComponent(bundleID.lowercased() + ".sfl3")
    }

    /// Bookmarks in the archive, in stored order (most recent first).
    static func bookmarks(in data: Data) -> [Data] {
        guard let u = try? NSKeyedUnarchiver(forReadingFrom: data) else { return [] }
        u.requiresSecureCoding = true
        u.setClass(RecentListItem.self, forClassName: className)
        let root = u.decodeObject(of: [NSDictionary.self, NSArray.self, NSString.self, NSNumber.self, NSData.self, RecentListItem.self],
                                  forKey: NSKeyedArchiveRootObjectKey) as? [String: Any]
        u.finishDecoding()
        return (root?["items"] as? [Any])?.compactMap { ($0 as? RecentListItem)?.bookmark } ?? []
    }

    /// Existing files from the bookmarks, without duplicates, at most `limit`.
    static func urls(from bookmarks: [Data], limit: Int = AppRecents.limit) -> [URL] {
        var out: [URL] = [], seen = Set<String>()
        for b in bookmarks {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: b, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path), seen.insert(url.path).inserted else { continue }
            out.append(url)
            if out.count >= limit { break }
        }
        return out
    }

    static func recents(bundleID: String, folder: URL? = nil) -> [URL] {
        guard let data = try? Data(contentsOf: sflURL(bundleID: bundleID, folder: folder)) else { return [] }
        return urls(from: bookmarks(in: data))
    }

    /// Adds "Recents" (a header and the files) before the menu's last separator-free tail: after the window list,
    /// before the app's own items.
    static func insert(into menu: NSMenu, bundleID: String?, appURL: URL?) {
        guard let id = bundleID else { return }
        let files = recents(bundleID: id)
        guard !files.isEmpty else { return }
        var at = 0
        while at < menu.items.count, !menu.items[at].isSeparatorItem { at += 1 }
        // Skip a window list and its separator, if present.
        if at < menu.items.count { at += 1 }
        let header = NSMenuItem(title: "Recents", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.insertItem(header, at: at); at += 1
        for url in files {
            let item = ClosureMenuItem(title: DockMenuWindows.title(url.lastPathComponent, minimized: false)) {
                if let app = appURL {
                    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                } else { NSWorkspace.shared.open(url) }
            }
            item.image = NSWorkspace.shared.icon(forFile: url.path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.insertItem(item, at: at); at += 1
        }
        menu.insertItem(.separator(), at: at)
    }
}
