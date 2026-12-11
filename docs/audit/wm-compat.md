# Audit: windows placed by Loop (and other window managers) end up behind the dock

Report (colleague of the owner, on DockDock 3.0, Accessibility granted, "Keep windows clear of the Dock" on): after he tiles
or maximises a window with Loop, its lower part sits behind the always-visible dock (screenshot: a Teams meeting window that
reaches the very bottom edge). Research: `docs/research/wm-compat.md`. Rule and history of the feature:
`docs/audit/clearance.md`. Code: `Sources/WindowClearance.swift` (service and rect rule), `Sources/WindowSettle.swift` (new:
waiting for a move to finish, per-window plan), tests `Sources/SelfTestWMCompat.swift`.

## Cause

1. **Loop cannot know about the dock, by construction (measured, read).** With "Replace the macOS Dock" the system Dock is
   hidden, so `NSScreen.visibleFrame` is the whole screen minus the menu bar (this Mac: `(0,0,1728,1084)`, bottom inset 0).
   Loop takes its target from `visibleFrame` plus the user's own padding (default 0), so *Maximize* ends on the bottom edge.
   macOS has no way for a third-party dock to change what `visibleFrame` says (research, section 1 and 2), so the only
   fix on our side is to move the window afterwards. That is what 3.0 added; the question is why it did not catch Loop's
   windows.
2. **3.0 only reacts to events. If the app posts none, nothing ever looks (simulated; this is the best-supported cause).**
   3.0 looks at a window after an Accessibility moved/resized event, a mouse button coming up, app activation or launch, and
   a few other triggers. A manager driven from the keyboard or a radial menu (Loop) involves no mouse button, and an app
   that posts no per-window move events (Electron and WebView apps such as Teams are known for this; **reasoned, not
   verified for Teams**) gives no event either. Then the window is not examined until something else triggers a look: the
   next mouse click in that app (3.0 rechecks the frontmost app 0.35 s after any click), an app switch, a Space change.
   Before that it stays under the dock, which is what a user sees right after a Loop shortcut. The simulator reproduces this (no clicks in the simulated sequence): with an event-silent app the 3.0 behaviour does
   not touch the window at all. The screenshot fits it (the window reaches the very bottom edge: it was not trimmed at all,
   rather than trimmed wrongly).
   *Timing alone does not reproduce a failure.* I also simulated Loop's animation (0.3 s, eased, a size and a position write
   per step as separate events, steps 17-300 ms apart for fast to very slow apps, and Loop's read-back that re-centres a window
   that came out smaller than asked) against the 3.0 behaviour (look at the frame 80 ms after the last event, correct at
   once, guard of 4 writes per 8 s): every combination ended clear of the dock. So the "correction races the animation and
   exhausts the guard" idea is not what happens, at least in this model of Loop.
3. **A second, independent hole (pure rule, tested).** With the menu bar set to hide, `visibleFrame` is the whole display and
   a maximised window covers all of it. The rule treats any window over a whole display as full screen and leaves it. A
   window with title bar buttons is not full screen.
4. **A smaller one.** Window managers leave a padding (Loop's setting, Rectangle's gap). A maximise with a 20 pt padding sat
   20 pt above the bottom edge, was not "snapped" (12 pt tolerance), so it was *moved* up by the whole overlap (losing its top
   gap) instead of trimmed.

Not established (cannot be, from here): whether Teams' meeting window posts per-window moved/resized events at all, and the
colleague's menu bar setting. The fix covers both, and the report (below) shows what each case looked like.

## Reproduced offline (verified in the self-test, not on a real Mac)

`SelfTestWMCompat` plays whole sequences through the service's real pieces (`ClearancePlan`, `ClearanceSettle`,
`WindowClearanceMath.decide`, the 80 ms event debounce, the 0.45 s verify) against a simulated window and manager, on
the screenshot's geometry (1728 x 1117, notch menu bar 33 pt, strip 91 pt):

- Maximize with a fast app (16 ms per step) and slow apps (60, 110, 150, 260 ms per write), size-first and
  position-first, each write its own event; and with Loop's read-back (0 to 400 ms after its last write) that re-centres a
  window we shrank: ends clear of the dock, one correction, top edge and width kept.
- **An app that posts no events** with a keyboard-driven manager: the 3.0 behaviour never corrects it (reproduction), the new
  window-list safety net does within about a second.
- Halves, thirds, quarters, 8 and 20 pt padded maximise, a window wider than the screen (x 30 to 1980), the screenshot
  window (y from 30 down to the bottom edge), Center (untouched when clear, moved not shrunk when low).
- Menu bar hidden: maximised window corrected; a borderless window over the display (a game) left alone.
- App with a minimum height taller than the room (bounded work, no loop), minimum width wider than the tile, fixed-size
  window (moved, size kept).
- A manager that writes the final frame again once, twice (corrected each time), and endlessly (we back off after
  three re-applications within 1 s, never more than a handful of writes).
- Dock on the left, right, top: tiled windows end clear.
- The model alone: waits while the frame changes, acts after 0.22 s without a change, ignores our own frame, stops
  waiting after 2 s.

## Fix

- `ClearanceSettle`: for a window another app is moving, wait until its frame has been unchanged for 220 ms (at most 2 s),
  then correct once against the frame the manager ended on. A frame equal to what we wrote is our own echo. A frame that
  differs from what we wrote within 1 s is the manager re-applying; after three of those we back off for 3 s and log it,
  then correct the final frame once. Sweeps and rechecks that are not about a move still act at once.
- **Window-list safety net** (`WindowListWatch`): FullScreenWatch already reads the window list once a second (and idles when
  the user is away or the screen is locked); the same scan now also reports every ordinary window that reaches into a dock
  strip with a frame not seen before, and the service asks that app over Accessibility and corrects after the usual wait.
  Needs no event from the app and no extra timer. A window that was looked at and left alone is not looked at again until its
  frame changes. Latency: up to about 1.3 s for such apps.
- `ClearancePlan`: one pure object per window holds that model, the tug-of-war guard (4 writes per 8 s, unchanged) and the
  no-resize memory, so the same code is tested and run. `WindowClearance` only reads the frame and writes what the plan says.
- Padding: a window another app placed (no mouse button down in the last 1.5 s) that also reaches the far side of the usable
  area counts as snapped up to 40 pt from the dock's edge, so padded maximise and full-height halves are trimmed, keeping the
  manager's other edges. Windows placed by an app or dragged by the user keep the 12 pt tolerance.
- Whole-display windows: only windows without a close, minimise or zoom button are treated as full screen.
- Slow apps: a timed-out role read is "unreadable" (not "not a window"); unreadable windows are tried again after 1, 3 and 7 s.
- The mouse-up look is treated as "a move may be in progress", so Loop's drag-to-edge snap is waited out too.
- Report: Accessibility granted yes/no, Replace-the-macOS-Dock state, every dock with its setting and strip (or why it has
  none), each display's frame, `visibleFrame` and the room macOS reserves per edge, windows listed and under the dock, the last
  20 window decisions with reasons, the last 20 service lines.

Not done, deliberately: keeping the macOS Dock "present" so `visibleFrame` is right (research, section 2: reserves too little
or shows a second dock, undoes the Mission Control work), and writing the window-server dock rect (private SPI, global state,
no effect on AppKit). No setting was added; the existing "Keep windows clear of the Dock" switch applies.

## Verified vs reasoned

- Verified here: `visibleFrame`/CoreDock numbers for the system Dock in every configuration listed in the research file; the
  whole decision pipeline in the simulator (pure code, real classes); the rect rule; builds and self-test.
- Reasoned (no way to run Loop, Teams or the real Accessibility service here; a scratch process cannot get Accessibility
  without touching the user's TCC settings, so none was tried): that real Loop timing resembles the simulator (read from Loop's
  `WindowTransformAnimation` and `WindowEngine`), that Teams answers writes late, that its windows post move events, and that
  DockDock's observers see Loop's writes like any other app's.

## Hand-test (for the colleague, with Loop)

1. Settings: dock at the bottom, Always visible, **Keep windows above the Dock** on. System Settings > Privacy & Security >
   Accessibility: DockDock on. (If it was ticked before an update and nothing works, untick and tick it again.)
2. With Loop: Maximize, Left half, Right half, Top half, Bottom half, the four quarters, a third, Center, on Finder,
   Safari, Terminal and Teams (also during a meeting). Expected: every window ends just above the dock (a gap of about 6 pt),
   side-by-side tiles stay level, within about half a second after Loop finishes.
3. Repeat with the dock on the left and on the right (windows end beside it), and with the menu bar set to auto-hide.
4. With a Loop padding of 20 on the bottom/sides: Maximize still ends above the dock.
5. If a window still ends under the dock: hold ⌥ in the menu bar icon, **Copy Window Clearance Report**, paste it, and run
   `/usr/bin/log show --last 5m --info --predicate 'subsystem == "app.dockdock.mac" AND category == "clearance"'` right after
   the Loop action. In the report check first: `Accessibility granted: YES`, the dock line says "reserves a strip", the
   window is listed with "would become ...", and the decision lines. In the log, a line "left alone: ..." gives the reason; a
   line "backing off" means Loop kept putting the window back.

## What to tell the colleague

Updating to 3.0 was not enough on its own: the macOS Dock is hidden, so Loop (like every window manager) believes the
whole screen is free. This build makes DockDock wait for Loop to finish and then move the window clear. No new setting is
needed (Keep windows above the Dock stays on, Accessibility stays on). Until he has the next version, a workaround that
works today: in Loop's settings add a bottom padding about as large as the dock (about 90 pt for the default size), or
the same under Rectangle's "Screen edge gap". If it still happens after updating, send the report and the log lines above.

Norwegian, ready to send: "Takk for tilbakemeldingen! Loop (og alle andre vindusverktøy) tror at hele skjermen er ledig, fordi
den vanlige macOS-docken er skjult. Neste versjon av DockDock venter til Loop er ferdig og flytter så vinduet opp over
docken. Du trenger ingen ny innstilling (la «Keep windows above the Dock» og Tilgjengelighet stå på). Frem til da kan du
legge inn ca. 90 punkter «bunn-padding» i Loop, så stopper vinduene over docken. Skjer det fortsatt: hold inne ⌥ på
DockDock-ikonet i menylinjen, velg «Copy Window Clearance Report», og lim det inn til meg."
