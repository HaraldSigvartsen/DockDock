import AppKit

/// Self-test checks for full-screen detection: the decision as a table of real-world situations (the live watch never
/// runs in tests, so a full-screen app on the Mac can't change any result), the Spaces answer's shape, and the setting.
enum SelfTestFullScreen {
    typealias FW = FullScreenWatch
    typealias Win = FullScreenWatch.Window

    static func run(_ check: (Bool, String) -> Void) {
        // Displays in window-list coordinates (top-left origin): a notch MacBook, a plain external one to its right,
        // and the same external one when the menu bar stays visible in full screen.
        let notch = FW.Screen(id: 1, bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117), top: 32, uuid: "AAAAAAAA-0000-0000-0000-000000000001")
        let flat = FW.Screen(id: 2, bounds: CGRect(x: 1728, y: 0, width: 1920, height: 1080), top: 0, uuid: "BBBBBBBB-0000-0000-0000-000000000002")
        let flatBar = FW.Screen(id: 2, bounds: flat.bounds, top: 25, uuid: flat.uuid)

        let desktop = { (s: FW.Screen) in Win(pid: 10, owner: "Finder", layer: FW.desktopIconLayer, frame: s.bounds) }
        let backdrop = { (s: FW.Screen, owner: String) in Win(pid: 30, owner: owner, layer: FW.backdropLayer, frame: s.bounds) }
        let belowTop = { (s: FW.Screen, pid: pid_t) in
            Win(pid: pid, owner: "App", layer: 0, frame: CGRect(x: s.bounds.minX, y: s.bounds.minY + s.top, width: s.bounds.width, height: s.bounds.height - s.top))
        }
        let cover = { (s: FW.Screen, pid: pid_t, layer: Int) in Win(pid: pid, owner: "App", layer: layer, frame: s.bounds) }
        let types = { (n: Int?, m: Int?) -> [String: Int] in
            var t: [String: Int] = [:]
            if let n { t[notch.uuid!] = n }
            if let m { t[flat.uuid!] = m }
            return t
        }

        struct Case {
            var name: String
            var screens: [FW.Screen]
            var windows: [Win] = []
            var spaces: [String: Int]?
            var front: pid_t? = nil
            var regular = true
            var hint = false
            var seen: Set<CGDirectDisplayID> = []
            var ax = false
            var expect: Set<CGDirectDisplayID>
            var via: String? = nil
        }
        let cases: [Case] = [
            // Native full screen.
            Case(name: "notch Mac, native full screen: only the Space says so (no backdrop, no desktop, no Accessibility)",
                 screens: [notch], windows: [belowTop(notch, 20)], spaces: types(4, nil), expect: [1], via: "space type 4"),
            Case(name: "notch Mac, native full screen, no Spaces API: the Fullscreen Backdrop gives it away",
                 screens: [notch], windows: [belowTop(notch, 20), backdrop(notch, "WindowManager")], spaces: nil, expect: [1], via: "Backdrop"),
            Case(name: "same, but the Mac hides window owners (no Screen Recording): the backdrop layer still counts",
                 screens: [notch], windows: [belowTop(notch, 20), backdrop(notch, "")], spaces: nil, expect: [1]),
            Case(name: "notch Mac, maximized window on an ordinary Space: not full screen",
                 screens: [notch], windows: [belowTop(notch, 20), desktop(notch)], spaces: types(0, nil), expect: []),
            Case(name: "no notch, menu bar hides in full screen: the window covers the display",
                 screens: [flat], windows: [cover(flat, 20, 0)], spaces: types(nil, 0), expect: [2], via: "covers"),
            Case(name: "menu bar kept visible, no Spaces API, desktop icons off, no Accessibility: nothing can tell (documented gap)",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: nil, expect: []),
            Case(name: "menu bar kept visible, same situation with the Spaces API: type 4 catches it",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: types(nil, 4), expect: [2]),
            Case(name: "menu bar kept visible, Finder's desktop gone and no Spaces API",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: nil, seen: [2], expect: [2], via: "desktop gone"),
            Case(name: "menu bar kept visible, the app reports AXFullScreen",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: nil, ax: true, expect: [2], via: "AXFullScreen"),
            // Several displays.
            Case(name: "two displays with separate Spaces, full screen on the external one only",
                 screens: [notch, flat], windows: [cover(flat, 21, 0), belowTop(notch, 22), desktop(notch)], spaces: types(0, 4), expect: [2]),
            Case(name: "two displays, full screen on the built-in one only",
                 screens: [notch, flat], windows: [], spaces: types(4, 0), expect: [1]),
            Case(name: "separate Spaces off: one shared Space entry counts for every display",
                 screens: [notch, flat], windows: [], spaces: ["MAIN": 4], expect: [1, 2]),
            Case(name: "separate Spaces off, ordinary Space: nothing",
                 screens: [notch, flat], windows: [], spaces: ["MAIN": 0], expect: []),
            Case(name: "Split View (two apps share a full-screen Space)",
                 screens: [notch], windows: [CGRect(x: 0, y: 32, width: 864, height: 1085), CGRect(x: 864, y: 32, width: 864, height: 1085)]
                    .enumerated().map { Win(pid: pid_t(40 + $0.offset), owner: "App", layer: 0, frame: $0.element) },
                 spaces: types(4, nil), expect: [1]),
            // Windows that only look like full screen: they stay on an ordinary Space.
            Case(name: "borderless game or VLC-style window above the menu bar (layer 25), frontmost regular app",
                 screens: [notch], windows: [cover(notch, 50, 25)], spaces: types(0, nil), front: 50, expect: [1], via: "layer 25"),
            Case(name: "game at the shielding level (CGShieldingWindowLevel)",
                 screens: [flat], windows: [cover(flat, 51, Int(CGShieldingWindowLevel()))], spaces: types(nil, 0), front: 51, expect: [2]),
            Case(name: "a background tool's full-display overlay at a high level is not full screen",
                 screens: [notch], windows: [cover(notch, 60, 25)], spaces: types(0, nil), front: 20, regular: true, expect: []),
            Case(name: "the frontmost app is a menu bar tool with a full-display overlay",
                 screens: [notch], windows: [cover(notch, 60, 25)], spaces: types(0, nil), front: 60, regular: false, expect: []),
            Case(name: "the macOS Dock's own full-display window is never an app",
                 screens: [notch], windows: [Win(pid: 70, owner: "Dock", layer: 20, frame: notch.bounds)], spaces: types(0, nil), front: 70, expect: []),
            Case(name: "kiosk app asks to hide the Dock and its window nearly fills the display",
                 screens: [flat], windows: [Win(pid: 52, owner: "App", layer: 0, frame: CGRect(x: 1728, y: 20, width: 1920, height: 1060))],
                 spaces: types(nil, 0), front: 52, hint: true, expect: [2], via: "asks to hide the Dock"),
            Case(name: "the same window without the Dock request is just a big window",
                 screens: [flat], windows: [Win(pid: 52, owner: "App", layer: 0, frame: CGRect(x: 1728, y: 20, width: 1920, height: 1060))],
                 spaces: types(nil, 0), front: 52, expect: []),
            // Not full screen.
            Case(name: "Stage Manager: maximized window, desktop items hidden, ordinary Space",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: types(nil, 0), seen: [2], expect: []),
            Case(name: "Stage Manager without the Spaces API still reads a gone desktop as full screen (the old behaviour)",
                 screens: [flatBar], windows: [belowTop(flatBar, 20)], spaces: nil, seen: [2], expect: [2]),
            Case(name: "ordinary desktop with a few windows",
                 screens: [notch, flat], windows: [Win(pid: 1, owner: "A", layer: 0, frame: CGRect(x: 100, y: 100, width: 800, height: 600)), desktop(notch)],
                 spaces: types(0, 0), expect: []),
            Case(name: "full-display windows of the system itself (wallpaper, backstop, desktop) are not apps",
                 screens: [notch], windows: [Win(pid: 5, owner: "Window Server", layer: -2_147_483_626, frame: notch.bounds),
                                             Win(pid: 6, owner: "WindowManager", layer: -2_147_483_624, frame: notch.bounds), desktop(notch)],
                 spaces: nil, front: 5, expect: []),
        ]
        var failed: [String] = []
        for c in cases {
            var seen = c.seen
            var ctx = FW.Context()
            ctx.spaceTypes = c.spaces
            ctx.frontmostPID = c.front
            ctx.frontmostIsRegular = c.regular
            ctx.kioskHint = c.hint
            let v = FW.verdict(c.windows, c.screens, ctx, desktopSeen: &seen) { _ in c.ax }
            let reasonOK = c.via.map { via in v.reasons.values.contains { $0.contains(via) } } ?? true
            if v.displays != c.expect || !reasonOK { failed.append("\(c.name): got \(v.displays.sorted()) \(v.reasons.values.sorted())") }
        }
        check(failed.isEmpty, "full screen decisions (\(cases.count) situations): " + (failed.isEmpty ? "all as expected" : failed.joined(separator: " | ")))

        // The Spaces answer: read defensively, never crash on odd shapes.
        let sample: [[String: Any]] = [
            ["Display Identifier": "37d8832a-2d66-02ca-b9f7-8f30a301b230",
             "Current Space": ["ManagedSpaceID": 475, "id64": 475, "type": 4, "uuid": "x", "pid": 4242, "fs_wid": 9],
             "Spaces": [["type": 0], ["type": 4]]],
            ["Display Identifier": "Main", "Current Space": ["id64": 1, "type": 0], "Spaces": []],
        ]
        let snap = SpaceProbe.parse(sample)
        check(snap?.types["37D8832A-2D66-02CA-B9F7-8F30A301B230"] == 4 && snap?.types["MAIN"] == 0
              && snap?.details.first?.contains("pid 4242") == true,
              "Spaces: the current Space's type is read per display, 'Main' for shared Spaces")
        check(SpaceProbe.parse([]) == nil && SpaceProbe.parse([["Display Identifier": 5], ["Current Space": "x"],
                                                               ["Display Identifier": "A", "Current Space": ["type": "four"]]]) == nil,
              "Spaces: an unreadable answer gives nil, not a crash")
        if SpaceProbe.isAvailable, let live = SpaceProbe.read() {
            let unmatched = NSScreen.screens.filter { s in
                FW.spaceType(of: FW.Screen(id: Displays.displayID(s), bounds: .zero, top: 0, uuid: Displays.uuid(s)), in: live.types) == nil
            }
            check(unmatched.isEmpty, "Spaces: every connected display finds its entry in the live Spaces list")
        }

        // The setting and the controllers in a tool run.
        let empty = Data("{}".utf8)
        check((try? JSONDecoder().decode(DockSettings.self, from: empty))?.showDocksInFullScreen == false
              && DockSettings().showDocksInFullScreen == false,
              "docks stay out of full-screen displays unless 'Show docks in full screen' is turned on")
        check(AppDelegate.shared?.orderedControllers.allSatisfy { !$0.isHiddenForFullScreen } ?? true,
              "tool runs never hide a dock for a full-screen app on the Mac")
    }
}
