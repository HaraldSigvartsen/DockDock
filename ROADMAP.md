# Roadmap (the autopilot works through "Now" top to bottom)

Source of ideas: [docs/VISION.md](docs/VISION.md), [BACKLOG.md](BACKLOG.md) and [INBOX.md](INBOX.md).
Rules: [docs/AUTOPILOT.md](docs/AUTOPILOT.md). Size: S under an hour, M a few hours, L a day.

## Now (2.4: "feels like macOS")

- [x] **Stacks:** folders as fan, grid or list, sorted by name/date/kind, with "Open in Finder". L — agent `stacks`
- [x] **Keyboard access:** ⌃Fn A focuses the dock, arrows move, Return opens, ↑ opens the menu, type to select, Esc leaves. L — agent `keyboard`
- [x] **Preview buttons:** close and minimise on each window thumbnail; middle-click closes. M — agent `previews`
- [x] **Hide when a window covers it** as a visibility mode (Intellihide), per dock. M — agent `intellihide`
- [ ] **Idle budget in self-test:** measure wakeups and CPU with two docks idle; fail above the budget. M — agent `perf`
- [x] **First-run checklist:** what DockDock needs, one row each, with a button that opens the right pane. M — agent `onboarding`

## Next (2.5)

- [ ] Recents per app in the menu (and for hidden apps, like Tahoe). M
- [ ] Progress ring on icons (downloads, builds) and a poof when an item is dragged out. M
- [ ] Drop a file on an icon to open it with that app; spring-loaded folders. M
- [ ] Minimised windows next to the divider, like macOS. M
- [ ] ⌘⇥-style switcher with thumbnails. L
- [ ] Per-app exclusions for "keep windows clear of the dock". S
- [ ] GitHub Actions: build and self-test on every push. M
- [ ] Settings search. M

## Later (3.0)

- [ ] Widget gallery with live previews and per-widget settings. L
- [x] 20 more widgets: 23 added (Wi-Fi, VPN, Focus, Battery Health, Memory and more, see docs/WIDGETS.md). Left for later: CPU temperature (no public API), Music queue, weather radar. L
- [ ] Dock import/export as a file (themes are done). M
- [ ] Scripted widgets (manifest plus script or Shortcut). L
- [ ] Developer ID signing and notarization (needs a paid Apple developer account; Harald's call).
- [ ] Per-display and per-Space profiles. L

## Parked / needs Harald

- Full-screen: which app and display still shows the dock? Needs a report; logs are in category `fullscreen`.
- Free forever or paid tier; taskbar mode; scripted widgets from others. See VISION.md §7. Defaults until told otherwise: free, no taskbar mode, curated widgets.

## Done

- Theme editor: New Theme with live preview over three desktops, every theme setting in one editor, duplicate/rename/delete, export and import as `.dockdocktheme`, drop a file on the Theme page. Built-in themes are read-only (duplicate them). Agent `themes`.
- 2.3: updater with notification and red dot. 2.2: macOS-style menus, tidy Settings. See CHANGELOG.md.
