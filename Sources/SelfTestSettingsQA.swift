import AppKit
import Carbon
import SwiftUI

/// Self-test checks from the Settings QA pass: every stored setting is read somewhere, symbols and spellings in
/// the UI, the widget strip's logic, the shortcut recorder's rules, the Docks map's drag targets, contrast.
/// Called from `SelfTestSettings.run`. The source scans need the Sources folder next to the build (they say so
/// and are skipped when it isn't there, e.g. for a copy of the app that was moved).
enum SelfTestSettingsQA {
    static func run(_ check: (Bool, String) -> Void) {
        let src = SourceScan()
        reads(src, check)
        symbols(src, check)
        spelling(src, check)
        shortcuts(check)
        systemDock(check)
        layoutAndContrast(check)
        MainActor.assumeIsolated {
            strip(check)
            toast(check)
            mapDrag(check)
        }
    }

    // MARK: - Source scan

    /// The project's Swift files with `//` comments removed, found from the executable's place in `build/`.
    struct SourceScan {
        let files: [String: String]
        var available: Bool { !files.isEmpty }

        init() {
            var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
            var found: URL?
            for _ in 0..<6 {
                dir.deleteLastPathComponent()
                let candidate = dir.appendingPathComponent("Sources")
                if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("Models.swift").path) { found = candidate; break }
            }
            var out: [String: String] = [:]
            if let found, let e = FileManager.default.enumerator(at: found, includingPropertiesForKeys: nil) {
                for case let u as URL in e where u.pathExtension == "swift" {
                    guard let text = try? String(contentsOf: u, encoding: .utf8) else { continue }
                    let name = u.path.replacingOccurrences(of: found.path + "/", with: "")
                    out[name] = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
                        guard let r = line.range(of: "//") else { return String(line) }
                        // Not a comment when it sits inside a string (a URL).
                        let before = line[..<r.lowerBound]
                        return before.filter { $0 == "\"" }.count % 2 == 1 ? String(line) : String(before)
                    }.joined(separator: "\n")
                }
            }
            files = out
        }

        func uses(_ word: String, outside skip: (String) -> Bool) -> [String] {
            let re = try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b")
            return files.filter { name, text in
                !skip(name) && re?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            }.keys.sorted()
        }
    }

    /// Settings that are read through a helper in Models.swift: the helper has to be used elsewhere.
    private static let readThrough: [String: String] = [
        "hoverEffect": "effectiveHoverEffect",
        "appMenu": "appMenuHas",
        "screenID": "screen",   // Displays.screen(for:) reads the dock's display
    ]

    /// Stored on purpose and read nowhere the scan can see. Empty on purpose: a setting nothing reads is a dead one.
    private static let storedOnly: Set<String> = []

    private static func reads(_ src: SourceScan, _ check: (Bool, String) -> Void) {
        guard src.available else { print("note  source scans skipped (no Sources folder next to the build)"); return }
        let skip: (String) -> Bool = { n in
            n == "Models.swift" || n == "SettingsView.swift" || n == "SettingsCatalog.swift" || n.hasPrefix("SelfTest") || n == "ReadmeArt.swift"
        }
        check(!src.uses("iconSize", outside: skip).isEmpty && src.uses("zzNotASettingAnywhere", outside: skip).isEmpty,
              "the source scan finds a setting that is read and none that isn't")
        var dead: [String] = []
        for key in SettingsCatalog.keys.values.flatMap({ $0 }).sorted() where !storedOnly.contains(key) {
            if !src.uses(key, outside: skip).isEmpty { continue }
            if let helper = readThrough[key], !src.uses(helper, outside: skip).isEmpty { continue }
            dead.append(key)
        }
        check(dead.isEmpty, "every setting is read by the code that acts on it, not just stored and shown \(dead)")
        let model = src.files["Models.swift"] ?? ""
        let allowed = Set(readThrough.keys).union(storedOnly)
        check(allowed.allSatisfy { model.contains($0) || SettingsCatalog.keys.values.joined().contains($0) },
              "the read-through and stored-only lists name real settings")
    }

    private static func symbols(_ src: SourceScan, _ check: (Bool, String) -> Void) {
        guard src.available else { return }
        let re = try? NSRegularExpression(pattern: "(?:systemImage|systemName|symbol|systemSymbolName):\\s*\"([a-z0-9.]+)\"")
        var bad = Set<String>()
        for (name, text) in src.files where !name.hasSuffix("FileWidgets.swift") {   // (its `symbol:` is a unit's symbol)
            for m in re?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
                guard let r = Range(m.range(at: 1), in: text) else { continue }
                let name = String(text[r])
                if NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil { bad.insert(name) }
            }
        }
        check(bad.isEmpty, "every SF Symbol named in the code exists on this macOS \(bad.sorted())")
        let table = SettingsPage.allCases.map(\.symbol) + WidgetKind.allCases.map(\.symbol)
            + GalleryKinds.sectionSymbols + ["dock.rectangle", "menubar.rectangle", "sidebar.left", "sidebar.right", "move.3d"]
        let missing = table.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check(missing.isEmpty, "every symbol a page, section or widget lists exists \(Set(missing).sorted())")
    }

    private enum GalleryKinds {
        static var sectionSymbols: [String] { WidgetGalleryCatalog.sections.map(\.symbol) }
    }

    /// The UI is British English (AppLocale.swift): no American spellings in the words people read.
    private static func spelling(_ src: SourceScan, _ check: (Bool, String) -> Void) {
        guard src.available else { return }
        let words = ["Behavior", "behavior", "Customize", "customize", "Minimize", "minimize", "Favorite", "favorite", "Gray", "gray",
                     "Color", "color", "Colors", "colors", "Colorful", "colorful"]
        let re = try? NSRegularExpression(pattern: "\"[^\"\\n]*\\b(\(words.joined(separator: "|")))\\b[^\"\\n]*\"")
        var hits: [String] = []
        // (The widgets' own texts, Sources/Widgets, are the widgets' to settle: "Color Picker" is still theirs.)
        for (name, text) in src.files where !name.hasPrefix("SelfTest") && !name.hasPrefix("Widgets/") {
            for m in re?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
                guard let r = Range(m.range, in: text) else { continue }
                let lit = String(text[r])
                // Only sentences count (a lone word is a key or a constant).
                if lit.contains(" ") { hits.append("\(name): \(lit)") }
            }
        }
        check(hits.isEmpty, "UI strings use British spelling (colour, behaviour …) \(hits.prefix(5))")
    }

    // MARK: - Shortcut recorder

    private static func systemDock(_ check: (Bool, String) -> Void) {
        let saved = SavedSystemDock(autohide: false, delay: nil)
        check(!SystemDock.canRestore(replacing: false, saved: nil) && SystemDock.canRestore(replacing: true, saved: nil)
              && SystemDock.canRestore(replacing: false, saved: saved), "Restore the macOS Dock is live only while DockDock has hidden it")
    }

    private static func shortcuts(_ check: (Bool, String) -> Void) {
        func s(_ code: Int, _ m: Int, _ key: String = "X") -> KeyShortcut { KeyShortcut(keyCode: code, modifiers: m, key: key) }
        check(s(kVK_ANSI_Q, cmdKey).problem != nil && s(kVK_ANSI_C, cmdKey | shiftKey).problem != nil,
              "recorder: ⌘ or ⇧⌘ plus a letter is refused (it would take Copy and Quit from every app)")
        check(s(kVK_Space, cmdKey).problem != nil && s(kVK_Tab, cmdKey).problem != nil, "recorder: ⌘Space and ⌘Tab are refused")
        check(s(kVK_Space, controlKey).problem != nil && s(kVK_Space, controlKey | cmdKey).problem != nil
              && s(kVK_Space, optionKey | cmdKey).problem != nil, "recorder: the macOS space shortcuts are refused")
        check(s(kVK_LeftArrow, controlKey).problem != nil && s(kVK_UpArrow, controlKey | shiftKey).problem != nil,
              "recorder: ⌃ with an arrow (Spaces, Mission Control) is refused")
        check(s(kVK_ANSI_K, controlKey | optionKey).problem == nil && s(kVK_ANSI_J, controlKey | cmdKey).problem == nil
              && KeyShortcut.default.problem == nil && s(kVK_F5, optionKey).problem == nil, "recorder: ordinary ⌃/⌥ shortcuts and the default pass")
        check(KeyCaps.spoken("⌃") == "Control" && KeyCaps.spoken("⌘") == "Command" && KeyCaps.spoken("D") == "D",
              "key caps are read out as words, not symbols")
    }

    // MARK: - Layout helpers and contrast

    private static func layoutAndContrast(_ check: (Bool, String) -> Void) {
        let sizes = [CGSize(width: 100, height: 20), CGSize(width: 100, height: 30), CGSize(width: 100, height: 20), CGSize(width: 300, height: 20)]
        let a = FlowLayout.arrange(sizes: sizes, width: 250, spacing: 10, rowSpacing: 6)
        check(a.frames[0].minX == 0 && a.frames[1].minX == 110 && a.frames[2].minY == 36 && a.frames[2].minX == 0 && a.frames[3].minY == 62,
              "chips wrap onto a new row when the next one doesn't fit")
        check(a.size.height == 82 && FlowLayout.arrange(sizes: [], width: 100, spacing: 4, rowSpacing: 4).size == .zero, "the flow's size covers all rows (and is empty for none)")
        let green = RGBA(hex: 0x34E89E), blue = RGBA(hex: 0x0A84FF), lightGrey = RGBA(0.85, 0.85, 0.85)
        check(green.readableText == .black && blue.readableText == .white && lightGrey.readableText == .black,
              "text on an accent fill is black or white, whichever can be read")
        check(lightGrey.settingsTint(dark: false) == .accentColor && blue.settingsTint(dark: false) == blue.color
              && lightGrey.settingsTint(dark: true) == lightGrey.color, "Settings tints with the dock's accent only when it is visible on the window")
        let black = RGBA(0, 0, 0), white = RGBA(1, 1, 1)
        check(abs(black.contrast(withLuminance: white.luminance) - 21) < 0.01, "the contrast ratio of black on white is 21")
        // Every preset theme's accent, as the Settings chips use it, has text that reads on it (WCAG AA large: 3).
        let weak = Theme.presets.filter { t in
            (t.accent.readableText == .white ? t.accent.contrast(withLuminance: 1) : t.accent.contrast(withLuminance: 0)) < 3
        }.map(\.name)
        check(weak.isEmpty, "text on every preset theme's accent chip has a contrast of at least 3 \(weak)")
    }

    // MARK: - Widget strip

    @MainActor private static func strip(_ check: (Bool, String) -> Void) {
        let cats = DEModel.categories
        check(WidgetStrip.tabs.first == WidgetStrip.suggestedTab && Array(WidgetStrip.tabs.dropFirst()) == cats, "the strip's tabs are Suggested, then the categories")
        check(WidgetStrip.shownCategory(WidgetStrip.suggestedTab) == WidgetStrip.suggestedTab, "Suggested is a valid tab")
        let sug = WidgetGalleryCatalog.suggested
        check(sug.count >= 6 && Set(sug).count == sug.count && Set(sug.map(\.category)).count >= 4,
              "Suggested lists at least six different widgets from several categories")
        check(WidgetStrip.kinds(category: WidgetStrip.suggestedTab, query: "") == sug
              && WidgetStrip.kinds(category: "Mac", query: "").allSatisfy { $0.category == "Mac" }
              && WidgetStrip.kinds(category: "Mac", query: "clock").contains(.clock), "a search looks through every widget, whatever tab is open")
        check(WidgetStrip.kinds(category: "Mac", query: "   ") == WidgetStrip.kinds(category: "Mac", query: ""), "a blank search is no search")
        check(WidgetStrip.shownCount(total: 17, expanded: false) == 6 && WidgetStrip.shownCount(total: 17, expanded: true) == 17
              && WidgetStrip.shownCount(total: 4, expanded: false) == 4, "a long list shows two rows until Show all")
        let g = WidgetGalleryCatalog.entries
        check(sug.allSatisfy { g[$0.rawValue] != nil }, "every suggested widget is in the gallery table")
        // The palette strings that travel with a drag.
        check(PaletteDrop.item(for: PaletteDrop.payload(.battery))?.widget == .battery && PaletteDrop.item(for: PaletteDrop.separator)?.kind == .separator
              && PaletteDrop.item(for: UUID().uuidString) == nil && PaletteDrop.item(for: "dockdock-widget:nonsense") == nil,
              "a dragged palette string becomes a widget or separator; an item id or nonsense becomes nothing")
        check(WidgetKind.allCases.allSatisfy { PaletteDrop.item(for: PaletteDrop.payload($0))?.widget == $0 }, "every widget survives the drag payload round trip")
        let m = GalleryMemory.self
        check(WidgetGalleryCatalog.sections.allSatisfy { m.section(named: m.name($0)) == $0 } && m.section(named: "x") == nil,
              "the gallery remembers any of its lists by name")
    }

    @MainActor private static func toast(_ check: (Bool, String) -> Void) {
        let t = AddToast.shared
        var undone = 0
        t.show("Added Clock to Main Dock") { undone += 1 }
        check(t.text == "Added Clock to Main Dock" && t.canUndo, "the add note shows with Undo")
        t.performUndo()
        check(undone == 1 && t.text == nil && !t.canUndo, "Undo runs once and clears the note")
        t.performUndo()
        check(undone == 1, "Undo after the note is gone does nothing")
        // The real flow: add to a dock, then undo, leaves the profile as it was.
        let store = Store.shared
        let id = store.config.docks[0].id
        let before = store.profile(forDock: id).items.map(\.id)
        StripAdd.add(.widget(.dice), to: id, title: "Dice")
        let added = store.profile(forDock: id).items.count == before.count + 1 && AddToast.shared.canUndo
        AddToast.shared.performUndo()
        check(added && store.profile(forDock: id).items.map(\.id) == before, "adding a widget from the strip and pressing Undo leaves the Profile as it was")
        t.dismiss()
    }

    // MARK: - Docks map

    @MainActor private static func mapDrag(_ check: (Bool, String) -> Void) {
        guard !NSScreen.screens.isEmpty else { return }
        let L = DMLayout(size: CGSize(width: 564, height: 300), metrics: [:])
        guard let s = L.screens.first else { check(false, "the Docks map lays out the displays"); return }
        var d = DockConfig()
        // Every edge and alignment puts the bar inside its display tile.
        var outside: [String] = []
        for e in [DockEdge.bottom, .top, .left, .right, .floating] {
            for a in DockAlign.allCases {
                d.edge = e
                d.align = a
                for sc in L.screens {
                    let r = L.barRect(d, edge: e, align: a, float: nil, on: sc)
                    if !sc.rect.insetBy(dx: -0.5, dy: -0.5).contains(r) { outside.append("\(e) \(a)") }
                }
            }
        }
        check(outside.isEmpty, "the Docks map keeps every bar inside its display \(outside.prefix(3))")
        let r = s.rect
        d.edge = .bottom
        d.align = .center
        func target(_ x: CGFloat, _ y: CGFloat, dock: DockConfig) -> DMTarget? {
            L.target(for: DMDrag(id: dock.id, point: CGPoint(x: x, y: y), grab: CGSize(width: 10, height: 5)), dock: dock)
        }
        let t1 = target(r.midX, r.maxY - 4, dock: d)
        check(t1?.edge == .bottom && t1?.align == .center && t1?.fromZone == true, "map: dropping on the bottom middle puts the Dock at the bottom, centred")
        let t2 = target(r.minX + 3, r.midY, dock: d)
        check(t2?.edge == .left && t2?.fromZone == true, "map: dropping on the left edge moves the Dock to the left")
        let t3 = target(r.maxX - 3, r.midY, dock: d)
        check(t3?.edge == .right, "map: dropping on the right edge moves the Dock to the right")
        let t4 = target(r.midX, s.top + 3, dock: d)
        check(t4?.edge == .top, "map: dropping on the top edge moves the Dock to the top")
        let t5 = target(r.minX + r.width * 0.15, r.maxY - 4, dock: d), t6 = target(r.minX + r.width * 0.85, r.maxY - 4, dock: d)
        check(t5?.align == .leading && t6?.align == .trailing, "map: where along an edge you drop decides left, centre or right")
        let t7 = target(r.midX, r.midY, dock: d)
        check(t7?.edge == .bottom && t7?.fromZone == false, "map: dropping in the middle of a display keeps the Dock's edge")
        check(target(-5000, -5000, dock: d) == nil, "map: dropping off every display gives no target")
        var f = d
        f.edge = .floating
        let t8 = target(r.midX, r.midY, dock: f)
        check(t8?.edge == .floating && t8?.floatPos.map { (0...1).contains($0.x) && (0...1).contains($0.y) } == true,
              "map: a floating Dock stays floating and gets a position inside the display")
    }
}
