# Transient UI audit: everything that floats above or next to a dock

Scope: widget popovers, folder stacks (fan, grid, list), window previews, the keyboard-access panel, the right-click
menu's open state, labels, the edge hint, the notification bounce, update/onboarding windows and the widget gallery.
Written 2026-12 by an overnight agent that could not drive the real mouse or keyboard; "verified" below means the
self-test (`transient:` checks) or an experiment that posted no events, "unverified" means reasoned from the code.

## The rule set (Sources/Transient.swift)

| | |
|---|---|
| **Closes on** | a click outside, Esc, a Space change, another app coming to the front, a display change, the screen sleeping or locking, its dock hidden / edited away / removed |
| **Stays on** | pointer movement (macOS Dock menus stay until you click: so do these), clicks inside it, clicks on a menu or popover that belongs to it, anything while a modal panel runs |
| **One at a time** | opening a popover closes the popover of any other dock |
| **Keyboard** | a popover does not take the keyboard from the user's app, except one with a text field (then DockDock comes to the front, and Esc hands the keyboard back) |

`TransientRules` holds the pure decisions (window kind from class names, event to close/keep, popover validity),
`TransientDismissal` installs the monitors only while a surface is open, `PopoverFocus` decides about the keyboard.
Used by the dock's popovers (`DockController.popoverDismissal`), the folder fan (counted as part of its popover) and
window previews (`WindowPreviewController.startTracking`).

## Review of the first attempt (popover-dismiss.patch)

Not merged as written. What was right: the dock panel never becomes key, so a global + local click monitor is needed.
What was wrong or missing:

1. **Same-icon click reopened the popover.** The patch closed on the press (deferred by one run-loop turn). SwiftUI's
   `onTapGesture` fires on the release, found the popover closed, and opened it again. Now a plain left click on the
   dock is decided after the release: it closes unless the icon's own tap changed `openPopover` (`popoverChanges`).
   A drag, a right-click, a control-click or a middle click closes at once.
2. **"Popover" in the class name** matched too loosely and too narrowly. Measured with a throwaway program (no
   events): SwiftUI's popover is `_NSPopoverWindow`, an `NSPanel` (non-activating) whose `parent` is the dock panel; a
   popover inside it hangs from that. Windows are now classified by their chain of parents, so a popover of Settings is
   not mistaken for the dock's, and a nested popover with a missing parent link is still inside.
3. **Menus and pickers inside widgets** (a `Menu` or `Picker` opens an NSMenu window) and **modal panels** (a save
   panel opened from the QR widget) counted as clicks outside. Menus are `.menu` (inside); modal runs are never "outside".
4. **Only clicks and Esc.** Space change, app switch, display change, sleep/lock, dock hidden/removed/edited were not
   handled; neither was the popover whose tile disappeared.
5. **Several docks.** A second dock's popover left the first one's open (its state, and the dock held out).
6. The patch left the fan's own monitors in place: two competing dismissals.
7. `NSApp.activate(ignoringOtherApps:)` on every widget click stayed.

## Found, and what was done

| # | Finding | Status |
|---|---|---|
| 1 | Popovers close only on a click on the same icon (the user's bug) | fixed: rules above |
| 2 | Esc never closed a popover unless DockDock was already key | fixed when the popover has the keyboard (text popovers) or Accessibility is on (global key monitor, gated on `AXIsProcessTrusted`, never prompts); otherwise open: see below |
| 3 | `togglePopover` activated DockDock on every widget click (keyboard and menu bar focus pulled from the user's app) | fixed: no activation unless the popover has an editable text field (`PopoverFocus`). Measured: the popover panel is non-activating and its hosting view tracks the pointer `activeAlways`, so clicks and hover work in an inactive app. Typing in a text popover is unverified without a keyboard. |
| 4 | After Esc on a text popover DockDock stayed in front with no window: keystrokes beeped | fixed: the previous app gets the keyboard back (not after a click elsewhere, which chose its own target, and not when Settings has the keyboard) |
| 5 | Keyboard mode: Return on the "+" button set `openPopover = "add"`; nothing draws that, so the dock stayed "busy" (never auto-hid, frame loop never rested) and DockDock was activated | fixed: it opens the widget gallery, like a click |
| 6 | A popover whose tile is removed (widget removed, profile switched, edge changed) kept the dock out for good | fixed: `relayout` closes a popover with no tile or after an edge change |
| 7 | A folder open with no tile on screen to fan out of (`anchor.screenFrame == nil`) set `openPopover` and showed nothing | fixed: closes |
| 8 | Fan: clicking an app icon or the bar left the fan open; Esc only with keyboard mode | fixed: the dock popover rules cover the fan; its separate monitors are gone |
| 9 | Fan shown for dock B while dock A's fan was open left A's `openPopover` set; two docks showing the same folder could hide each other's fan | fixed: one popover at a time, and the fan is owned by dock + folder |
| 10 | `teardown()` (dock deleted/turned off) did not close its popover, fan or preview; a preview whose icon vanished stayed until the pointer left | fixed |
| 11 | Hiding a dock with its hotkey while a popover was open: the popover kept it visible | fixed: the hotkey closes the popover first; `state.visible` going false closes everything |
| 12 | An open popover kept the 60/120 Hz frame loop running (nothing moves) | fixed: only dragging, moving, previews, jiggle and keyboard mode keep the loop awake; a popover still keeps the dock *out* |
| 13 | `DockState.popoverCount` was never incremented | removed |
| 14 | Jiggle mode or an icon drag starting with a popover open | popover closes |
| 15 | Window previews: own click/Esc monitors duplicated the rules | now use `TransientDismissal` (immediate close on a dock click, as before) |

### Monitors and observers: every add has a remove

| Owner | Added | Removed |
|---|---|---|
| `DockController` scroll + pointer monitors | init | `teardown` |
| `TransientDismissal` (popover, preview) | `start()` while a surface is open | `stop()` on close, on `teardown`, in `deinit`; self-test: count returns to zero |
| `KeyboardAccess` key, mouse, resign observers | `begin` | `end` (also from `teardown`) |
| `JiggleMode` | `begin` | `end`, and `begin` first clears |
| `WindowPreview` otherMouseUp + scroll monitors, poll timer | `startTracking` | `stopTracking` (from `hide`, which every exit goes through) |
| `DEModel` key monitor | view appears | view disappears |
| Widget gallery key monitor | `show` | `windowWillClose` |
| `ShortcutRecording` | `start` | `stop`, view disappear |

`menuOpen`: set just before `menu.popUp` (which returns only when the menu closes) and cleared right after; no early
return in between, and the setting wakes the frame loop. Nothing found that can leave it stuck. A right-click with a
popover open closes the popover first (the local monitor runs before the panel handles the click).

## Open (not done, on purpose or for lack of a way to test)

- **Esc on a popover without text and without Accessibility** does nothing (the popover is not key, so the key goes to
  the user's app). Making every popover key would take the keyboard on every click, the thing removed in #3. A click
  elsewhere always works.
- **Drag-hover spring-load** (hover a dragged file over a folder to open it) does not exist in the code, so there is
  nothing to audit. When it is built it should open through `togglePopover` and so inherits all of the above.
- **Update alert** (`Updater.offer`) activates DockDock and runs a modal alert at an unpredictable moment when the
  notification can't be posted; it waits for full screen but not for typing. Not changed: a user-visible alert is its job.
- **Hover highlights in four widget popover rows** (`onHover` in ProductivityWidgets, MoreWidgets, FileWidgets ×2) should
  work without activation (SwiftUI's hosting view tracks `activeAlways`, measured), unverified by eye. If one doesn't, use
  `WPHoverTracker` (WindowPreview.swift) there.
- **Window previews** close when the pointer leaves for 0.3 s (hover surface, not a click surface); Space, app
  activation, display and app quit already hid them. Esc needs Accessibility (the panel is never key).
- Activating a popover's text field right as it opens takes up to ~0.15 s; typing in that gap goes to the old app.

## Hand-test checklist (needs a person; none of it could be driven headlessly)

Set up: a bottom dock with the AI Agents widget, Calendar (Month Calendar), Notes, a folder with 3 files (fan) and one
with 30 (grid), an auto-hide dock on a second display if you have one. Watch `log stream --predicate 'category == "transient"'`
(one line per close, with the reason).

1. AI Agents: click its icon. Popover opens. Click the same icon: it closes and does **not** flash open again.
2. Open it, click another widget's icon: it switches to that popover (no flash of the old one staying).
3. Open it, click an app icon: popover closes, the app opens/activates.
4. Open it, click an empty part of the bar, then the desktop, then another app's window, then the menu bar: each closes it.
5. Open it, click a button inside it (open an agent): the action runs; it closes only if the action activates an app.
6. Open Month Calendar, click inside it (change month): it stays. Move the pointer far away: it stays (by design).
7. Open a popover, press Esc: closes if it has a text field (Notes, Calculator); with a non-text popover it closes only
   if Accessibility is on. Press ⌘Tab, then Esc is irrelevant: the app switch itself must close it.
8. Open a popover, switch Space (ctrl-arrow or a trackpad swipe): closes. Lock the screen / sleep the display: closed afterwards.
9. Open a popover, right-click an icon: popover closes, the menu opens. Pick "Remove from Dock" on the widget whose popover was open first (right-click it twice: it must be closed at the first right-click).
10. Open a popover on dock 1, then one on dock 2 (second display): dock 1's closes. Auto-hide dock: after closing, it hides again after its delay.
11. Focus: in TextEdit start typing, click the Clock/Month Calendar widget: TextEdit stays frontmost and keeps its cursor; click Notes: DockDock takes the keyboard, you can type, Esc closes it and TextEdit gets the keyboard back.
12. Open a popover with a Picker/Menu or date field, open that menu/picker and choose something: the popover stays.
13. QR code or any widget that opens a save panel: the popover stays while the panel is up.
14. Fan: click the folder, click an app icon in the bar: the fan closes. Click a file in the fan: opens it and closes. Click the empty area around the fan: closes.
15. Keyboard mode (⌃⌥D), arrow to "+", Return: the gallery opens; the dock hides again later when idle (before: it never did).
16. Remove the widget that has its popover open (from Settings → Content): popover closes with it. Switch profile with a popover open: closes.
17. Hide the dock with ⌃⌥⌘D while a popover is open: both go. Quit DockDock with a popover open: nothing left on screen.
18. Window preview (Accessibility on): hover a running app, click its icon: preview closes; Esc closes; quit the app: closes.
