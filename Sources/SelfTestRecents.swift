import AppKit

/// Self-test checks for per-app recents.
enum SelfTestRecents {
    static func run(_ check: (Bool, String) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dockdock-recents-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.txt"), b = dir.appendingPathComponent("b.txt"), gone = dir.appendingPathComponent("gone.txt")
        for u in [a, b, gone] { try? "x".write(to: u, atomically: true, encoding: .utf8) }
        func bm(_ u: URL) -> Data? { try? u.bookmarkData() }
        let items = [a, gone, b, a].compactMap { bm($0) }.map { RecentListItem(bookmark: $0) }
        try? FileManager.default.removeItem(at: gone)

        NSKeyedArchiver.setClassName(AppRecents.className, for: RecentListItem.self)
        let arch = NSKeyedArchiver(requiringSecureCoding: false)
        arch.encode(["items": items as NSArray, "properties": ["x": 1] as NSDictionary] as NSDictionary, forKey: NSKeyedArchiveRootObjectKey)
        arch.finishEncoding()
        let data = arch.encodedData

        let marks = AppRecents.bookmarks(in: data)
        check(marks.count == 4, "recents: reads every bookmark from a list archive")
        let urls = AppRecents.urls(from: marks).map { $0.lastPathComponent }
        check(urls == ["a.txt", "b.txt"], "recents: keeps order, drops missing files and duplicates")
        check(AppRecents.urls(from: marks, limit: 1).count == 1, "recents: respects the limit")
        check(AppRecents.bookmarks(in: Data("junk".utf8)).isEmpty, "recents: an unknown file gives an empty list")

        try? data.write(to: AppRecents.sflURL(bundleID: "Com.Example.App", folder: dir))
        check(AppRecents.recents(bundleID: "com.example.app", folder: dir).count == 2, "recents: finds the list by lowercase bundle id")
        check(AppRecents.recents(bundleID: "com.example.none", folder: dir).isEmpty, "recents: an app without a list gives nothing")

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Options", action: nil, keyEquivalent: ""))
        AppRecents.insert(into: menu, bundleID: nil, appURL: nil)
        check(menu.items.count == 1, "recents: no bundle id leaves the menu alone")
    }
}
