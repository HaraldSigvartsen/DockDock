import AppKit

/// Self-test checks for the profile strip on vertical docks (a dock of widgets on the right edge ran half off-screen
/// with 8 profiles, because the strip was one long row wider than the narrow panel).
enum SelfTestProfileStrip {
    static func run(_ check: (Bool, String) -> Void) {
        for n in [2, 8, 20] {
            let len = DockGeometry.stripLength(profiles: n, vertical: true, panelLength: 600)
            check(len <= 600 - 12 && len >= 30, "profile strip: \(n) profiles stacked fit inside a 600 pt tall panel (\(Int(len)) pt)")
        }
        check(DockGeometry.stripLength(profiles: 8, vertical: true, panelLength: 600) > DockGeometry.stripLength(profiles: 2, vertical: true, panelLength: 600),
              "profile strip: more profiles in a vertical dock make a longer strip")
        check(DockGeometry.stripLength(profiles: 8, vertical: false, panelLength: 600) == 30,
              "profile strip: a horizontal dock keeps its one-row height")
        var g = DockGeometry()
        g.vertical = true; g.panelSize = CGSize(width: 110, height: 500); g.distance = 6; g.profileCount = 8
        check((g.stripMaxWidth ?? .infinity) <= g.panelSize.width - g.distance, "profile strip: vertical strip is never wider than the panel")
        g.vertical = false
        check(g.stripMaxWidth == nil, "profile strip: horizontal strip keeps its natural width")
    }
}
