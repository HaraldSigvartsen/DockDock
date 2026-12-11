# Dock geometry, layout and interaction audit (10 Dec 2026)

Scope: `DockController` (layout, hit areas, frame loop), `DockViews`, `DockEditor`, `DockMap`, `Models` layout fields,
`Intellihide`, the full-screen consumers (read only), the `Displays` helpers. Not covered here (other audits): right-click
menu placement, popovers and their dismissal, window clearance, Settings UI, widgets, persistence.

How it was checked: the layout moved out of `DockController.relayout` into the pure `DockLayout.plan` (panel frame,
icon size that fits, floating placement), and `SelfTestGeometry` runs it over seven made-up displays (1440×900, a notch
1728×1117, 1920×1080 up and to the right, 1280×800 at negative coordinates, 1024×600, a 1080×1920 portrait, a 3440×1440
ultrawide) × five edges × three alignments × 0…220 items × seven look variants (default, small, huge, zoom, wave ×6,
lift, no magnification): 1500+ layouts per run. For each it checks that the panel is on the display and below the menu
bar, that the resting bar and every magnified state of it (pointer swept across the bar) lie inside the panel, that
alignments hold, and that icons shrink only when needed. Everything else was checked by reading the code. **Nothing here
was looked at on screen** (no synthesised input, no live displays unplugged): see the hand-test list at the end.

## Found and fixed

| # | What | Where | Fix |
| --- | --- | --- | --- |
| 1 | A crowded bar ran off both ends: icons shrank to 20 pt at most, spacing never shrank, so past ~60 items the bar was wider than the display and clipped on both sides. | `DockController.relayout` fit loop | `DockLayout.fit`: bisects for the largest icon size that fits, scales spacing with it, floor 8 pt (100 items fit on a 1440 pt display at 11 pt). A bar that still can't fit starts at its end of the panel and is cut off at the far end (`baseStart` ≥ 0). |
| 2 | Room for the wave was a fixed guess (`(ratio-1)·size·2`); a wave of 4–6× or a big magnified size grew past the panel (the bar slid against the screen edge or lost an end). | same | estimate for the bisection, then a measured check (`maxGrowth`, pointer swept over the bar) that steps the size down if the real wave still doesn't fit; panel length is at least `maxGrowth + 32` plus the old slack. |
| 3 | Hover labels were cut off at the ends of the panel (first/last icon of an end-aligned or full-width dock; the 270 pt "Volume – click to mute, scroll to adjust" label anywhere). | `HoverLabel` | `LabelFit.shift` slides the label back inside the panel, labels are capped at 240 pt with an ellipsis. Tested exhaustively as a pure function. |
| 4 | The pointer pushed against the screen edge was not "on" the dock: the bar starts `distance` (6 pt) in. An auto-hidden dock that had just slid in hid again 0.35 s later while the pointer rested at the edge (and came back: a flicker loop), an overshot icon lost its magnification, and clicks at the edge went to the window beneath. | `step()` / `containsMouse` | `hitRect()` = bar plus the gap to the screen edge (edge docks only). |
| 5 | A dock on a display that is unplugged is hidden, which left the Mac with **no dock at all** if it was the only one. | `relayout` | `Displays.effectiveIndex`: if no other enabled dock is on a connected display, the first enabled dock falls back to the main display and goes home when its display returns. Others keep waiting (docks don't pile up). |
| 6 | No relayout when the room along the edge changed without a screen-parameter notification: menu bar auto-hide toggled or a full-screen Space switched (top and side docks), the macOS Dock resized, wake from sleep (displays settle late). | `step()`, observers | the frame loop compares `visibleFrame` with the last layout; wake and screens-wake lay out now and again 1.5 s later; the panel is ordered front again if a display change took it off. |
| 7 | Notch: with the menu bar auto-hidden, `visibleFrame` is the whole display, so a top or side dock reached up behind the notch. | `relayout`, `DockMap` | `Displays.usable` also respects `safeAreaInsets.top`. |
| 8 | "Display with the pointer" never moved an always-visible dock (it only hopped while hidden). | `step()` | follows the pointer after it has rested 0.25 s on another display (and not while hovering, dragging or a popover is open). |
| 9 | Icons added, removed or reordered jumped (the call-site `withAnimation` is lost because `relayout` runs on the next runloop turn). | `relayout` | entries/geometry are applied inside a spring when the ordered id list changed and the dock is showing (not with Reduce Motion). |
| 10 | Empty dock: a 14 pt bar nobody can hit or drop on; a dock with only the Trash pinned got a divider in front of the running apps. | `buildEntries` | an empty dock keeps the + button; no leading divider when nothing precedes the running apps. |
| 11 | Running apps were laid out in the order `NSWorkspace` lists them, which has no promised order. | `RunningApps.refresh` | sorted by launch date, then pid (new apps at the end, like macOS). |
| 12 | Esc during a drag out of the dock did not cancel: on release outside the dock the item was removed anyway. | `step()` | Esc seen during the drag (key state only, no permission) keeps the item. |
| 13 | ⌘-click and ⌥-click did nothing special. | `AppTile` | ⌘-click shows the app in Finder, ⌥-click switches to it and hides the app you were in (the macOS Dock's behaviour). Keyboard access is unchanged. |
| 14 | Reduce Motion and Reduce Transparency were ignored. | `DockMotion`, `ThemedBackground` | Reduce Motion: show/hide is a fade, no bounce, no gliding. Reduce Transparency: glass and Liquid Glass backgrounds get a plain surface (still tinted). |
| 15 | No VoiceOver information on dock items. | `DockAccess.swift` | apps and folders are buttons with a name, "running" and badge as value, a hint and a press action; widgets are groups named after the widget; the + button and the floating grip are labelled; dividers are hidden; the dock is a named container. |
| 16 | Horizontal scroll accumulated forever on mice without gesture phases (a few stray ticks added up to a profile switch). | `handleScroll` | counting restarts after a 0.5 s pause. |
| 18 | The profile strip of a side dock (INBOX bug, 8 profiles) was still a panel-wide capsule that overlapped the bar's top end and could not fit above or below a tall bar; with labels off the panel had no room for it at all. | `ProfileStrip`, `verticalStripSpot` | natural-width column of equal pills, placed above/below the bar when it fits, otherwise beside the bar past its icons' growth; labels-off side docks reserve room for it. Self-tested over 336 layouts; snapshot of a right dock with 8 profiles looks right (compact column beside the bar, inside the panel). |
| 17 | Magnified sizes snapped to half points on every display, which is off the pixel grid on a non-Retina one. | `computeLayout` | snaps to the display's backing scale (`DockGeometry.backingScale`). |

## Checked and found fine (by reading)

Alignment maths for all four edges (leading is top on vertical docks); floating placement clamps (bar fully on the
visible area, magnified room above); top dock below the menu bar; vertical docks with wide widgets (cross size capped
at 2× icons, widgets shrink to fit); zoom/lift/none effects keep the bar still (existing sweep tests); trigger zones for
bottom, left and right docks (the cursor clamps at the edge, the zone reaches one point past it); intellihide
coordinate flip (primary display height) and debounce; the dock follows `didChangeScreenParameters` and resets
`currentScreen`; profile strip on a right-hand dock with 8 profiles (stacked, capped to the panel, inside the panel in
the new geometry test; the earlier fix `1f56e7d` holds).

## Open (not fixed, with reasons)

1. **Top dock auto-hide with a visible menu bar**: the reveal zone is the strip just below the menu bar, so a fast
   flick up lands in the menu bar and skips it. Extending it into the menu bar would reveal the dock whenever you
   reach for a menu. Left alone (macOS has no top dock).
2. **Reveal zone** is the bar ± 20 pt along the edge, not the whole edge, so two docks on one edge don't fight; a hot
   corner under a leading or trailing dock fires both. The macOS Dock reveals along the whole edge; not changed.
3. **Stage Manager** strip: not measured whether `visibleFrame` excludes it; a left dock may sit over it.
4. **Dragging a running, unpinned app's icon** into the pinned part to keep it is not possible (use the menu or edit
   mode). Offering the bundle as a file drag risks Finder copying or moving the app.
5. **Drops**: a document dropped on a folder tile is ignored (macOS moves it in), documents and web URLs dropped on
   the bar are ignored, a drop always lands *before* the tile under the pointer (the Settings editor has before/after
   halves). Spring-loaded folders, click-and-hold for the menu, the remove "poof" and recents/minimised-window tiles
   are not implemented (see docs/VISION.md).
6. **Clicks in the strip above the bar** (label room, 30 pt) are caught by the panel while the pointer is inside the
   expanded hover area; outside it they pass through.
7. **The hovered label is chosen from the resting layout.** Near the ends of a magnified bar the icon under the pointer
   can be displaced by up to ~20 pt from its resting slot; the pointer still lies over the magnified icon, but the
   label belongs to the resting neighbour only at the very edge between two icons.
8. **Items gliding in/out** animate the bar's contents but the panel window itself resizes instantly, so the bar's
   outer edge snaps for the first frame when many items change at once. Not verified by eye.
9. **Settings replica** (`DockEditor`) draws left/right docks as bottom docks and fits icons with its own copy of the
   shrink rule (it scales spacing like `DockLayout` now does, but not the 8 pt floor).
10. Dragging an item out of a dock offers its id as plain text; dropping it on the Desktop or a text field may leave a
    clipping or text there (not tested).

## Hand-test list (for Harald)

1. **Right dock, 8 profiles**: Settings → Dock: right edge, Settings → General: show profile buttons; hover the dock.
   The profile pills must stack inside the dock's area, nothing half off-screen.
2. **Many items**: add ~100 apps/folders to one profile: the icons shrink (and the gaps with them) and the whole bar is
   visible, also while sweeping the pointer along it; try it on a left dock too. Past ~130 items the bar is cut off at
   its far end by design.
3. **Labels at the ends**: bottom dock aligned Left or Right: hover the first and last icon, and the widest widget
   (Volume, Next Meeting): the label stays on screen.
4. **Screen edge**: set a dock to auto-hide, push the pointer to the very bottom edge and hold it there: the dock
   stays. Overshoot an icon to the screen edge: it keeps its magnification and a click still hits the icon's row.
5. **Displays**: unplug the external display that holds a dock (and the other way round: the dock on the built-in
   one): a dock must appear on the main display only when no other dock is left, and go home on replug. Sleep and wake,
   change the resolution, rearrange displays in System Settings, turn on mirroring: no dock off-screen or stuck hidden.
6. **Menu bar auto-hide** (System Settings → Control Center) with a top or side dock: the dock moves with it (also in a
   full-screen Space). On a notch Mac with the menu bar hidden a top dock stays out from behind the notch.
7. **Pointer-following dock**: set "Display with the pointer", Always visible: park the pointer on the other display for
   a moment: the dock follows.
8. **Gliding**: drag an icon within the dock, remove one, quit a running app, launch one: icons slide instead of
   jumping. Turn on Reduce Motion: no sliding, show/hide is a fade, no bounce.
9. **Reduce Transparency** (System Settings → Accessibility → Display): a glass or Liquid Glass dock becomes a plain
   panel. **VoiceOver** (⌘F5): arrow through the dock: each icon reads its name, "running", badge, and presses.
10. **⌘-click** an icon: Finder opens on the app. **⌥-click**: you switch to the app and the one you were in hides.
11. **Esc while dragging** an icon out of the dock: the icon stays. Letting go outside the dock without Esc removes it.
12. **Empty dock** (remove everything, running apps off): a + button remains; click it, drop an app on it.
13. **Zoom and Lift effects, wave width 5, magnified size 160** with the smallest icon size: the magnified bar never
    pushes against the screen edge.
14. Non-Retina display: magnified icons look crisp (no half-pixel blur).
