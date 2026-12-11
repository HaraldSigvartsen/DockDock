# Audit: windows ending up behind the dock

Bug (reported more than once): with a dock always visible and "Keep windows clear of the Dock" on, windows still
end up behind/under the dock instead of above it. Code: `Sources/WindowClearance.swift` (service and rect math),
`DockController.clearanceZone` (the reserved strip), `Sources/SelfTestClearance.swift` (tests).

History: 2.1 added the feature (`b38d2f6`), 2.3 changed only the trust polling (`247d273`). Neither changed what
counts as "a window that must be moved", so earlier "fixes" never touched the real holes below.

## Root causes, ranked

1. **Only windows pressed against the screen edge were corrected.** `adjusted()` demanded that the window's bottom
   was within 6 pt of the visible frame's bottom, and left everything else alone on purpose ("dragged behind the
   Dock keeps its place, as with the macOS Dock"). A window placed at y = 40, restored at login with a saved frame
   that doesn't touch the edge, cascaded by the app, or dragged down simply stayed under the 87 pt bar. This is the
   common case; apps place windows inside `visibleFrame`, which does not know about DockDock. *Fixed:* every
   ordinary window that overlaps the strip is corrected (see "Rule").
2. **Only the frontmost app was observed, and only on its application element.** One `AXObserver` was swapped on
   every activation. Windows of other apps (opened by a script, `open`, a background app, a tiling tool acting on
   several apps) were never seen, and window moved/resized events are not reliably delivered to the application
   element by every app (they are per window notifications). *Fixed:* one observer per running regular app, each
   window also registered for moved/resized/deminiaturized, observers added on launch and dropped on quit, with
   retries (1, 3, 8 s) when a freshly launched app refuses.
3. **The display's usable area was a stale snapshot.** The zone carried `visibleFrame` from the last dock layout,
   and the "touches the edge" test compared against it. The macOS Dock (or the menu bar) appearing, hiding or
   shrinking changes `visibleFrame` without a layout of ours, so maximised windows (which sit at the *current*
   visibleFrame) no longer matched and were skipped. *Fixed:* every batch reads the live `visibleFrame` of the
   zone's display; full-screen displays are filtered at the same moment.
4. **Windows that wouldn't resize were skipped, and there was no read-back.** Fixed-size windows (System Settings,
   Calculator), windows with a minimum size and character-grid apps (Terminal, iTerm) answered `setSize` with a
   different size and stayed under the dock; non-resizable windows were not touched at all. *Fixed:* such windows
   are moved (not resized); after every change the frame is read back and checked again 0.45 s later; an app that
   returns a bigger size is switched to move-only for that window.
5. **Events missed or too early.** Nothing looked again after: a Space switch (windows of other Spaces are not in
   the AX window list), launch of an app (windows are restored seconds later), unhide, wake, a display change,
   or a window created and then placed a moment later. The tug-of-war guard (2 changes per 3 s, no retry) could
   also leave a window wrong for good. *Fixed:* re-checks at launch (0.8/2.5/6 s), activation (0.05/0.7 s),
   unhide, window created (0.7/2 s), Space change, wake, display change; mouse up anywhere (0.35 s later, frontmost
   app) as a safety net for apps that don't announce zoom or tiling; guard raised to 4 changes per 8 s.
6. **Over-strict window filter.** Only `AXStandardWindow` was handled; toolkits reporting no subrole or
   `AXUnknown` were ignored, and dialogs were ignored. *Fixed:* no subrole / unknown = standard, `AXDialog` = move
   only, palettes (`AXFloatingWindow`), sheets and system dialogs stay ignored.
7. **AX work on the main thread** with 0.3 s timeouts: a sweep across many apps could stall the docks. Not a cause
   of the bug, but it made "sweep everything" too expensive to do often. *Fixed:* all Accessibility calls run on a
   utility queue.

**Follow-up (window managers):** windows placed by Loop, Rectangle and macOS tiling are covered in
`docs/audit/wm-compat.md` (waiting for a move to finish, padded tiles, hidden menu bar, busy apps, the extended report).

## Rule (pure model, `WindowClearanceMath.decide`)

For every dock zone (edge + boundary = bar edge + 6 pt gap) whose display holds the window's midpoint:
- A window covering the whole display (borderless full screen) is left alone.
- Not overlapping the strip: nothing.
- Snapped or filled to the usable edge (within 12 pt) and still at least 160 pt long after trimming: **trimmed**,
  its near edge pulled to the boundary, the far edge kept (tiles keep fitting side by side).
- Otherwise, if it fits above the dock: **moved** (size kept).
- Otherwise (taller than the room): trimmed to fill the room.
- Can't be resized and doesn't fit: lifted as far as the top of the usable area allows ("moved partly"), or left if
  already there. Less than 160 pt of room above the dock: left alone.
Works for bottom, top, left and right; several docks apply one after another; the whole edge is reserved, not
only the stretch the bar covers (like the macOS Dock), so centred, short or end-aligned docks behave the same.

Decisions made:
- **Dragging:** nothing is touched while a mouse button is down (the flush waits). When the button comes up the
  window is put back above the dock. So you can't park a window behind an always-visible dock while the setting is
  on; turn **Keep windows above the Dock** (Settings, Layout page; "below"/"beside" on other edges) off per dock for that.
- **Moved by the user after a clearance move:** corrected again at mouse-up. The tug-of-war guard (4 changes per
  window per 8 s) only stops apps that fight back; a person dragging is never refused for more than 8 s.
- Magnification, hover labels, the profile strip and tooltips are overlays, as with the macOS Dock; only the
  resting bar plus a 6 pt gap is reserved. The strip is the same for every alignment (tested).
- Per-app exclusions: not built (roadmap item stays).

## Situations checked against the code

| Situation | Result |
|---|---|
| New window / app launched later | observer per app (also launched later), window-created event, rechecks at 0.7/2 s and at launch 0.8/2.5/6 s |
| Windows restored at login | sweep at start and rechecks after each app launch; start is 0.6 s after zones are known |
| Green button, title-bar double-click, Option-zoom | AX events plus mouse-up check; trimmed (snapped to the live visibleFrame edge) |
| macOS tiling, Rectangle/Magnet/Moom | they size to `visibleFrame` = full edge when the system Dock is out of the way; AX events (all apps, per window) and then a trim |
| Full-height halves | trimmed, other tile untouched |
| Several displays, vertical arrangement, different scales | midpoint test on the display; AX uses points; the conversion is checked on every connected display with a real probe window |
| Dock left, right, top | same rule per edge (tested exhaustively) |
| Dock alignment / short dock | whole edge reserved, identical for every alignment (tested on the real controller) |
| Auto-hide / Intellihide | no zone (by design); switching to Always visible triggers a sweep |
| Dock hidden by the hotkey while set to Always | zone stays (config-driven), windows stay clear of where it comes back |
| Dock size changes (icon size, items added, adapt-size shrink) | relayout updates the zone, a sweep follows |
| Windows in other Spaces | not listable over AX; checked when the Space comes forward (Space change sweep, app activation) |
| Non-resizable, min size, grid apps, Electron re-layout | move instead of resize; read-back; 4 changes per 8 s then a logged give-up |
| Sheets, palettes, full-screen windows, minimised | ignored (logged at debug) |
| Menu bar / notch | usable area comes from the live `visibleFrame`, the top of a zone's far side is `visible.maxY` |
| System Dock shrunk to a sliver (SystemDock.swift) | with Replace the macOS Dock the system Dock is autohidden with a 1000 s delay, tiny, so `visibleFrame` is the whole screen and apps and tiling tools think the bottom edge is free. That is exactly why DockDock has to move windows itself. In Mission Control the sliver (about 8 pt) may show: the snapped test tolerance is 12 pt so a snapped window is still trimmed, not moved |
| Apps that are not "regular" (accessory/agent apps with windows) | not observed; reported by the report as missing |
| Accessibility off | nothing happens, Settings shows "Needs Accessibility" |

## Not covered / limits (reasoned, not fixable here)

- Stage Manager windows are managed by the system and may move back.
- Windows in another Space can't be corrected until that Space is shown.
- Apps that ignore AX entirely (some games, some Java/Qt) can't be moved.
- `AXEnhancedUserInterface` / `AXManualAccessibility` are not set on other apps (it changes their animation and
  accessibility behaviour); window attributes work without it in every app tried by others in this class of tool.

## Diagnostics

Every decision is logged, category `clearance`, subsystem `app.dockdock.mac`, strings public (no `<private>`):

    /usr/bin/log show --last 10m --info --debug --predicate 'subsystem == "app.dockdock.mac" AND category == "clearance"'

and live: `/usr/bin/log stream --info --debug --predicate 'subsystem == "app.dockdock.mac" AND category == "clearance"'`.
Lines look like `Safari window #3fa (0,12 1100x800) -> (0,87 1100x800): moved (window event); ok`, or
`... overlaps the dock but is left alone: <reason>`. Window titles are never logged.
**Menu bar icon, hold ⌥: Copy Window Clearance Report** puts displays, zones, every window with what would happen to
it, and the last 80 decisions on the clipboard (reads only, moves nothing).

## Verified vs reasoned

Verified (self-test, `Tools/selftest.sh`): the rect rule over about 375,000 cases (4 displays incl. negative
coordinates and a second display with a macOS Dock, 4 edges, 3 dock sizes, floating/snapped/tall/hanging windows,
resizable and not): nothing left under the dock, along-axis unchanged, never grown, idempotent; two docks; the reserved
strip equals the real bar for 144 edge x alignment x hover effect x icon size combinations on the real
controller; AX-style top-left frames convert to AppKit frames on every connected display (a probe window of our own
read back from the window list).

Reasoned only (the live Accessibility service never runs in tests because it would move real windows; a scratch
process can't be given Accessibility without touching permissions): observer coverage, per-window notifications,
read-back behaviour of individual apps, timing of the rechecks.

## Hand-test checklist

1. Settings: a dock Always visible at the bottom, Keep windows above the Dock on, Accessibility granted.
2. Open a new Finder window, Safari, Terminal, System Settings: none rests under the dock.
3. Drag a window half under the dock and let go: it jumps up above it.
4. Green button / double-click title bar / Rectangle or macOS tiling halves and quarters: bottom edge ends above
   the dock, side-by-side tiles stay aligned.
5. Quit and relaunch an app that restores windows; log out/in; switch Spaces; unplug/plug a display; wake the Mac.
6. Left and right docks; a dock with Alignment leading/trailing.
7. If one still ends up under the dock: hold ⌥ in the menu bar icon menu, choose Copy Window Clearance Report, run
   the `log show` command above right after, and send both.
