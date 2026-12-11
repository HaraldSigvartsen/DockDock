# Right-click menu placement (audit)

Report (Harald, Dec 10): the right-click menu of a dock icon first sat about 46 pt too high above the dock, then
(after `DockMenuPlacement.visibleSize` and `DockMenuPlacement.settle`) it overlapped the icons: its bottom edge was
40-80 pt below the top of the icons. The installed app logged `delta 0.000000,-40.000000`.

## Cause (measured, not guessed)

`DockDock --menu-probe` (Sources/MenuProbe.swift) builds a real dock panel on the main screen, runs the real
`DockController.showContextMenu` path, samples the menu's windows every 2 ms, lists `NSApp.windows` and CGWindowList,
and takes a `screencapture -R` of the strip. Findings on macOS 27.2.1 (the same on 26):

1. A pop-up menu consists of **two windows**: `NSPopupMenuWindow` (the menu, frame = visible rect) and
   `_NSGlassEffectWindow` (the backdrop, 75 pt bigger on every side; its content view is the visible menu rect).
   Moving the popup window **moves the glass window with it**.
2. `popUp(positioning: nil, at: p, in: nil)` puts the menu's **top edge 5 pt above `p.y`** (x is exact), for every menu
   height, item count, edge and screen position (sweep over plain, window-list, recents, alternates, 30/60-item
   menus: `top = p.y + 5` each time; a menu that doesn't fit below the point is shrunk to the screen and scrolls).
   So the old placement was 5 pt too high on bottom/floating docks and 5 pt too low (gap 1 instead of 6) on a top dock.
3. `NSMenu.size` counts Option-key alternates that are not drawn (141 vs 117 for Options/Close/Hide/Hide Others/Quit);
   `visibleSize` already handles that and is exact (window heights equal it for every menu in the sweep).
4. **`settle` moved both windows by the full delta.** The popup moved by `d`, the glass followed by `d`, and then
   `settle` moved the glass by `d` again: the visible menu (the glass content) ended up `2d` away from the target
   while the popup window, which is what `settle` measures, looked right by itself. Evidence: popup 81 -> 76 (-5),
   glass 6 -> -4 (-10). With the `-40` the installed app logged, that is 40 pt (popup) to 80 pt (what you see) down
   into the icons, matching "40-80 pt".
5. The raw error *before* `settle` was +5 in every probe run, not +40; I could not reproduce the 40 pt the installed
   app saw (the 46 pt of the first report fits Option alternates counted into the estimate, 24 pt each, plus the 5).
   Whatever the reason in the live session (a size estimate that is off, a menu macOS shrank, a stale fading menu
   picked up as "the" menu), the correction now handles it, because it moves by what is really left and measures
   only the menu that just opened (see below).

## Fix (Sources/DockMenus.swift, DockController.showContextMenu)

- `origin` still means "where the visible menu's top-left should be" (pure maths, unchanged tests);
  `popUpPoint(forTopLeft:)` converts it for AppKit (`y - popUpRise`, 5 pt).
- `settle` stays as a safety net: when the new menu window's frame differs from `wantedFrame` (computed from the
  size the window really has) by more than 1.5 pt (and less than 400), the **popup window is moved once**, then the
  glass window is moved only by what its own following left over (so it can never be doubled again).
  Menus that were already on screen (fading out) are ignored by window number, so a quick second right-click can't be
  corrected against the old menu's frame.
- The "menu" log line now has public values: edge, anchor, bounds, estimated size, top-left asked, frame that
  appeared, frame wanted, and `ok` or `moved by dx,dy`.
- Pure self-test `SelfTestMenuPlacement`: all edges x 3 screens (also one left of the main screen, with negative
  origin, and a shorter one) x 4 menu sizes x room/corner anchors: inside the screen, 6 pt gap on the side away from
  the screen edge, centred, never over the item, and the model "popUp puts the top 5 pt above the point" lands on the
  wanted rect. Plus the correction function and a menu taller than the screen.

## Evidence (screenshots, `screencapture -R`, main display 1728 x 1117 pt)

| run | bottom dock: gap menu to bar | note |
| --- | --- | --- |
| before (settle on) | about 1 pt, menu glass at y 71..188 against bar top 70 | popup frame said 76, glass was 5 pt lower (double move) |
| raw AppKit, no settle | 11 pt | +5 rise |
| now | 6.0 pt, visible rect = popup frame = wanted rect | screenshot: small, even gap above the bar |
| now, top edge | 6.0 pt below the bar | |
| now, left/right | 6.2 pt (anchor x is fractional) | |
| after the rebase (Move & Resize and every optional item on, Option alternates in the menu), 5 edges | 6.0 pt on all five, log `ok` (no correction needed) | the estimate plus the 5 pt rise is exact |
| bias +/-40 pt injected into the point | corrected to 6.0 pt, log `moved by 0.0,-40.0` | proves the safety net, one move |

Limits: the menu is placed correctly, not resized; a menu taller than the free space (many windows plus recents)
overlaps the dock because macOS lets it use the whole screen. The probe cannot press Option, so alternates are only
covered by the estimate (`visibleSize`, self-tested) and the sweep.

## How to verify by hand

1. Build and run the installed app as usual; right-click an app with running windows (Spotify, Chrome) on a bottom
   dock: the menu's bottom edge should sit a thin, even gap (6 pt) above the bar, not touching and not floating.
2. Repeat with Option held while the menu is open (Hide -> Hide Others, Quit -> Force Quit): the gap must not change.
3. Repeat on a top dock (menu below the bar), a left and a right dock (menu beside the item, vertically centred),
   a floating dock, and on a second display. Hover/magnified icon: the menu still sits at the resting bar.
4. `log show --last 5m --info --predicate 'subsystem == "app.dockdock.mac" AND category == "menu"'`: each right-click
   writes one line; `ok` is the normal case; `moved by` means the safety net had to act (please send that line).
5. Probe (needs a screen and Screen Recording for the terminal): `DOCKDOCK_SUPPORT_DIR=$(mktemp -d)
   build/DockDock.app/Contents/MacOS/DockDock --menu-probe /tmp/probe [--edge top] [--no-settle] [--bias 40]
   [--allitems] [--sweep]`; it prints every window frame and writes `<edge>.png`. It shows the dock on screen for about
   10 seconds per edge and posts no input events.
