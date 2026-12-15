# Settings polish

Feedback: the Settings window "looks like AI slop", wants more simple customising, and the dock view should stay put
while scrolling the Layout page. Screenshots (windows captured with `--snapshot-settings`, screen locked, so switches
are drawn grey): `img/settings-before-layout.png`, `img/settings-after-layout.png`, `img/settings-after-theme.png`.

## What changed

Look (SettingsKit.swift, SettingsView.swift)
- Section titles are plain 13 pt semibold, not 10 pt tracked capitals. One card per section (fill only, no outline,
  radius 10), rows separated by hairlines, 16 pt side padding, 8-pt rhythm.
- No (i) on rows. A row's `info` is its tooltip; the card collects all of them behind one **?** next to the title
  (a preference key, so new rows join automatically).
- Sliders are continuous and round to their step in the binding. A stepped SwiftUI slider draws one dotted tick per
  step on macOS: that was the "tick decoration".
- "Advanced" folds are gone from the Layout page (Spacing, Wave width, Animation speed, delays, Show and hide are rows
  that show when they apply). `AdvancedGroup` stays for one rare case (item saturation/brightness in the Content
  inspector) and reads "Show more".
- Native controls: the five-edge picker drawing is a segmented Edge picker; the size chips are swatches that render
  the actual dock (Compact, Comfortable, Spacious, Huge, with "Custom" shown when sliders don't match); the app menu
  chips are checkboxes. Flat sidebar icons and Dock chips (no gradients), no rounded display font, Page titles 22 pt.
- Removed: `EdgePicker`, `SizeChips`, `Field`, the chip-style `ToggleGrid`, the Theme page's second hero preview.

Sticky live preview (SettingsPreview.swift)
- `DockLivePreview` (moved out of SettingsView.swift) is 112 pt tall, uses the real `buildEntries`/`computeLayout`, shows
  vertical bars for Left/Right, the dock's theme, labels and running dots.
- Pinned under the page title on Layout and Theme (header gets a divider and shadow only after the page scrolled under it).
  Pin button in its corner; unpinned, it scrolls with the page. Stored in UserDefaults (`settingsPreviewPinned`).
- Magnifies under the real pointer; after a setting that changes the effect is touched it plays a 2.4 s sweep and is
  then still (no frame loop at rest; paused in an inactive window and with Reduce Motion).
- Drag an icon to reorder (neighbours step aside, drop uses `Store.move`), click to select; an inspector line shows
  label, tint and remove. Click the backdrop to deselect.
- Only one dock: the dock picker chips are hidden on Layout and Theme.

Self-tests: `SelfTestSettingsPolish.swift` (slot maths, neighbour shifts, divider threshold, preview height <= 120,
pinned default, slider snapping, preset round trips).

## aislop

`npx aislop@latest scan` (0.24.2) reports: "This repository is Swift (103 files), which aislop does not analyze. No
score". No findings, nothing to fix with it. Done by hand instead in the Settings files: removed dead views and
helpers (listed above), no duplicated modifier stacks (one Card, one Row, one RowSeparator), comments that remain say
why. Nothing was published and no hook installed.

## Not done, and why

- Per-item size multiplier and per-item "show label" in the inspector: need DockLayout/DockViews changes (another
  agent's area) and a model field. The inspector offers label, tint and remove, which already work in the real dock.
- A Padding slider: padding is derived from icon size in `DockLayout`; there is no setting to bind.
- Not verified by eye with a real mouse: drag, click and hover on the preview, the scroll shadow, the active-window look of
  switches. Layout was checked in snapshots (horizontal and left edge); logic is covered by self-tests.
