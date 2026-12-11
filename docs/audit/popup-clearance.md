# Audit: Outlook's reminder popup sits partly behind the dock

Report (colleague of the owner, DockDock 3.0, Accessibility granted, "Keep windows clear of the Dock" on, Norwegian macOS):
"Outlook popup legger seg bak og ikke over docken". Outlook's reminder window (titled "1 påminnelse" / "N reminders", buttons
Utsett / Lukk) opens at the bottom right of the screen. Screenshot: MacBook, dock bottom centre; the popup's lower-left corner
overlaps the dock's right end by about 30 pt and its bottom edge is on the screen's bottom edge. DockDock's panel is drawn
above it. Rules and history of the feature: `docs/audit/clearance.md`, `docs/audit/wm-compat.md`. Code:
`Sources/WindowClearance.swift`, `Sources/WindowSettle.swift`, tests `Sources/SelfTestPopupClearance.swift`.

## Cause

1. **The service skipped this class of window by subrole (read from the code; best-supported cause).** 3.0's
   `WindowClearanceMath.kind(subrole:)` handled only `AXStandardWindow`, no subrole, `AXUnknown` (corrected) and `AXDialog`
   (moved). `AXFloatingWindow` (every NSPanel utility/floating window), `AXSystemDialog` and `AXSystemFloatingWindow` were
   `.skip`: "palettes, sheets and system dialogs stay ignored". A reminder pop-up is exactly that: a small, non-resizable,
   floating panel that is not the focused window of a frontmost app. It never got a look at all, whatever it overlapped.
   (The exact subrole Outlook reports was not checked on a real Mac; with `AXDialog` the 3.0 code would have moved it, so
   the report implies one of the skipped ones, or one of the next two holes.)
2. **Only apps with a Dock icon were watched.** Observers, sweeps and the window-list safety net all required
   `activationPolicy == .regular`. A pop-up shown by a helper agent without a Dock icon (accessory policy) was invisible
   to all of them.
3. **The window-list safety net only looked at level 0.** The once-a-second list scan (the net for apps that post no events)
   used `layer == 0`; floating panels are at level 3, modal panels at 8, so a popup shown by an already-running app (shown,
   not created) was never reported.
4. **Too few rechecks after creation.** A new window was looked at 0.7 and 2 s later only; an app that places the window
   again once its content is laid out (a reminder grows to fit its rows) could end up behind the dock after the last look.
5. **App-level events looked at the wrong window.** An event on the application element (focus, activation) checked only the
   focused window; a reminder popup is usually not focused.
6. **Not a cause: window level.** DockDock's panel uses the macOS Dock's own level (20, `CGWindowLevelForKey(.dockWindow)`),
   above normal (0), floating (3) and modal (8) windows, like the macOS Dock, and below menus, status items, Notification
   Center banners and alerts (24 and up). That is right and stays; lowering it would put the dock under every floating
   window and give nothing the clearance doesn't. The fix is to move the window out of the dock's rect.

## Fix

- **Every free-standing window is looked at.** `kind(subrole:)` now returns `.auxiliary` for floating windows, system dialogs
  and any subrole it doesn't know; only `AXSheet` and `AXDrawer` (attached to a parent window that is corrected itself)
  are skipped. Dialogs and popups are **only moved, never resized**, and lifted just above the dock (the same 6 pt gap).
- **Popups are tested against the dock's own rect, not the whole edge.** `ClearanceZone.bar` carries the resting bar (widgets
  and the profile button are part of it; hover-only magnification and labels are not, as before). A popup counts as overlapping
  when it reaches into the strip below the bar's top edge **and** its horizontal span reaches the bar plus a 10 pt margin (the
  6 pt gap plus the theme's border and glow). The screenshot case (30 pt over the dock's right end) is lifted; a popup
  entirely beside the dock is left alone and the log says "not overlapping the dock's rect". Left, right and top docks use the
  same rule along their own axis. Ordinary windows keep the whole edge reserved (decided in `clearance.md`: a short or off-centre
  dock behaves like the macOS Dock, tiles stay aligned).
- **What is excluded:** sheets and drawers; windows smaller than 40 pt on a side (tooltips, handles); a popup covering a whole
  display (full-screen overlay); windows the window list shows at a level above the dock's 20 or below 0 (menus 101, status items
  25, banners, the screen saver 1000, desktop); popups not on screen (another Space, hidden); apps that are system agents
  (any accessory app whose bundle id starts with `com.apple.`: Dock, SystemUIServer, Control Center, Notification Center,
  Spotlight, loginwindow, screen saver); our own process; displays showing a full-screen app; windows while a mouse button is
  down (the user is dragging).
- **More apps:** accessory (agent) apps that aren't Apple's are observed, swept and watched by the list net as well.
- **More looks:** after a window is created: 0.1, 0.5, 1.5 and 4 s (was 0.7, 2 s). An app-level event (focus, activation, app
  shown; the last two are new observer notifications) now checks all of the app's windows. The window-list net now reports
  windows at levels 0 to 20 (popups at 3 and 8 included) with a changed frame, once per frame, within about 1.3 s, with no
  event from the app. Already there: app launch (0.8/2.5/6 s), activation, unhide, Space and display changes, wake, mouse up.
- **Report and log:** "Copy Window Clearance Report" lists accessory apps' windows too and says for every window why it was
  skipped ("skipped: subrole AXSheet", "skipped: level 25 is above the dock's ...", "skipped: not on screen ...", "skipped: not
  overlapping the dock's rect", "skipped: too small to be a window") or that it is a popup tested against the dock's rect.
  Decisions are logged in category `clearance` as before (pid + app hash, public values, no names or titles).
- If an app refuses the move, the existing read-back logs "app ended at ..." and the tug-of-war guard stops after 4 writes
  in 8 s ("is under the dock but was not changed").

## Verified vs reasoned

Verified (`SelfTestPopupClearance`, run by `Tools/selftest.sh`; pure logic on the screenshot's geometry, screen 1728 x 1117,
bar 600 x 73 centred, boundary 85): a 330 x 120 popup whose lower-left corner is 30 pt inside the dock's right end is lifted
to y = 85, size kept, for subrole kinds floating/dialog/system dialog, resizable or not, placed by another app or not; a popup at
y = 40 is lifted; a popup 11 pt beside the dock is left alone (reason as above), 5 pt beside is lifted (margin), on both ends;
one above the dock is clear; a tall popup is moved, never resized; tooltip-sized frames, full-display overlays skipped; the same
for left, right and top docks (overlapping moves, beside stays, idempotent); subrole table; which apps and levels count;
the plan writes the lifted frame once and then leaves it; the window-list net reports a floating-level popup over the dock
once per frame and never one beside it or a tooltip; the zone's bar equals the dock's real bar for 144 edge x alignment x
effect x icon-size combinations.

Reasoned only (the live Accessibility service never runs in tests, and I can't run Outlook, Teams or Zoom here): that
Outlook's reminder window reports one of the formerly skipped subrole kinds, and that it is created by the Outlook process
itself (the accessory-app and list-net changes cover the other cases); that its level is at most 20; that apps accept an
Accessibility move for it; the timing of the rechecks. Not covered: pop-ups at levels above 20 (they draw over the dock
anyway) and windows of apps that ignore Accessibility.

## Hand-test (dock at the bottom, Always visible, Keep windows above the Dock on, Accessibility on)

1. Outlook: Calendar, create an event starting in 2 minutes with a 1-minute reminder (or use "Remind me" on a task). When
   the reminder window ("1 påminnelse") opens at the bottom right, expected: within about half a second its bottom edge rests
   about 6 pt above the dock's top, in front of nothing; its size is unchanged. Press Utsett (snooze 5 minutes) and let it
   open again: same result.
2. Set the dock's Alignment to leading (left end) so the bottom-right popup sits entirely beside it: the popup stays
   where the app puts it (it only moves when it touches the dock).
3. Teams: an incoming call / chat toast and the meeting's floating controls; Zoom: its join and "meeting is starting" pop-ups:
   none ends under the dock.
4. A dock on the left and the right: a popup near the dock's edge is moved clear of it.
5. If one still ends under the dock: hold ⌥ on the menu bar icon, Copy Window Clearance Report, and run
   `/usr/bin/log show --last 2m --info --debug --predicate 'subsystem == "app.dockdock.mac" AND category == "clearance"'`
   straight after the popup. The report line for the window says its subrole, whether it is a popup, and why it was skipped.
