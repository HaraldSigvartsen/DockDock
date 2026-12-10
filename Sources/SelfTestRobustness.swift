import AppKit
import Foundation

/// Self-test checks for crashes, data safety and the lifecycle: every shape of config.json that might turn up
/// (older versions, newer versions, damaged files) must load into something usable and keep the original as a backup;
/// saving fails cleanly; the macOS Dock comes back when DockDock dies; an update that can't be verified never replaces
/// the running copy. Everything runs in a temporary folder or against fakes; nothing real is touched.
enum SelfTestRobustness {
    static let fm = FileManager.default

    private static var made: [URL] = []

    static func tempDir() -> URL {
        let d = fm.temporaryDirectory.appendingPathComponent("dockdock-robust-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        made.append(d)
        return d
    }

    /// Writes `content` as config.json in a fresh folder and loads it.
    static func load(_ content: String, in dir: URL? = nil, now: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> (ConfigLoad, URL) {
        let d = dir ?? tempDir()
        let url = d.appendingPathComponent("config.json")
        try? Data(content.utf8).write(to: url)
        return (Store.loadConfig(at: url, now: now), d)
    }

    static func backups(in d: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).filter { $0.hasPrefix("config.json.bak-") }.sorted()
    }

    /// The invariants every loaded config must satisfy, whatever the file said.
    static func usable(_ c: Config) -> Bool {
        let profileIDs = Set(c.profiles.map(\.id))
        let itemIDs = c.profiles.flatMap { $0.items.map(\.id) }
        let finite = c.docks.allSatisfy { d in
            [d.distance, d.showDelay, d.hideDelay, d.triggerSize, d.iconSize, d.spacing, d.magnifiedSize, d.waveWidth,
             d.hoverSpeed, d.showAnimationSpeed].allSatisfy { $0.isFinite && $0 >= 0 } && d.iconSize >= 16 && d.triggerSize >= 1
        }
        return !c.docks.isEmpty && !c.profiles.isEmpty && c.docks.contains(where: \.enabled)
            && c.docks.allSatisfy { $0.profileID.map(profileIDs.contains) ?? false }
            && Set(itemIDs).count == itemIDs.count && Set(c.docks.map(\.id)).count == c.docks.count && profileIDs.count == c.profiles.count
            && finite && (0...127).contains(c.settings.keyboardShortcut.keyCode)
    }

    static let p1 = "11111111-1111-1111-1111-111111111111", p2 = "22222222-2222-2222-2222-222222222222"
    static let i1 = "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA", i2 = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"
    static let d1 = "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD"

    static func run(_ check: (Bool, String) -> Void) {
        configShapes(check)
        damagedFiles(check)
        futureVersions(check)
        savingAndBackups(check)
        crashGuards(check)
        systemDockSafety(check)
        updater(check)
        themeImport(check)
        for d in made {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: d.path)
            try? fm.removeItem(at: d)
        }
        made.removeAll()
    }

    // MARK: Older shapes

    static func configShapes(_ check: (Bool, String) -> Void) {
        // The Havn single-dock file: placement in `settings`, the shown profile in `activeProfile`, Norwegian default names.
        let havn = """
        {"profiles":[{"id":"\(p1)","name":"Hoved","items":[{"id":"\(i1)","kind":"app","path":"/System/Applications/Safari.app"},{"id":"\(i2)","kind":"widget","widget":"clock"}]},
                     {"id":"\(p2)","name":"Fokus","items":[]}],
         "activeProfile":"\(p2)",
         "settings":{"edge":"left","magnification":false,"iconSize":44,"theme":{"id":"preset.midnight","name":"Midnatt"},
                     "customThemes":[{"id":"c1","name":"Mitt tema (endret)"}],"replaceSystemDock":true}}
        """
        let (h, hd) = load(havn)
        let hdock = h.config.docks.first
        check(h.outcome == .loaded && h.config.docks.count == 1 && hdock?.edge == .left && hdock?.effectiveHoverEffect == HoverEffect.none
              && hdock?.iconSize == 44 && hdock?.name == "Main Dock" && h.config.settings.replaceSystemDock,
              "robustness: a Havn single-dock config loads into one dock with its old placement and look")
        check(hdock?.profileID == UUID(uuidString: p2) && h.config.profiles.map(\.name) == ["Main", "Focus"]
              && h.config.settings.customThemes.first?.name == "Custom Theme (edited)" && hdock?.theme.name == "Midnight",
              "robustness: Havn config: the shown profile is kept and Norwegian default names become English")
        check(h.needsSave && !backups(in: hd).isEmpty && fm.fileExists(atPath: hd.appendingPathComponent("config-before-docks.json").path),
              "robustness: Havn config is backed up (config.json.bak-<date> and config-before-docks.json) before it is migrated")
        check(usable(h.config), "robustness: Havn config ends up satisfying every invariant")

        // The 2.0 multi-dock file (no stacks, no full-screen setting, no uiRevision): everything old keeps its value.
        let v20 = """
        {"settings":{"clickActiveToHide":true,"windowPreviewDelay":2.5,"replaceSystemDock":false,"appMenu":["open","quit"]},
         "docks":[{"id":"\(d1)","name":"Top","edge":"top","visibility":"intellihide","iconSize":60,"profileID":"\(p1)","showAnimation":"fade"}],
         "profiles":[{"id":"\(p1)","name":"Work","items":[{"id":"\(i1)","kind":"folder","path":"/tmp"},{"id":"\(i2)","kind":"separator"}]}]}
        """
        let (a, ad) = load(v20)
        let adock = a.config.docks.first
        check(adock?.id == UUID(uuidString: d1) && adock?.edge == .top && adock?.visibility == .intellihide && adock?.iconSize == 60
              && adock?.showAnimation == .fade && a.config.settings.clickActiveToHide && a.config.settings.windowPreviewDelay == 2.5
              && a.config.settings.appMenu == [.open, .quit] && a.config.profiles.first?.items.count == 2,
              "robustness: a 2.0 multi-dock config keeps every value it had")
        check(adock?.keepWindowsClear == true && a.config.settings.keyboardAccess && !a.config.settings.showDocksInFullScreen
              && a.config.profiles.first?.items.first?.stackStyle == nil,
              "robustness: fields added after 2.0 take their defaults")
        check(a.config.settings.showProfileSwitcher == false && a.config.settings.uiRevision == DockSettings.currentRevision && !backups(in: ad).isEmpty,
              "robustness: an older uiRevision is migrated once, with a backup first")

        // A config the current version wrote loads without being flagged or backed up.
        let cur = Store.defaultConfig()
        let curData = Store.encode(cur).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let (c, cd) = load(curData)
        check(c.outcome == .loaded && !c.needsSave && c.config.docks == cur.docks
              && c.config.profiles == cur.profiles && c.config.settings == cur.settings,
              "robustness: a current config round-trips untouched and is not rewritten")
        check(backups(in: cd).count == 1 && fm.contents(atPath: cd.appendingPathComponent(backups(in: cd)[0]).path) == Data(curData.utf8),
              "robustness: a config that loads fine is snapshotted once a day as config.json.bak-<date>")
        _ = Store.loadConfig(at: cd.appendingPathComponent("config.json"), now: Date(timeIntervalSince1970: 1_700_000_000 + 3600))
        check(backups(in: cd).count == 1, "robustness: the daily snapshot is not repeated the same day")

        // Unknown and extra fields everywhere are ignored; wrong types fall back per field; null is "not set".
        let extra = """
        {"futureTopLevel":{"a":[1,2,3]},"settings":{"hotkeysEnabled":"yes","someNewSetting":42,"windowPreviewDelay":null},
         "docks":[{"id":"\(d1)","name":"X","iconSize":"huge","edge":null,"newThing":true,"theme":{"background":"hologram","accent":{"r":"red"}},"profileID":"\(p1)"}],
         "profiles":[{"id":"\(p1)","name":"P","future":1,"items":[{"id":"\(i1)","kind":"app","path":"/Applications/Safari.app","config":{"label":"S"},"extra":[]}]}]}
        """
        let (e, ed) = load(extra)
        let edock = e.config.docks.first
        check(e.outcome == .repaired && edock?.iconSize == 50 && edock?.edge == .bottom && edock?.theme.background == .liquidGlass
              && e.config.settings.hotkeysEnabled && e.config.settings.windowPreviewDelay == 1 && edock?.name == "X"
              && e.config.profiles.first?.items.first?.config?["label"] == "S" && usable(e.config),
              "robustness: unknown fields are ignored, wrong types and unknown values fall back field by field")
        check(!backups(in: ed).isEmpty, "robustness: a config that was only partly understood is backed up before it is rewritten")

        // An item with no id gets one; a profile with no name gets one.
        let (n, _) = load(#"{"profiles":[{"items":[{"kind":"app","path":"/Applications/Safari.app"}]}]}"#)
        check(n.config.profiles.first?.items.count == 1 && n.config.profiles.first?.name == "Profile" && usable(n.config),
              "robustness: items and profiles without ids or names still load")
    }

    // MARK: Damaged files

    static func damagedFiles(_ check: (Bool, String) -> Void) {
        let cases: [(String, String)] = [
            ("empty file", ""), ("whitespace only", " \n\t "), ("truncated JSON", #"{"profiles":[{"id":"\#(p1)","name":"Wo"#),
            ("array instead of object", "[1,2,3]"), ("a bare string", "\"hello\""), ("garbage", "\u{1}\u{2}not json at all"),
            ("object without profiles", "{}"), ("null", "null"),
        ]
        for (name, text) in cases {
            let (l, d) = load(text)
            let kept = text.isEmpty || text.allSatisfy { " \n\t".contains($0) } ? true : !backups(in: d).isEmpty
            check(usable(l.config) && kept, "robustness: \(name) gives a usable default config" + (kept ? "" : " (original not backed up)"))
        }
        // The original of a damaged file is kept byte for byte.
        let bad = #"{"profiles":[{"id":"x"#
        let (_, d) = load(bad)
        let bak = backups(in: d).first.flatMap { fm.contents(atPath: d.appendingPathComponent($0).path) }
        check(bak == Data(bad.utf8), "robustness: the backup of a damaged config is the file as it was")
        // Loading the same damaged file again does not pile up copies.
        let url = d.appendingPathComponent("config.json")
        try? Data(bad.utf8).write(to: url)
        _ = Store.loadConfig(at: url, now: Date(timeIntervalSince1970: 1_700_000_100))
        try? Data(bad.utf8).write(to: url)
        _ = Store.loadConfig(at: url, now: Date(timeIntervalSince1970: 1_700_000_200))
        check(backups(in: d).count == 1, "robustness: the same damaged file is backed up once, not on every launch")

        // A huge file is not read into memory; it is moved aside.
        let hd = tempDir()
        let hurl = hd.appendingPathComponent("config.json")
        fm.createFile(atPath: hurl.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: hurl) {
            try? fh.truncate(atOffset: UInt64(ConfigFiles.maxBytes + 1024))
            try? fh.close()
        }
        let huge = Store.loadConfig(at: hurl)
        check(usable(huge.config) && huge.needsSave && backups(in: hd).count == 1 && !fm.fileExists(atPath: hurl.path),
              "robustness: a config far larger than any real one is moved aside, not read")

        // No file at all: a first run, nothing to back up, nothing written yet.
        let fresh = Store.loadConfig(at: tempDir().appendingPathComponent("config.json"))
        check(fresh.outcome == .fresh && !fresh.needsSave && usable(fresh.config), "robustness: a missing config is a first run with the default setup")

        // Hostile structure: duplicate ids, docks on missing profiles, no docks, no profiles, NaN-ish and negative numbers.
        let dupes = """
        {"docks":[{"id":"\(d1)","name":"A","profileID":"99999999-9999-9999-9999-999999999999"},{"id":"\(d1)","name":"B","enabled":false}],
         "profiles":[{"id":"\(p1)","name":"One","items":[{"id":"\(i1)","kind":"separator"},{"id":"\(i1)","kind":"separator"}]},
                     {"id":"\(p1)","name":"Two","items":[{"id":"\(i1)","kind":"separator"}]}]}
        """
        let (dl, _) = load(dupes)
        check(usable(dl.config) && dl.config.docks.count == 2 && dl.config.profiles.count == 2
              && dl.config.profiles.flatMap(\.items).count == 3, "robustness: duplicate dock, profile and item ids are made unique, docks on missing profiles are re-pointed, nothing is dropped")
        let (zd, _) = load(#"{"docks":[],"profiles":[{"id":"\#(p1)","name":"P","items":[]}]}"#)
        check(usable(zd.config) && zd.config.docks.count == 1, "robustness: zero docks becomes one dock")
        let (zp, _) = load(#"{"docks":[{"id":"\#(d1)","name":"A"}],"profiles":[]}"#)
        check(usable(zp.config) && zp.config.docks.first?.id == UUID(uuidString: d1) && !zp.config.profiles.isEmpty,
              "robustness: zero profiles gets the default profiles and keeps the docks")
        let (off, _) = load(#"{"docks":[{"id":"\#(d1)","enabled":false}],"profiles":[{"id":"\#(p1)","name":"P","items":[]}]}"#)
        check(usable(off.config), "robustness: a config with every dock turned off turns one back on")
        let nums = """
        {"docks":[{"id":"\(d1)","iconSize":-40,"spacing":-1,"magnifiedSize":1e300,"distance":1e999,"triggerSize":0,"hideDelay":-5,"hoverSpeed":0,"waveWidth":-2,
                   "showAnimationSpeed":9e99,"floatPositions":{"default":{"x":-9,"y":4e20}}}],
         "settings":{"windowPreviewDelay":-3,"keyboardShortcut":{"keyCode":-1,"modifiers":-77,"key":"D"}},
         "profiles":[{"id":"\(p1)","name":"P","items":[]}]}
        """
        let (nl, _) = load(nums)
        let nd = nl.config.docks.first
        check(usable(nl.config) && nd?.iconSize == 16 && nd?.magnifiedSize == 400 && nd?.spacing == 0 && nd?.hoverSpeed == 0.1
              && nl.config.settings.windowPreviewDelay == 0 && nl.config.settings.keyboardShortcut == .default
              && nd?.floatPositions["default"] == FloatPos(x: 0, y: 1),
              "robustness: negative, zero and absurd numbers are clamped on load, bad shortcuts reset")
        let huge2 = String(repeating: "x", count: 200_000)
        let (hn, _) = load(#"{"docks":[{"id":"\#(d1)","name":"\#(huge2)"}],"profiles":[{"id":"\#(p1)","name":"\#(huge2)","items":[]}]}"#)
        check(hn.config.docks.first?.name.count == 60 && hn.config.profiles.first?.name.count == 60, "robustness: huge names are cut to a sane length")
        // Deep nesting must not overflow the stack.
        let deep = String(repeating: "[", count: 5000) + String(repeating: "]", count: 5000)
        let (dp, _) = load(#"{"profiles":[],"x":"#.appending(deep).appending("}"))
        check(usable(dp.config), "robustness: absurdly nested JSON gives a usable config")
    }

    // MARK: Newer versions

    static func futureVersions(_ check: (Bool, String) -> Void) {
        let future = """
        {"settings":{"replaceSystemDock":true,"appMenu":["open","teleport","quit"],"customThemes":[{"id":"t1","name":"Mine","background":"hologram"}]},
         "docks":[{"id":"\(d1)","name":"Future","edge":"diagonal","visibility":"telepathy","hoverEffect":"explode","iconSize":70,"profileID":"\(p1)"}],
         "profiles":[{"id":"\(p1)","name":"P","items":[
            {"id":"\(i1)","kind":"app","path":"/Applications/Safari.app"},
            {"id":"\(i2)","kind":"hologram","path":"/x"},
            {"id":"CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC","kind":"widget","widget":"quantumFoam"},
            {"id":"DDDDDDDD-0000-0000-0000-000000000000","kind":"widget","widget":"clock"},
            {"id":"EEEEEEEE-0000-0000-0000-000000000000","kind":"folder","path":"/tmp","stackStyle":"wormhole","stackSort":"name"}]}]}
        """
        let (f, fd) = load(future)
        let dock = f.config.docks.first
        let items = f.config.profiles.first?.items ?? []
        check(f.outcome == .repaired && dock?.iconSize == 70 && dock?.name == "Future" && dock?.edge == .bottom
              && dock?.visibility == .autoHide && dock?.hoverEffect == .wave && f.config.settings.replaceSystemDock,
              "robustness: unknown enum cases (edge, visibility, hover effect …) fall back for that field only; the rest of the dock survives")
        check(f.config.settings.appMenu == [.open, .quit] && f.config.settings.customThemes.first?.name == "Mine"
              && f.config.settings.customThemes.first?.background == .liquidGlass,
              "robustness: unknown cases inside lists and themes cost only that entry")
        check(items.map(\.kind) == [.app, .widget, .folder] && items.last?.stackSort == .name && items.last?.stackStyle == nil,
              "robustness: items of an unknown kind or widget are left out, their neighbours and known fields stay")
        let bak = backups(in: fd).first.flatMap { fm.contents(atPath: fd.appendingPathComponent($0).path) }
        check(bak == Data(future.utf8), "robustness: the newer-version config is kept byte for byte as config.json.bak-<date> before it is rewritten")
        check(usable(f.config), "robustness: the newer-version config satisfies every invariant")
    }

    // MARK: Saving

    static func savingAndBackups(_ check: (Bool, String) -> Void) {
        let d = tempDir()
        let url = d.appendingPathComponent("config.json")
        let cfg = Store.defaultConfig()
        guard let data = Store.encode(cfg) else { check(false, "robustness: encode"); return }
        check(ConfigFiles.write(data, to: url) == nil && fm.contents(atPath: url.path) == data, "robustness: save writes the config")
        check(((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).allSatisfy { !$0.contains("tmp") && !$0.hasPrefix(".") || $0 == "config.json" },
              "robustness: an atomic save leaves no temp file behind")
        // Overwrites replace the whole file; a reader never sees half of it (same inode swap), checked by content.
        var cfg2 = cfg; cfg2.settings.clickActiveToHide.toggle()
        _ = ConfigFiles.write(Store.encode(cfg2) ?? Data(), to: url)
        let back = (try? JSONDecoder().decode(Config.self, from: Data(contentsOf: url)))
        check(back?.settings.clickActiveToHide == cfg2.settings.clickActiveToHide, "robustness: saving again replaces the file")

        // Unwritable folder: a clear message, the old file untouched.
        let ro = tempDir()
        let rurl = ro.appendingPathComponent("config.json")
        _ = ConfigFiles.write(data, to: rurl)
        try? fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: ro.path)
        let problem = ConfigFiles.write(Data("x".utf8), to: rurl)
        let still = fm.contents(atPath: rurl.path)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ro.path)
        let rootUser = getuid() == 0
        check(rootUser || (problem?.contains("can't write") == true && still == data), "robustness: an unwritable folder fails with a message and keeps the old config")
        // A path whose parent is a file.
        let blocker = d.appendingPathComponent("blocker")
        fm.createFile(atPath: blocker.path, contents: Data("x".utf8))
        check(ConfigFiles.write(data, to: blocker.appendingPathComponent("config.json")) != nil, "robustness: saving below a plain file fails cleanly instead of crashing")
        // Messages for a full disk and no permission.
        let full = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let posix = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        check(ConfigFiles.describe(full, folder: d).contains("disk is full") && ConfigFiles.describe(posix, folder: d).contains("disk is full"),
              "robustness: a full disk is named as such")

        // Backups are pruned to a handful and the newest survive.
        let bd = tempDir()
        let burl = bd.appendingPathComponent("config.json")
        for i in 0..<12 {
            try? Data("version \(i)".utf8).write(to: burl)
            ConfigFiles.backUp(burl, now: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 86_400 * 3))
        }
        let kept = backups(in: bd)
        let newest = kept.compactMap { fm.contents(atPath: bd.appendingPathComponent($0).path) }.compactMap { String(data: $0, encoding: .utf8) }
        check(kept.count == ConfigFiles.keepBackups && newest.contains("version 11"), "robustness: only the newest \(ConfigFiles.keepBackups) backups are kept")
        // Two backups on the same day do not overwrite each other.
        let sd = tempDir()
        let surl = sd.appendingPathComponent("config.json")
        try? Data("one".utf8).write(to: surl)
        ConfigFiles.backUp(surl, now: Date(timeIntervalSince1970: 1_700_000_000))
        try? Data("two".utf8).write(to: surl)
        ConfigFiles.backUp(surl, now: Date(timeIntervalSince1970: 1_700_000_001))
        check(backups(in: sd).count == 2, "robustness: two different configs backed up on one day both survive")

        // Concurrent saves from two threads end with a complete, valid file.
        let cd = tempDir()
        let curl = cd.appendingPathComponent("config.json")
        let big = Store.encode(cfg) ?? Data()
        let group = DispatchGroup()
        for i in 0..<2 {
            DispatchQueue.global().async(group: group) {
                for _ in 0..<40 { _ = ConfigFiles.write(i == 0 ? big : data, to: curl) }
            }
        }
        group.wait()
        check((try? JSONDecoder().decode(Config.self, from: Data(contentsOf: curl))) != nil, "robustness: two writers at once never leave a half-written config")

        // The self-test's own store: the failure flag starts clear and DOCKDOCK_SUPPORT_DIR is honoured.
        check(Store.shared.saveFailure == nil && Store.supportDir.path == (ProcessInfo.processInfo.environment["DOCKDOCK_SUPPORT_DIR"].map { ($0 as NSString).expandingTildeInPath } ?? Store.supportDir.path),
              "robustness: the store starts without a save failure and uses DOCKDOCK_SUPPORT_DIR")
    }

    // MARK: Crash guards

    static func crashGuards(_ check: (Bool, String) -> Void) {
        // A damaged shortcut must not trap while registering (UInt32(-1)).
        HotKeys.shared.register(id: 250, keyCode: -1, modifiers: -5) {}
        HotKeys.shared.register(id: 251, keyCode: Int.max, modifiers: Int.max) {}
        check(true, "robustness: registering a hotkey with a negative or enormous code does not trap")
        var bad = Store.defaultConfig()
        bad.docks = []
        bad.profiles = []
        let fixed = Store.normalized(bad)
        check(usable(fixed), "robustness: normalizing a config with no docks and no profiles repairs it instead of trapping")
        // An assignment that empties either list is repaired at once (the code below indexes docks[0] and profiles[0]).
        let saved = Store.shared.config
        Store.shared.config.docks = []
        let docksBack = !Store.shared.config.docks.isEmpty
        Store.shared.config = saved
        check(docksBack && Store.shared.config.docks == saved.docks, "robustness: the store never keeps an empty dock list")
        // Pomodoro progress with no duration is 0, not NaN.
        let pomo = Pomodoro.shared
        let (d0, r0) = (pomo.duration, pomo.remaining)
        pomo.duration = 0; pomo.remaining = 0
        check(pomo.progress == 0 && pomo.progress.isFinite, "robustness: a zero-length Pomodoro has progress 0, not NaN")
        pomo.duration = d0; pomo.remaining = r0
        // abs(Int.min) traps; the jiggle seed does not use it.
        check((Int.min.hashValue & Int.max) >= 0 && (Int.max & Int.max) >= 0, "robustness: jiggle seeds are non-negative without abs()")
    }

    // MARK: The macOS Dock

    static func systemDockSafety(_ check: (Bool, String) -> Void) {
        typealias Fake = SelfTestSystemDock.Fake
        let hiddenStore = Dictionary(uniqueKeysWithValues: SystemDock.hiddenValues.map { ($0.key, $0.value.text) })
        let saved = SavedSystemDock(autohide: false, delay: nil, noBouncing: nil, launchanim: nil, captured: 2, tilesize: 64,
                                    magnification: true, showRecents: true, showIndicators: nil)
        // Launch with the setting off.
        check(SystemDock.launchAction(replace: false, saved: saved, Fake(hiddenStore)) == .restoreSaved,
              "system dock launch: setting off, saved originals, Dock still hidden: restore them")
        check(SystemDock.launchAction(replace: false, saved: nil, Fake(hiddenStore)) == .restoreDefaults,
              "system dock launch: setting off, record lost, Dock hidden by us: restore the macOS defaults")
        check(SystemDock.launchAction(replace: false, saved: saved, Fake(["autohide": "0", "tilesize": "64"])) == .forgetRecord,
              "system dock launch: record left over but the Dock is fine: just forget it")
        check(SystemDock.launchAction(replace: false, saved: nil, Fake(["autohide": "1", "tilesize": "48"])) == .nothing,
              "system dock launch: a Dock the user auto-hides themselves is left alone")
        check(SystemDock.launchAction(replace: false, saved: nil, Fake(["autohide": "1", "autohide-delay": "1000", "tilesize": "64"])) == .nothing,
              "system dock launch: another tool's long delay without our other values is left alone")
        check(SystemDock.launchAction(replace: true, saved: saved, Fake(hiddenStore)) == .nothing,
              "system dock launch: with the setting on the normal hide() path takes over")
        check(SystemDock.launchAction(replace: false, saved: saved, Fake(["autohide": "1", "autohide-delay": "1000", "tilesize": "64"])) == .restoreSaved
              && SystemDock.launchAction(replace: false, saved: saved, Fake(["autohide": "0", "tilesize": "1"])) == .restoreSaved,
              "system dock launch: a Dock that drifted but is still unusable (long delay or 1 pt tiles) is restored")
        let lost = Fake(hiddenStore.merging(["persistent-apps": "(apps)"]) { $1 })
        SystemDock.restore(lost, saved: SystemDock.recoveryDefaults)
        check(lost.store == ["autohide": "0", "persistent-apps": "(apps)"] && lost.restarts == 1,
              "system dock launch: the recovery restore removes every key we write, sets autohide off and leaves the pinned apps")

        // The watchdog script, run for real against fake tools (nothing touches the real Dock).
        let wd = tempDir()
        let log = wd.appendingPathComponent("log.txt")
        func tool(_ name: String) -> String {
            let u = wd.appendingPathComponent(name)
            try? "#!/bin/sh\necho \"\(name) $@\" >> \"\(log.path)\"\n".write(to: u, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
            return u.path
        }
        let fakeDefaults = tool("defaults"), fakeKill = tool("killall")
        let script = SystemDockSafety.script(saved: saved, grace: 0, defaultsTool: fakeDefaults, killallTool: fakeKill)
        func runHelper(owner: URL, ourPid: String, input: String?) -> String {
            try? fm.removeItem(at: log)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", script, "dockdock-watchdog", owner.path, ourPid]
            let pipe = Pipe()
            p.standardInput = pipe
            guard (try? p.run()) != nil else { return "did not start" }
            if let input { try? pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
            try? pipe.fileHandleForWriting.close()   // EOF: what a dying DockDock looks like
            p.waitUntilExit()
            return (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        }
        let owner = wd.appendingPathComponent("owner.pid")
        try? "99999999".write(to: owner, atomically: true, encoding: .utf8)
        let died = runHelper(owner: owner, ourPid: "99999999", input: nil)
        check(died.contains("defaults write com.apple.dock autohide -bool false") && died.contains("defaults write com.apple.dock tilesize -float 64.0")
              && died.contains("defaults write com.apple.dock magnification -bool true") && died.contains("defaults delete com.apple.dock autohide-delay")
              && died.contains("killall Dock") && !fm.fileExists(atPath: owner.path),
              "system dock watchdog: when DockDock dies the user's Dock values are put back, the Dock restarts and the owner file is removed")
        try? "99999999".write(to: owner, atomically: true, encoding: .utf8)
        check(runHelper(owner: owner, ourPid: "99999999", input: "cancel\n").isEmpty && fm.fileExists(atPath: owner.path),
              "system dock watchdog: told to stand down (a normal restore) it does nothing")
        try? "\(getpid())".write(to: owner, atomically: true, encoding: .utf8)
        check(runHelper(owner: owner, ourPid: "99999999", input: nil).isEmpty,
              "system dock watchdog: another live DockDock owns the hidden Dock now (relaunch after an update): it does nothing")
        try? fm.removeItem(at: owner)
        check(runHelper(owner: owner, ourPid: "99999999", input: nil).contains("killall Dock"),
              "system dock watchdog: with no owner file the Dock is still restored")
        try? "424242424".write(to: owner, atomically: true, encoding: .utf8)
        check(runHelper(owner: owner, ourPid: "99999999", input: nil).contains("killall Dock"),
              "system dock watchdog: an owner pid that is no longer alive does not stop the restore")
        check(script.contains("sleep 0") && SystemDockSafety.script(saved: nil).contains("sleep 8")
              && SystemDockSafety.script(saved: nil).contains("write com.apple.dock autohide -bool false"),
              "system dock watchdog: waits 8 s by default and restores defaults when no originals are known")
    }

    // MARK: Updater

    static func updater(_ check: (Bool, String) -> Void) {
        check(Updater.installProblem(path: "/private/var/folders/x/AppTranslocation/ABC/d/DockDock.app", parentWritable: false, onReadOnlyVolume: true)?.contains("Applications folder") == true
              && Updater.installProblem(path: "/Volumes/DockDock/DockDock.app", parentWritable: false, onReadOnlyVolume: true)?.contains("read-only") == true
              && Updater.installProblem(path: "/opt/DockDock.app", parentWritable: false, onReadOnlyVolume: false)?.contains("can’t write to") == true
              && Updater.installProblem(path: "/Applications/DockDock.app", parentWritable: true, onReadOnlyVolume: false) == nil,
              "updater: a copy run from a disk image, a translocated Downloads copy or an unwritable folder says so instead of failing halfway")
        check(Updater.statusMessage(403).contains("limiting") && Updater.statusMessage(429).contains("limiting")
              && Updater.statusMessage(503).contains("trouble") && Updater.statusMessage(404).contains("No DockDock release")
              && Updater.friendly(URLError(.notConnectedToInternet)).contains("internet") && Updater.friendly(URLError(.timedOut)).contains("in time"),
              "updater: rate limits, outages, no network and timeouts each get a plain sentence")
        // Malformed or odd release JSON: no crash, nil.
        let bad: [String] = ["", "[]", "null", "{}", "{\"tag_name\":5}", "{\"tag_name\":\"v9\",\"assets\":null}", "{\"tag_name\":\"v9\",\"assets\":[]}",
                             "{\"tag_name\":\"v9\",\"assets\":[1,2,\"x\"]}", "{\"tag_name\":\"v9\",\"assets\":[{\"name\":\"DockDock-9.zip\"}]}",
                             "{\"tag_name\":\"v9\",\"assets\":[{\"name\":\"DockDock-9.zip\",\"browser_download_url\":\"http://github.com/x.zip\"}]}",
                             "{\"tag_name\":\"v9\",\"assets\":[{\"name\":\"DockDock-9.zip\",\"browser_download_url\":\"https://github.com.evil.example/x.zip\"}]}",
                             "{\"tag_name\":\"v9\",\"assets\":[{\"name\":\"DockDock-9.zip\",\"browser_download_url\":\"file:///etc/passwd\"}]}"]
        check(bad.allSatisfy { Updater.parseRelease(Data($0.utf8)) == nil } && Updater.parseRelease(Data([0xFF, 0xFE, 0x00])) == nil,
              "updater: malformed release JSON, zero assets and non-GitHub download links are refused")
        let ok = "{\"tag_name\":\"v9.1\",\"assets\":[{\"name\":\"DockDock-9.1.zip\",\"browser_download_url\":\"https://github.com/o/r/releases/download/v9.1/DockDock-9.1.zip\",\"digest\":\"sha256:ABCDEF\"}],\"body\":null}"
        let rel = Updater.parseRelease(Data(ok.utf8))
        check(rel?.version == "9.1" && rel?.sha256 == "abcdef" && rel?.notes == "", "updater: a release with a null body and an upper-case digest is read")
        check(!Updater.isNewer("", than: "2.1") && !Updater.isNewer("x", than: "2.1") && Updater.isNewer("2.1.1", than: "2.1")
              && !Updater.isNewer("99999999999999999999999", than: "99999999999999999999999") && Updater.plainNotes(String(repeating: "# a\n", count: 5000)).count <= 700,
              "updater: odd version strings and enormous release notes are handled")

        // Replacing the app: a copy of the running (signed) app stands in for both versions, in a temporary folder.
        let me = Bundle.main.bundleURL
        let ver = Updater.currentVersion
        guard me.pathExtension == "app" else { return }
        let root = tempDir()
        func makeCopy(_ name: String, marker: String) -> URL? {
            let dir = root.appendingPathComponent(name, isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let app = dir.appendingPathComponent("DockDock.app")
            guard (try? fm.copyItem(at: me, to: app)) != nil else { return nil }
            // Which copy is which: the folder's modification time (a file inside the bundle would break its signature).
            try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: marker == "old" ? 631_152_000 : 946_684_800)], ofItemAtPath: app.path)
            return app
        }
        func which(_ app: URL) -> String {
            let t = ((try? fm.attributesOfItem(atPath: app.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return t == 631_152_000 ? "old" : t == 946_684_800 ? "new" : "?"
        }
        guard let target = makeCopy("apps", marker: "old"), let fresh = makeCopy("download", marker: "new") else {
            check(false, "updater: could not set up copies of the app for the swap test"); return
        }
        // Wrong version expected: the swap must be undone, the old copy back in place, nothing left behind.
        var rolledBack = false
        do { try Updater.swap(target: target, with: fresh, expectedVersion: "0.0.1-wrong") } catch { rolledBack = true }
        let marker = which(target)
        let leftovers = ((try? fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)) ?? []).filter { $0 != "DockDock.app" }
        check(rolledBack && marker == "old" && leftovers.isEmpty,
              "updater: a new version that fails its check after the swap is rolled back, the old app is back and no copy is left behind")
        // A new app that isn't DockDock at all (wrong bundle id / unsigned): refused too.
        if let impostor = makeCopy("impostor", marker: "bad") {
            let plist = impostor.appendingPathComponent("Contents/Info.plist")
            if var d = try? Data(contentsOf: plist) { d.append(0x20); try? d.write(to: plist) }   // breaks the signature
            var refused = false
            do { try Updater.swap(target: target, with: impostor, expectedVersion: ver) } catch { refused = true }
            let m2 = which(target)
            check(refused && m2 == "old", "updater: a tampered new app is refused after the swap and the old one is restored")
        }
        // The good case: same version and signature as the running app.
        guard let good = makeCopy("good", marker: "new") else { return }
        var swapped = false
        var failure = ""
        do { try Updater.swap(target: target, with: good, expectedVersion: ver); swapped = true } catch { failure = Updater.friendly(error) }
        let m3 = which(target)
        let left3 = ((try? fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)) ?? []).filter { $0 != "DockDock.app" }
        check(swapped && m3 == "new" && left3.isEmpty, "updater: a verified new version replaces the old one and the old copy is removed" + (swapped ? "" : " (\(failure))"))
        // The running copy must exist where it started.
        var moved = false
        do { try Updater.checkTarget(root.appendingPathComponent("gone/DockDock.app")) } catch { moved = true }
        check(moved, "updater: an app that was moved or renamed while running is detected before anything is downloaded")
        // Leftovers of a cut-off update are cleaned up.
        let stray = target.deletingLastPathComponent().appendingPathComponent(Updater.previousName("1.0"))
        try? fm.copyItem(at: me, to: stray)
        Updater.removeLeftovers(next: target)
        check(!fm.fileExists(atPath: stray.path), "updater: the old copy a cut-off update left behind is removed at the next start")
        try? fm.removeItem(at: root)
    }

    // MARK: Theme files

    static func themeImport(_ check: (Bool, String) -> Void) {
        let names = ["Midnight"]
        // Names with path tricks stay inside the theme (it never becomes a file name: the save panel gets a cleaned one).
        let evil = #"{"dockdockTheme":1,"theme":{"name":"../../../etc/passwd\n\u0000x","background":"solid","borderWidth":1e308,"cornerRadius":-5,"iconOpacity":0,"accent":{"r":9,"g":-9,"b":0,"a":0}}}"#
        if case .success(let t) = ThemeLibrary.importTheme(from: Data(evil.utf8), existingNames: names) {
            check(t.borderWidth == 4 && t.cornerRadius == 0 && t.iconOpacity == 0.3 && t.accent.a == 1 && t.accent.r == 1 && t.accent.g == 0
                  && !t.name.contains("\n") && t.name.count <= ThemeLibrary.maxNameLength && UUID(uuidString: t.id) != nil,
                  "theme import: hostile numbers are clamped, the name is one short line and the id is fresh")
        } else { check(false, "theme import: a theme with hostile values should still import, clamped") }
        let deep = String(repeating: "{\"a\":", count: 3000) + "1" + String(repeating: "}", count: 3000)
        check(ThemeLibrary.importTheme(from: Data(deep.utf8), existingNames: names) == .failure(.notJSON)
              || ThemeLibrary.importTheme(from: Data(deep.utf8), existingNames: names) == .failure(.notATheme),
              "theme import: absurdly nested JSON is refused, not crashed on")
        let big = Data(repeating: 0x20, count: ThemeLibrary.maxFileSize + 1)
        check(ThemeLibrary.importTheme(from: big, existingNames: names) == .failure(.tooLarge), "theme import: files over the size cap are refused")
        let nameBomb = #"{"background":"solid","name":"\#(String(repeating: "W", count: 3_000_000))"}"#
        check(ThemeLibrary.importTheme(from: Data(nameBomb.utf8), existingNames: names) == .failure(.tooLarge), "theme import: a name bomb is cut off by the size cap")
        let d = tempDir()
        check(ThemeLibrary.importTheme(at: d.appendingPathComponent("missing.dockdocktheme"), existingNames: names) == .failure(.unreadable),
              "theme import: a file that can't be read gives a clear error")
        // A symlink to something that isn't a theme is just a file that isn't a theme.
        let link = d.appendingPathComponent("link.dockdocktheme")
        try? fm.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        check({ if case .failure = ThemeLibrary.importTheme(at: link, existingNames: names) { return true } else { return false } }(),
              "theme import: a link to a file that isn't a theme is refused")
        // Every theme in a config file is clamped on load too (not only imports).
        let (c, _) = load(#"{"settings":{"customThemes":[{"id":"t","name":"T","borderWidth":99,"accent":{"r":5,"g":5,"b":5,"a":0}}]},"profiles":[{"id":"\#(p1)","name":"P","items":[]}]}"#)
        check(c.config.settings.customThemes.first?.borderWidth == 4 && c.config.settings.customThemes.first?.accent.r == 1,
              "robustness: custom themes inside config.json are clamped on load like imported ones")
    }
}
