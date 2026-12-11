# Roadmap (the autopilot works through "Now" top to bottom)

Source of ideas: [docs/VISION.md](docs/VISION.md), [BACKLOG.md](BACKLOG.md) and [INBOX.md](INBOX.md).
Rules: [docs/AUTOPILOT.md](docs/AUTOPILOT.md). Size: S under an hour, M a few hours, L a day.

## Now (2.4, shipped in 3.0: "feels like macOS")

- [x] **Stacks:** folders as fan, grid or list, sorted by name/date/kind, with "Open in Finder". L — agent `stacks`
- [x] **Keyboard access:** ⌃Fn A focuses the dock, arrows move, Return opens, ↑ opens the menu, type to select, Esc leaves. L — agent `keyboard`
- [x] **Preview buttons:** close and minimise on each window thumbnail; middle-click closes. M — agent `previews`
- [x] **Hide when a window covers it** as a visibility mode (Intellihide), per dock. M — agent `intellihide`
- [x] **Idle budget in self-test:** measure wakeups and CPU with two docks idle; fail above the budget. M — agent `perf`
  - Measured (two docks, pointer away, before → after): frame loop 240 → 0 frames/s, main-thread wakeups 249 → 1/s, CPU about 3 % → 0.02 % of one core. With the default widgets showing: about 15 wakeups/s and 1 % (clock ticks 1 Hz; the Stats bars animate 0.5 s on every 2 s sample), reported but not enforced.
  - Left alone because it would change what people see: the Stats widget's 0.5 s bar animation per sample (cheaper with a coarser sample or no animation); Clipboard polls every 0.8 s and Badges every 1.5 s even when hidden (history and peek-on-badge need them); Intellihide docks keep a 4 Hz frame loop (they watch other apps' windows, which send no events).
- [x] **First-run checklist:** what DockDock needs, one row each, with a button that opens the right pane. M — agent `onboarding`

## Shipped for 3.0 (was "Next 2.5" and "Later 3.0")

- [x] Recents per app in the menu. M — agent `recents`
  - Done for running apps (and pinned apps that are running). Left: apps that aren't running, and a "Show all Recents" item.
  - Not verified by eye: the real `.sfl3` format is read from the documented archive layout (`items` → `SFLListItem` → `Bookmark`); the self-test uses a synthetic archive. Right-click Preview or TextEdit and check the list shows.
- [x] The poof when an item is dragged out of the dock (the progress ring on icons is not done, see 3.1). S
- [x] GitHub Actions: build and self-test on every push (`.github/workflows/ci.yml`, see docs/research/ci-notes.md). M
- [x] Widget gallery with live previews (window with sidebar, search, large cards and a detail pane; per-widget settings stay on the dock). L
- [x] 20 more widgets: 42 added since 2.3, 96 in all (see docs/WIDGETS.md). Left for later: CPU temperature (no public API), Music queue, weather radar. L
- [x] Widgets that move (shared motion kit), widget audit, geometry audit, robustness audit, transient-UI audit, full-screen detection, windows stay above the dock, Move & Resize, modifier clicks, dockdock:// links, Copy Diagnostics, hide from screen sharing, Settings redesign and QA, idle measured. See CHANGELOG.md and docs/audit/.

## Next (3.1)

Ranked by how many people would notice. Each comes from an "open" item in docs/audit/*.md.

1. [ ] **Look at what could not be checked by eye.** Run the hand-test lists in docs/audit/ (native-features, transient-ui, widgets, geometry, settings-qa, clearance, menu-placement): Move & Resize and the preview layout buttons on real windows, `dockdock://` after a clean install, right-click menus on left/right docks and a second display, popovers closing, the Settings drag-and-drop. Fix what they find. M
2. [ ] **Minimised windows as tiles next to the divider, like macOS**, and click-to-restore for an app whose windows are all minimised (the Minimised Windows widget is the stand-in). Needs an Accessibility observer per app. L — docs/audit/native-features.md
3. [ ] **Drops and spring-loaded folders.** Hover a dragged file over a folder to open it, drop a file on an app icon to open it with that app, drop onto a folder tile, drop before or after a tile like the Settings editor. M — docs/audit/geometry.md #5, transient-ui.md
4. [ ] **Settings tidy-up and search.** A search across pages, drop the two "Get set up" rows that duplicate the Startup toggles, move "Import from the macOS Dock" to Content. M — docs/audit/settings-qa.md
5. [ ] **Hide-when-covered without the 4 Hz loop.** Intellihide docks still wake the app about 8 times a second while nothing moves; let the window watch drive it instead. M — docs/audit/perf-ci.md
6. [ ] **Per-app exclusions for "keep windows clear of the dock"**, and measure whether Stage Manager's strip is excluded from the usable area (a left dock may sit over it). S — docs/audit/geometry.md #3, clearance.md
7. [ ] **Reveal like the macOS Dock.** The reveal zone is the bar plus or minus 20 pt, so a hot corner under an end-aligned dock or a flick to a top dock below a visible menu bar can miss it. Reveal along the whole edge when no other dock shares it. M — docs/audit/geometry.md #1-2
8. [ ] **Safety nets.** Back up the config before **Reset everything**, run the 10-minute memory soak (`--soak-report 10`) and look at "second-half growth", let Esc close a popover that has no text field without Accessibility. S — docs/audit/robustness.md, perf-ci.md, transient-ui.md

## Later

- [ ] Progress ring on icons (downloads, builds). M
- [ ] ⌘⇥-style switcher with thumbnails. L
- [ ] Dock import/export as a file (themes are done). M
- [ ] Scripted widgets (manifest plus script or Shortcut). L
- [ ] Developer ID signing and notarization: removes the first-run steps for a downloaded copy (needs a paid Apple developer account; Harald's call).
- [ ] Per-display and per-Space profiles. L
- [ ] Dynamic Type in Settings (fixed point sizes today). M

## Parked / needs Harald

- Full-screen: if a Mac still shows the dock over a full-screen app, ask for the menu bar icon's Full-Screen Diagnostics ▸ Copy Report (or `DockDock --fullscreen-report`); live log: `log stream --predicate 'subsystem == "app.dockdock.mac" AND category == "fullscreen"'`.
- Free forever or paid tier; taskbar mode; scripted widgets from others. See VISION.md §7. Defaults until told otherwise: free, no taskbar mode, curated widgets.

## Done

- Theme editor: New Theme with live preview over three desktops, every theme setting in one editor, duplicate/rename/delete, export and import as `.dockdocktheme`, drop a file on the Theme page. Built-in themes are read-only (duplicate them). Agent `themes`.
- 3.0: see docs/release/3.0-notes.md. 2.3: updater with notification and red dot. 2.2: macOS-style menus, tidy Settings. See CHANGELOG.md.
