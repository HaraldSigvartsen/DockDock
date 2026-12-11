# Status: 3.0 released (2026-12-11)

DockDock 3.0 is published: GitHub release `v3.0` (zip sha256 `483439af…2e`), Homebrew tap updated, local install running.
Self-test on the release commit: PASS (728 ok, 0 failed, 2 skipped).

## Hand-test checklist (nothing below could be driven without real mouse/keyboard input)

1. Right-click an icon on each edge (bottom/top/left/right/floating) and on a second display: the menu opens ~6 pt from the icon, never over it. Log: `/usr/bin/log show --last 5m --info --predicate 'subsystem == "app.dockdock.mac" AND category == "menu"'`.
2. Open a widget popover (AI Agents), then click another icon, the desktop, another app, or press Esc: it closes. Click the same icon: closes once, does not reopen.
3. Windows stay above the dock: open a new Finder window, drag a window half under the dock and release, use the green button, tile with macOS tiling. If wrong: ⌥ in the menu bar menu → Copy Window Clearance Report.
4. Full screen (green button, a video, a borderless game): no dock on that display. If it still shows: menu bar icon → Full-Screen Diagnostics → Copy Report.
5. Mission Control (3-finger swipe up): only a thin sliver (~50×8 pt) of the macOS Dock remains under DockDock's dock.
6. Hover magnification still follows the pointer smoothly (perf change); auto-hide dock reveals and hides.
7. Widgets: Weather/Forecast/Wind animation, Analog Clock second hand, Now Playing bars, Battery shimmer while charging, Posture/Breathe/Metronome/Soundscape, Agenda/Week Strip with real calendars.
8. Settings: drag a widget from the Content strip onto the real dock; the widget gallery; theme editor; the window is only grey in headless captures.
9. Move & Resize in an app's right-click menu (halves, quarters, fill, center, back).
10. Update path: Check for Updates… from 2.3 offers 3.0 and keeps permissions.

Per-area detail and open items: `docs/audit/*.md`. Next: `ROADMAP.md` (3.1 list).
Unmerged: branch `auto/mc-cover` (worktree `../DockDock-wt/mc-cover`): experimental cover for the macOS Dock sliver in Mission Control, never verified, not shipped.
The nightly review task is disabled; the 2-hourly autopilot task does not exist.
