import SwiftUI

/// Self-test checks for the pinned live preview and the calmer Settings controls.
enum SelfTestSettingsPolish {
    static func run(_ check: (Bool, String) -> Void) {
        let w: [CGFloat] = [50, 50, 20, 50]
        // Slots start at 100 and run 50, 50, 20, 50 with 6 between them: borders at 153, 209, 235.
        check(PreviewLogic.slotIndex(widths: w, spacing: 6, start: 100, at: 90) == 0, "preview drag: left of the bar is the first slot")
        check(PreviewLogic.slotIndex(widths: w, spacing: 6, start: 100, at: 152) == 0
              && PreviewLogic.slotIndex(widths: w, spacing: 6, start: 100, at: 154) == 1, "preview drag: the slot border is halfway across the gap")
        check(PreviewLogic.slotIndex(widths: w, spacing: 6, start: 100, at: 220) == 2, "preview drag: a narrow item (a separator) has its own slot")
        check(PreviewLogic.slotIndex(widths: w, spacing: 6, start: 100, at: 900) == 3, "preview drag: right of the bar is the last slot")
        check(PreviewLogic.slotIndex(widths: [], spacing: 6, start: 0, at: 5) == 0, "preview drag: an empty bar has slot 0")

        check([0, 1, 2, 3].map { PreviewLogic.shift($0, from: 0, to: 2) } == [0, -1, -1, 0],
              "preview drag: dragging forward moves the items in between back")
        check([0, 1, 2, 3].map { PreviewLogic.shift($0, from: 3, to: 1) } == [0, 1, 1, 0],
              "preview drag: dragging back moves the items in between forward")
        check((0..<4).allSatisfy { PreviewLogic.shift($0, from: 2, to: 2) == 0 }, "preview drag: dropping where it started moves nothing")
        check(PreviewLogic.nearest(2, in: [0, 1, 3]) != nil && PreviewLogic.nearest(1, in: [0, 4]) == 0
              && PreviewLogic.nearest(0, in: []) == nil, "preview drag: a drop on a gap lands on the nearest item")

        check(!PreviewLogic.headerDivider(scrollOffset: 0) && !PreviewLogic.headerDivider(scrollOffset: -0.5)
              && PreviewLogic.headerDivider(scrollOffset: -12), "the pinned header shows its divider only once the page has scrolled under it")
        check(SettingsPage.allCases.filter(PreviewLogic.hasPreview) == [.layout, .theme], "the pinned preview is on the Layout and Theme pages")
        check(DockLivePreview.height <= 120, "the pinned preview is at most 120 pt tall (\(DockLivePreview.height))")
        check(PreviewPrefs.shared.pinned, "the preview is pinned by default")

        let snapped = SliderRow.snapped(5.04, range: 0...20, step: 0.1)
        check(abs(snapped - 5.0) < 1e-9 && SliderRow.snapped(99, range: 0...20, step: 1) == 20
              && SliderRow.snapped(-3, range: 0...20, step: 1) == 0 && SliderRow.snapped(1.5, range: 0...2, step: 0) == 1.5,
              "sliders round to their step without drawing a tick per step")

        let presets = PresetSwatches.options.map(\.preset)
        check(presets.count == 3 + 1 && Set(presets).count == presets.count && presets.allSatisfy { $0.values != nil },
              "the size presets are distinct, each with real values")
        var d = DockConfig()
        for p in presets {
            d.apply(p)
            check(DockSizePreset.matching(d) == p, "applying the \(p.title) preset is recognised as that preset")
        }
        d.iconSize += 1
        check(DockSizePreset.matching(d) == .custom, "changing a slider after a preset reads as Custom")
    }
}
