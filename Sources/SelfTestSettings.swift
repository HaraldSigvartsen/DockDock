import AppKit
import SwiftUI

/// Self-test checks for the Settings redesign: every setting still has exactly one page, the pages keep their rhythm
/// (few words, short second lines) and the widget strip and gallery lay out as designed.
enum SelfTestSettings {
    static func run(_ check: (Bool, String) -> Void) {
        homes(check)
        words(check)
        widgets(check)
        MainActor.assumeIsolated { disclosure(check) }
        SelfTestSettingsQA.run(check)
        SelfTestSettingsPolish.run(check)
    }

    private static func labels(_ value: Any) -> [String] { Mirror(reflecting: value).children.compactMap(\.label) }

    private static func homes(_ check: (Bool, String) -> Void) {
        let all = SettingsCatalog.keys.values.flatMap { $0 }
        let dupes = Dictionary(grouping: all, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        check(dupes.isEmpty, "every setting is listed on exactly one Settings page \(dupes)")
        // The pages as they were before the redesign (the keys each one listed): none may lose a setting.
        let before: [SettingsPage: [String]] = [
            .docks: ["name", "enabled"],
            .content: ["allowProfileSwitch", "showRunning"],
            .layout: ["screenMode", "screenID", "edge", "align", "distance", "floatPositions", "iconSize", "spacing", "magnifiedSize",
                      "showLabels", "showAddButton", "hoverEffect", "magnification", "waveWidth", "hoverSpeed", "bounceOnLaunch",
                      "visibility", "keepWindowsClear", "showDelay", "hideDelay", "triggerSize", "showEdgeHint", "showAnimation",
                      "showAnimationSpeed"],
            .theme: ["theme", "indicatorStyle", "customThemes"],
            .general: ["clickActiveToHide", "dragOutToRemove", "showProfileSwitcher", "scrollToSwitchProfile", "replaceSystemDock",
                       "showMenuBarIcon", "showBadges", "peekOnBadge", "windowPreviews", "windowPreviewDelay", "appMenu"],
            .shortcuts: ["hotkeysEnabled", "keyboardAccess", "keyboardShortcut"],
        ]
        for (page, keys) in before {
            let now = Set(SettingsCatalog.keys[page] ?? [])
            check(Set(keys).isSubset(of: now), "the \(page.title) page still lists every setting it did \(Set(keys).subtracting(now).sorted())")
        }
        let stored = Set(labels(DockConfig()) + labels(DockSettings()))
        let homed = Set(all).union(SettingsCatalog.notEdited)
        check(stored.subtracting(homed).isEmpty, "every stored setting has a Settings page \(stored.subtracting(homed).sorted())")
        check(Set(all).subtracting(stored).isEmpty, "the Settings catalog lists no setting that doesn't exist \(Set(all).subtracting(stored).sorted())")
    }

    private static func wordCount(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }

    private static func words(_ check: (Bool, String) -> Void) {
        let rows = SetupChecklist.rows(SetupState(accessibility: false, notifications: .notDetermined, login: false, hideDock: false))
        let long = rows.filter { wordCount($0.detail) > 6 }.map(\.title)
        check(long.isEmpty, "Get set up rows have a second line of at most 6 words \(long)")
        check(SettingsPage.allCases.map(\.title).allSatisfy { wordCount($0) <= 2 }, "Settings page titles are one or two words")
        check(AppMenuItem.allCases.count == 9, "the app context menu still has its nine items (shown as a grid of chips)")
    }

    private static func widgets(_ check: (Bool, String) -> Void) {
        let c900 = GalleryLayout.columns(windowWidth: 900), c1000 = GalleryLayout.columns(windowWidth: 1000)
        check(c900 >= 3, "the widget gallery shows at least 3 columns at 900 pt (\(c900))")
        check(c1000 >= 4, "the widget gallery shows 4 columns at its default 1000 pt width (\(c1000))")
        check(GalleryLayout.columns(windowWidth: GalleryLayout.minWindowWidth) >= 3, "the gallery's smallest window still has 3 columns")
        check(WidgetKind.allCases.allSatisfy { !WidgetGalleryCatalog.blurb($0).isEmpty }, "every widget has a blurb for the tooltip and the detail pane")
        let cats = DEModel.categories
        check(cats.allSatisfy { c in WidgetKind.allCases.contains { $0.category == c } }, "every category in the Add to Dock strip has widgets")
        check(WidgetStrip.shownCategory("nonsense") == cats.first && WidgetStrip.shownCategory(cats.last ?? "") == cats.last,
              "the strip falls back to the first category when the chosen one is gone")
        check(WidgetStrip.rows(for: 3) == 1 && WidgetStrip.rows(for: 17) == 2, "the strip uses one row for a short category and two for a long one")
    }

    @MainActor private static func disclosure(_ check: (Bool, String) -> Void) {
        let d = SettingsDisclosure.shared
        let was = d.open
        defer { d.open = was }
        d.open = []
        d.toggle("test.group")
        let opened = d.open.contains("test.group")
        d.toggle("test.group")
        check(opened && !d.open.contains("test.group"), "an Advanced group opens and closes")
    }
}
