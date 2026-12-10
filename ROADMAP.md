# Roadmap (the autopilot works through "Now" top to bottom)

Source of ideas: [docs/VISION.md](docs/VISION.md), [BACKLOG.md](BACKLOG.md) and [INBOX.md](INBOX.md).
Rules: [docs/AUTOPILOT.md](docs/AUTOPILOT.md). Size: S under an hour, M a few hours, L a day.

## Now (2.4: "feels like macOS")

- [x] **Stacks:** folders as fan, grid or list, sorted by name/date/kind, with "Open in Finder". L — agent `stacks`
- [x] **Keyboard access:** ⌃Fn A focuses the dock, arrows move, Return opens, ↑ opens the menu, type to select, Esc leaves. L — agent `keyboard`
- [x] **Preview buttons:** close and minimise on each window thumbnail; middle-click closes. M — agent `previews`
- [x] **Hide when a window covers it** as a visibility mode (Intellihide), per dock. M — agent `intellihide`
- [x] **Idle budget in self-test:** measure wakeups and CPU with two docks idle; fail above the budget. M — agent `perf`
  - Measured (two docks, pointer away, before → after): frame loop 240 → 0 frames/s, main-thread wakeups 249 → 1/s, CPU about 3 % → 0.02 % of one core. With the default widgets showing: about 15 wakeups/s and 1 % (clock ticks 1 Hz; the Stats bars animate 0.5 s on every 2 s sample), reported but not enforced.
  - Left alone because it would change what people see: the Stats widget's 0.5 s bar animation per sample (cheaper with a coarser sample or no animation); Clipboard polls every 0.8 s and Badges every 1.5 s even when hidden (history and peek-on-badge need them); Intellihide docks keep a 4 Hz frame loop (they watch other apps' windows, which send no events).
- [x] **First-run checklist:** what DockDock needs, one row each, with a button that opens the right pane. M — agent `onboarding`

## Next (2.5)

- [x] Recents per app in the menu. M — agent `recents`
  - Done for running apps (and pinned apps that are running). Left: apps that aren't running, and a "Show all Recents" item.
  - Not verified by eye: the real `.sfl3` format is read from the documented archive layout (`items` → `SFLListItem` → `Bookmark`); the self-test uses a synthetic archive. Right-click Preview or TextEdit and check the list shows.
- [ ] Progress ring on icons (downloads, builds) and a poof when an item is dragged out. M
- [ ] Drop a file on an icon to open it with that app; spring-loaded folders. M
- [ ] Minimised windows next to the divider, like macOS. M
- [ ] ⌘⇥-style switcher with thumbnails. L
- [ ] Per-app exclusions for "keep windows clear of the dock". S
- [ ] GitHub Actions: build and self-test on every push. M
- [ ] Settings search. M

## Later (3.0)

- [x] Widget gallery with live previews (window with sidebar, search, large cards and a detail pane; per-widget settings stay on the dock). L
- [x] 20 more widgets: 23 added (Wi-Fi, VPN, Focus, Battery Health, Memory and more, see docs/WIDGETS.md). Left for later: CPU temperature (no public API), Music queue, weather radar. L
- [ ] Dock import/export as a file (themes are done). M
- [ ] Scripted widgets (manifest plus script or Shortcut). L
- [ ] Developer ID signing and notarization (needs a paid Apple developer account; Harald's call).
- [ ] Per-display and per-Space profiles. L

## Parked / needs Harald

- Full-screen: if a Mac still shows the dock over a full-screen app, ask for the menu bar icon's Full-Screen Diagnostics ▸ Copy Report (or `DockDock --fullscreen-report`); live log: `log stream --predicate 'subsystem == "app.dockdock.mac" AND category == "fullscreen"'`.
- Free forever or paid tier; taskbar mode; scripted widgets from others. See VISION.md §7. Defaults until told otherwise: free, no taskbar mode, curated widgets.

## Done

- Theme editor: New Theme with live preview over three desktops, every theme setting in one editor, duplicate/rename/delete, export and import as `.dockdocktheme`, drop a file on the Theme page. Built-in themes are read-only (duplicate them). Agent `themes`.
- 2.3: updater with notification and red dot. 2.2: macOS-style menus, tidy Settings. See CHANGELOG.md.
