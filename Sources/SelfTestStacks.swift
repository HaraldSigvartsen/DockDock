import AppKit

/// Self-test checks for stacks. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestStacks {
    static func run(_ check: (Bool, String) -> Void) {
        // The automatic rule: a fan for few items, a grid for many, never a list; a fan only on a bottom dock.
        let L = StackLogic.self
        check(L.layout(style: .automatic, count: 3, edge: .bottom) == .fan
              && L.layout(style: .automatic, count: L.autoFanLimit, edge: .bottom) == .fan
              && L.layout(style: .automatic, count: L.autoFanLimit + 1, edge: .bottom) == .grid
              && L.layout(style: .automatic, count: 3, edge: .left) == .grid
              && L.layout(style: .automatic, count: 0, edge: .bottom) == .grid,
              "stacks: automatic fans few items on a bottom dock and shows a grid otherwise")
        check(L.layout(style: .fan, count: 40, edge: .bottom) == .fan
              && L.layout(style: .fan, count: 5, edge: .top) == .grid
              && L.layout(style: .fan, count: 5, edge: .right) == .grid
              && L.layout(style: .grid, count: 2, edge: .bottom) == .grid
              && L.layout(style: .list, count: 2, edge: .bottom) == .list
              && L.layout(style: .list, count: 99, edge: .left) == .list,
              "stacks: fan falls back to a grid off the bottom edge, grid and list stay as chosen")

        // Sorting.
        let day: TimeInterval = 86_400
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        func entry(_ name: String, kind: String, added: Double, modified: Double, created: Double) -> StackEntry {
            StackEntry(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, kind: kind,
                       added: t0.addingTimeInterval(added * day), modified: t0.addingTimeInterval(modified * day),
                       created: t0.addingTimeInterval(created * day))
        }
        let sample = [
            entry("beta.txt", kind: "Plain Text", added: 3, modified: 1, created: 2),
            entry("Alpha.pdf", kind: "PDF Document", added: 1, modified: 3, created: 3),
            entry("file10.txt", kind: "Plain Text", added: 2, modified: 2, created: 1),
            entry("file2.txt", kind: "Plain Text", added: 2, modified: 2, created: 1),
        ]
        func names(_ s: StackSort) -> [String] { L.sorted(sample, by: s).map(\.name) }
        check(names(.name) == ["Alpha.pdf", "beta.txt", "file2.txt", "file10.txt"], "stacks: sort by name, A to Z with numbers in order")
        check(names(.dateAdded) == ["beta.txt", "file2.txt", "file10.txt", "Alpha.pdf"], "stacks: sort by date added, newest first, ties by name")
        check(names(.dateModified) == ["Alpha.pdf", "file2.txt", "file10.txt", "beta.txt"], "stacks: sort by date modified, newest first")
        check(names(.dateCreated) == ["Alpha.pdf", "beta.txt", "file2.txt", "file10.txt"], "stacks: sort by date created, newest first")
        check(names(.kind) == ["Alpha.pdf", "beta.txt", "file2.txt", "file10.txt"], "stacks: sort by kind groups the same kind, then by name")

        // Listing a real folder: hidden files skipped, capped at 60 with the rest counted, sorted as asked.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dockdock-stacks-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for i in 0..<70 {
            let f = dir.appendingPathComponent(String(format: "item%02d.txt", i))
            try? Data().write(to: f)
            try? FileManager.default.setAttributes([.modificationDate: t0.addingTimeInterval(Double(i) * day)], ofItemAtPath: f.path)
        }
        try? Data().write(to: dir.appendingPathComponent(".hidden"))
        let byName = L.list(path: dir.path, sort: .name)
        check(byName.total == 70 && byName.entries.count == L.maxItems && byName.more == 10
              && byName.entries.first?.name == "item00.txt" && byName.entries.last?.name == "item59.txt",
              "stacks: a folder lists at most 60 items, skips hidden files and counts the rest (\(byName.entries.count) of \(byName.total))")
        let byModified = L.list(path: dir.path, sort: .dateModified)
        check(byModified.entries.first?.name == "item69.txt", "stacks: listing sorts a real folder by date modified")
        let missing = L.list(path: dir.path + "/nope", sort: .name)
        check(missing.entries.isEmpty && missing.total == 0 && missing.more == 0, "stacks: a missing folder lists as empty")

        // Fan geometry: rises away from the dock without overlapping, leans to one side, and shrinks to the room there is.
        let icon = L.fanIcon
        let slots = L.fanSlots(count: 10, icon: icon)
        var rises = slots.first == StackLogic.FanSlot(x: 0, y: 0) && slots.count == 10
        var leans = true, apart = true
        for (a, b) in zip(slots, slots.dropFirst()) {
            rises = rises && b.y > a.y
            leans = leans && b.x >= a.x
            apart = apart && hypot(b.x - a.x, b.y - a.y) >= icon * 0.75
        }
        check(rises && leans && apart, "stacks: the fan rises, leans one way and its icons don't pile up")
        check(L.fanSlots(count: 5, icon: icon, direction: -1).allSatisfy { $0.x <= 0 } && L.fanSlots(count: 0, icon: icon).isEmpty,
              "stacks: the fan can lean left and an empty fan has no slots")
        let tall = L.fanShown(items: 40, height: 2000, icon: icon)
        let short = L.fanShown(items: 40, height: 200, icon: icon)
        let fits = (L.fanSlots(count: short + 1, icon: icon).last?.y ?? 0) + icon <= 200
        check(tall == L.fanLimit && short >= 1 && short < tall && fits
              && L.fanShown(items: 3, height: 2000, icon: icon) == 3 && L.fanShown(items: 0, height: 2000, icon: icon) == 0
              && L.fanShown(items: 5, height: 10, icon: icon) == 1,
              "stacks: the fan shows at most \(L.fanLimit) icons and fewer on a short screen (\(tall), \(short))")

        // Config: new optional fields round-trip, and a config from before stacks still decodes with the defaults.
        var folder = DockItem.folder("/tmp")
        check(folder.resolvedStackStyle == .automatic && folder.resolvedStackSort == .dateAdded, "stacks: a folder defaults to Automatic and Date Added")
        folder.stackStyle = .list
        folder.stackSort = .kind
        let enc = JSONEncoder()
        let back = (try? JSONDecoder().decode(DockItem.self, from: enc.encode(folder)))
        check(back == folder && back?.stackStyle == .list && back?.stackSort == .kind, "stacks: a folder's style and sort round-trip through JSON")
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"folder","path":"/tmp","config":{"label":"x"}}"#
        let oldItem = try? JSONDecoder().decode(DockItem.self, from: Data(old.utf8))
        check(oldItem?.stackStyle == nil && oldItem?.stackSort == nil && oldItem?.resolvedStackStyle == .automatic
              && oldItem?.config?["label"] == "x", "stacks: an item saved before stacks decodes with the defaults")
        let plain = String(data: (try? enc.encode(DockItem.folder("/tmp"))) ?? Data(), encoding: .utf8) ?? ""
        check(!plain.contains("stackStyle") && !plain.contains("stackSort"), "stacks: untouched folders don't write the new fields")
        check(StackStyle.allCases.map(\.rawValue) == ["automatic", "fan", "grid", "list"]
              && StackSort.allCases.count == 5, "stacks: the style and sort choices are the macOS ones")
    }
}
