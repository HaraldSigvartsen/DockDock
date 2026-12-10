import Foundation

/// Self-test checks for hiding and restoring the macOS Dock, run against a fake `defaults` so nothing real is touched.
enum SelfTestSystemDock {
    final class Fake: DockDefaults {
        var store: [String: String]
        var restarts = 0
        var writes: [String] = []
        init(_ s: [String: String]) { store = s }
        func read(_ key: String) -> String? { store[key] }
        func write(_ key: String, _ value: DockValue) { store[key] = value.text; writes.append(key) }
        func delete(_ key: String) { store[key] = nil }
        func restartDock() { restarts += 1 }
    }

    static func run(_ check: (Bool, String) -> Void) {
        let hidden = Dictionary(uniqueKeysWithValues: SystemDock.hiddenValues.map { ($0.key, $0.value.text) })
        check(!SystemDock.hiddenValues.contains { $0.key.hasPrefix("persistent") },
              "system dock: the pinned apps are never part of what we write")
        check(hidden["tilesize"] == "1" && hidden["autohide"] == "1" && hidden["autohide-delay"] == "1000",
              "system dock: hidden set = autohide, long delay, smallest tiles (Mission Control shows the Dock regardless)")

        // Fresh user with their own look.
        let original = ["autohide": "0", "tilesize": "64", "magnification": "1", "show-recents": "1", "persistent-apps": "(apps)"]
        let d = Fake(original)
        var saved: SavedSystemDock?
        check(SystemDock.hide(d, saved: &saved), "system dock: first hide saves the originals")
        check(hidden.allSatisfy { d.store[$0.key] == $0.value }, "system dock: hide writes every hidden value")
        check(d.store["persistent-apps"] == "(apps)", "system dock: hide leaves the pinned apps alone")
        check(saved?.autohide == false && saved?.tilesize == 64 && saved?.magnification == true && saved?.showRecents == true
              && saved?.showIndicators == nil && saved?.noBouncing == nil && saved?.captured == 2,
              "system dock: the user's tile size, magnification and recents are saved, unset keys stay nil")
        check(d.restarts == 1, "system dock: hide restarts the Dock once")

        let before = saved
        let changed = SystemDock.hide(d, saved: &saved)
        check(!changed && saved == before && d.restarts == 1, "system dock: hiding again changes nothing, saves nothing and does not restart")

        // Something (System Settings, an update) puts the tile size back: hide corrects it without overwriting the originals.
        d.store["tilesize"] = "48"
        check(!SystemDock.isHidden(d), "system dock: drift is noticed")
        SystemDock.hide(d, saved: &saved)
        check(saved == before && d.store["tilesize"] == "1" && d.restarts == 2, "system dock: drift is corrected, saved originals are kept")

        SystemDock.restore(d, saved: saved)
        check(d.store == original.merging(["autohide": "0"]) { $1 }, "system dock: restore puts back exactly the original keys and removes ours")
        check(d.restarts == 3, "system dock: restore restarts the Dock")

        // Upgrade: saved by an older version (four keys), the Dock already holds the old hidden values.
        let up = Fake(["autohide": "1", "autohide-delay": "1000", "no-bouncing": "1", "launchanim": "0", "tilesize": "52"])
        var old: SavedSystemDock? = SavedSystemDock(autohide: false, delay: nil)
        SystemDock.hide(up, saved: &old)
        check(old?.autohide == false && old?.delay == nil, "system dock: upgrading keeps the saved autohide and delay")
        check(old?.noBouncing == nil && old?.launchanim == nil, "system dock: upgrading does not save our own bouncing values as the user's")
        check(old?.tilesize == 52 && old?.captured == 2, "system dock: upgrading saves the user's tile size")
        check(hidden.allSatisfy { up.store[$0.key] == $0.value }, "system dock: upgrading applies the full hidden set")
        SystemDock.restore(up, saved: old)
        check(up.store == ["autohide": "0", "tilesize": "52"], "system dock: upgrade round trip puts back the user's values and unsets the rest")

        // Upgrade with originals the old version did save.
        let up2 = Fake(["autohide": "1", "autohide-delay": "1000", "no-bouncing": "1", "launchanim": "0"])
        var old2: SavedSystemDock? = SavedSystemDock(autohide: true, delay: 0.5, noBouncing: false, launchanim: true)
        SystemDock.hide(up2, saved: &old2)
        check(old2?.noBouncing == false && old2?.launchanim == true && old2?.delay == 0.5 && old2?.tilesize == nil,
              "system dock: upgrading keeps the originals the old version saved")
        SystemDock.restore(up2, saved: old2)
        check(up2.store == ["autohide": "1", "autohide-delay": "0.5", "no-bouncing": "0", "launchanim": "1"],
              "system dock: upgrade round trip with saved bouncing values")

        // A save that never had the new keys (restore before any hide of this version) must not delete the user's tile size.
        let keep = Fake(["autohide": "1", "tilesize": "70"])
        SystemDock.restore(keep, saved: SavedSystemDock(autohide: false, delay: nil))
        check(keep.store["tilesize"] == "70" && keep.store["autohide"] == "0", "system dock: restoring an old save leaves the tile size alone")

        // Another tool (or a crash) left the Dock hidden by us already and nothing was saved: sane defaults, tile size unset.
        let other = Fake(["autohide": "1", "autohide-delay": "1000", "tilesize": "1", "magnification": "0"])
        var none: SavedSystemDock?
        SystemDock.hide(other, saved: &none)
        check(none?.autohide == false && none?.delay == nil && none?.tilesize == nil, "system dock: an already hidden Dock saves sane defaults")

        // Old config files (no new fields) still load.
        let json = #"{"autohide":true,"delay":0.5,"noBouncing":true}"#.data(using: .utf8)!
        let decoded = try? JSONDecoder().decode(SavedSystemDock.self, from: json)
        check(decoded?.autohide == true && decoded?.delay == 0.5 && decoded?.captured == nil && decoded?.tilesize == nil,
              "system dock: a config saved before the size keys still decodes")
    }
}
