import Foundation

/// Which Settings page each stored setting lives on ("one setting, one home"). The self-test checks that every
/// setting a dock or the app stores is listed exactly once, so a redesign can regroup or fold rows away but never
/// lose one, and a new setting can't be added without a home. Keys are the property names of `DockConfig` and
/// `DockSettings`; update this table together with the page.
enum SettingsCatalog {
    static let keys: [SettingsPage: [String]] = [
        .docks: ["name", "enabled"],
        .content: ["allowProfileSwitch", "showRunning"],
        .layout: ["screenMode", "screenID", "edge", "align", "distance", "floatPositions",
                  "iconSize", "spacing", "widgetSpacing", "magnifiedSize", "showLabels", "showAddButton",
                  "hoverEffect", "magnification", "waveWidth", "hoverSpeed", "bounceOnLaunch",
                  "visibility", "keepWindowsClear", "showDelay", "hideDelay", "triggerSize", "showEdgeHint",
                  "showAnimation", "showAnimationSpeed"],
        .theme: ["theme", "indicatorStyle", "customThemes"],
        .general: ["clickActiveToHide", "dragOutToRemove", "showProfileSwitcher", "scrollToSwitchProfile",
                   "replaceSystemDock", "showMenuBarIcon", "showBadges", "peekOnBadge", "showDocksInFullScreen", "windowPreviews",
                   "windowPreviewDelay", "windowLayout", "modifierClicks", "hideFromScreenSharing", "allowURLCommands", "appMenu"],
        .shortcuts: ["hotkeysEnabled", "keyboardAccess", "keyboardShortcut"],
        .about: [],
    ]

    /// Stored properties that no page edits directly: ids, values derived from another setting, migration counters.
    static let notEdited: Set<String> = ["id", "profileID", "screenName", "uiRevision"]
}
