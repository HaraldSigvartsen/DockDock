# DockDock status

Date: 2026-12-10 (nightly review)
Main: 1f56e7d
Build: OK (./build.sh). Self-test: PASS (run with an empty DOCKDOCK_SUPPORT_DIR).
Compiler warnings: 3 Sendable warnings (ReadmeArt.swift x2, Widgets.swift WeatherModel). All older than 24 h, none new.

## Changes in the last 24 h
- Idle stays idle: the dock frame loop pauses after 0.3 s without pointer movement and wakes on mouse events or any
  dock state change. Intellihide docks drop to 4 frames/s instead of stopping (they watch other apps' windows).
- Widgets that only feed a display (CPU/RAM, volume, now playing, clocks, Eye Break and two new widgets) tick only
  while a dock is showing. The system monitor publishes only when a value changes. The Accessibility trust check
  stops polling once granted. Self-test now measures two idle docks.
- Profile strip on left/right docks is stacked in a column and capped to the panel width (was running off-screen).
- Many new widgets and small tools, theme editor, folder stacks, Intellihide, keyboard access, README landing page.

## Review result
- No bugs found in the idle-loop and profile-strip commits. Permissions: nothing new needs Accessibility.
- Config: no new required fields in these commits; old config.json still round-trips (self-test checks it).
- Nothing fixed tonight, nothing added to ROADMAP.

## Open risks
- Frame loop sleeping relies on pointer events plus state changes. A missed wake would show as a dock that reacts late.
- Global mouse monitor only sees events outside our windows; fine today, worth remembering if a feature moves without input.

## Check by eye (headless tests can't see it)
- Auto-hide dock: move the pointer to the edge after it has been idle for a while. It must appear and magnify at once.
- Intellihide: dock hides/shows when a window covers it.
- Left/right dock with 8 profiles: strip stays inside the panel, long names are cut, tapping a pill switches profile.
- Clocks/CPU widgets resume correctly the moment a hidden dock slides in.
- Right-click menu open on a dock, then close: dock behaves normally afterwards.
