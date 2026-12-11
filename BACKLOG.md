# DockDock – backlog

## Round 4 (9 Dec 2026, from the target picture in [docs/VISION.md](docs/VISION.md))

Shipped since round 3: 2.2 and 2.3 (see CHANGELOG.md). Ranked by how much of "feels like macOS" they close.

### K. Feels like macOS (pillar A)
1. ⬜ **Stacks:** folder as fan, grid or list with sorting, plus Open in Finder. L
2. ⬜ **Keyboard access:** ⌃Fn A to focus the dock, arrows, ↑ for the menu, type to select, Return. L
3. ⬜ **Recents per app** in the menu (the Tahoe behaviour for hidden apps too). M
4. ⬜ **Progress on the icon** (downloads, builds) and a poof when dragging an item out. M
5. ⬜ **Drag a file onto an icon** to open it with that app, spring-loaded folders. M

### L. Windows (pillar B)
1. ⬜ Preview buttons: close and minimise on each thumbnail. M
2. ⬜ Visibility mode **"hide when a window covers it"** (Intellihide). M
3. ⬜ Minimised windows next to the divider, like macOS. M
4. ⬜ ⌘⇥-style switcher with thumbnails. L
5. ⬜ Per-app exclusions for keep-windows-clear. S

### M. Widgets and looks (pillars C and E)
1. ⬜ Widget gallery with live previews and a per-widget settings page. L
2. ⬜ 20 more widgets: CPU temperature, Music queue, screen recorder, Focus mode, Wi-Fi, VPN … L
3. ⬜ Theme import and export, light and dark variants that follow the system. M
4. ⬜ Scripted widgets (manifest plus script or Shortcut). L
5. ⬜ Share a whole dock as a file. M

### N. Trust and quality (pillar F)
1. ✅ Update alert shows only what's new, not the install steps (in the next release).
2. ⬜ Developer ID signing and notarization (needs a paid Apple developer account). L
3. ✅ First-run permissions checklist. M
4. ✅ GitHub Actions: build and self-test on every push. M
5. ✅ Idle CPU and wakeup budget measured in the self-test, with two docks. M

### O. Decisions for Harald (see VISION.md §7)
Free forever or paid tier · notarization · scripted widgets · taskbar mode · which pillar first.

---

## Round 3 (9 Dec 2026, towards 2.2 — shipped as 2.2 and 2.3)

Status: ✅ done and installed · 🟡 built, not checked in daily use · ⬜ open · ❓ needs a decision or detail from Harald.
Effort: S under an hour, M a few hours, L a day or more.

### A. Needs Harald (nothing else moves these)
- ⬜ **Switch DockDock on in Enhetskontroll og datatilgang.** Until then: no badges, no window list in right-click menus, Vorssaint windows still go behind the dock. S
- ❓ **Full screen still shows the dock?** Which app, which display, was the dock always visible or only on hover? `log stream --predicate 'subsystem == "app.dockdock.mac" AND category == "fullscreen"'` shows what DockDock detects.
- ❓ **"When you hover over widgets"** (message cut off): what appears on top of things? Name label, popover, or something else?
- ❓ **"Oppdater readme'en og …"** was cut off: what was the rest?
- ❓ **Extra Brightness** question from the first round was never answered.
- ❓ The old Havn checkout has an uncommitted, superseded `WorkAIWidgets.swift`: delete it?

### B. Ship 2.2
1. ⬜ Commit this round (Settings cleanup, menus, updater, full screen) in logical pieces. S
2. ⬜ Bump `Resources/Info.plist` to 2.2 / build 7, run `Tools/release.sh` (adds `auto_updates true` to the cask). S
3. ⬜ **Prove the updater swap**: the installed 2.1 should find 2.2, verify, replace itself and relaunch with Accessibility still granted. M
4. ⬜ Release notes template in `release.sh` (what's new, upgrade note, SHA) instead of by hand. S
5. ⬜ `CHANGELOG.md`, so "What's new" in the update alert has a stable source. S

### C. Right-click menus (macOS-like, with our tweaks)
1. 🟡 Menu opens beside the icon, away from the edge; Options ▸, Hide/Quit with ⌥ alternates; window list at the top.
2. ⬜ **Check by hand** on all four edges, on the second display, with magnified icons, with Control-click. M
3. ⬜ App-provided items (New Window, recent files, VS Code's "New Window"): read them from the app's menu bar over Accessibility. L
4. ⬜ Window list: thumbnails or a ◆ for minimised and a ✓ for the front window, like macOS. M
5. ⬜ Keep-in-Dock toggle for running apps shows the right state straight after adding. S

### D. Full screen and windows
1. 🟡 Dock needs 0.5 s against the edge in full screen; menu bar that stays visible is now detected; detection is logged.
2. ⬜ Test matrix: video in Safari, a Keynote slideshow, a borderless game, Stage Manager, a second display. M
3. ⬜ Per-dock option: "Hide in full screen" (default on). S
4. ⬜ Keep-windows-clear: left/right docks, Stage Manager, per-app exclusions. M
5. ⬜ Check that Vorssaint-snapped windows stop above the dock once Accessibility is on. S

### E. Updates
1. 🟡 Daily check, signature and checksum verification, Check Now, skip version.
2. ⬜ Keep the previous app as `DockDock.app.previous` for one launch, so a bad update can be rolled back. M
3. ⬜ "What's new" after an update. S
4. ⬜ Back off when GitHub rate-limits (ETag / `If-None-Match`). S
5. ⬜ Developer ID signing and notarization, so first install doesn't need Open Anyway (needs a paid Apple developer account). L

### F. Settings
1. ✅ One home for every setting; General page reordered; Content page slimmed.
2. ⬜ Search field in Settings. M
3. ✅ First-run checklist: permissions with a status per item (Accessibility, Screen Recording, Calendars). M
4. ⬜ Export and import a Profile or a whole setup as a file. M
5. ⬜ Snapshot of every page in `--selftest` so layout regressions show up. M

### G. Tests and tooling
1. ✅ Self-test skips frame-loop checks on a locked screen instead of failing.
2. ✅ GitHub Actions: build and self-test on a macOS runner (ad-hoc signed). M
3. ⬜ Menu placement test through a real popUp on a test panel, not only the math. M
4. ⬜ Self-test for the updater swap with a fake release served from a local folder. M
5. ⬜ Rename leftovers from "Havn" (`HAVN_SUPPORT_DIR`, folder names, old support dir) after migration. S

### H. Widgets (carried over from round 2)
1. ⬜ CPU temperature. M
2. ⬜ Spotify / Music queue. M
3. ⬜ Screen recorder. L
4. ⬜ Global shortcut for Mic Mute. S
5. ⬜ Outlook: reply/open from the agenda popover. M

### I. Performance and polish
1. ⬜ Measure idle CPU and wakeups with two docks (frame loop, `FullScreenWatch` timer, badge polling). M
2. ⬜ Pause the frame loop while a dock is hidden and the pointer is away. M
3. ⬜ Reduce-motion and Increase-contrast support. M
4. ⬜ VoiceOver labels on dock items. M
5. ⬜ README screenshots for the new Settings and menus. S

### J. Ideas, not committed
- Hover previews for folders (like stacks) · per-display Profiles · Shortcuts integration (run a Shortcut from a widget) · menu bar item for widgets.

---

## Round 1–2 (6 Dec 2026, DockDock 2.0, build 5)

Requested 6 Dec 2026. First round landed 6 Dec 2026 (DockDock 2.0, build 5) – status per item below.

**Needs a hands-on check on the real Mac:** dragging in Edit Dock, the Dock Map and jiggle mode, Esc/click-outside ending jiggle mode, live window previews, and the new widgets' real actions (Mic Mute, switching sound devices, Show Desktop, ejecting, switching keyboard layout, the speed test, Join on a real Teams invite)
(needs Screen Recording for thumbnails), Bluetooth batteries and the crypto ticker (only tested with sample data).

## 1. Window preview on hover — ✅ landed (settings: on/off, delay)
- Hovering over a running app for more than 1 second shows a preview of its open windows (thumbnails) above the icon.
- Click a thumbnail to bring that window to the front; maybe close/minimise buttons on each.
- The delay (default 1 s) and on/off are settings.
- Thumbnails need ScreenCaptureKit and Screen Recording permission; window list and focusing via Accessibility (already granted for badges).

## 2. Many more widgets — ✅ 18 more landed: month calendar, time zones, sun times, to-do, quote of the day, crypto, Shortcuts, uptime, Bluetooth batteries; then (from One Switch, MeetingBar, the Windows taskbar, KDE/iStat panels) Mic Mute, Sound Devices, Show Desktop, Eject, Keyboard Layout, Calculator, Snippets, QR Code, Internet Speed, plus a Join button on Next Meeting for Teams/Zoom/Meet links
- 37 add-on widgets + 17 built-in today, with a new Controls category (Volume, Dark Mode, Keep Awake, Quick Actions moved there). Still open: CPU temperature, Spotify/Music queue, screen recorder, a global shortcut for Mic Mute.

## 3. Much more control over looks and behaviour (per dock) — ✅ mostly landed (hover effect wave/zoom/lift/none, wave width, speed, indicator style, bounce, show animation, per-icon tint and label, icon shape Original/Rounded/Circle, icon shadow None/Soft/Strong/Glow, reflection, per-icon saturation and brightness)
- Hover effect: wave (today), single-icon zoom, lift, none; wave width, maximum size, animation speed/springiness.
- Icon colours: per-dock tint (exists as icon mode) plus per-icon colour, saturation, brightness, corner style, shadow, reflection.
- Spacing, padding, corner radius, background blur/opacity, border, indicator style for running apps.
- Animation options: bounce on launch, hide/show transition style and speed.

## 4. Visual edit mode in Settings — ✅ landed as the Edit Dock page; open: drag edges to resize
- A live, editable copy of a real dock inside Settings that reflects the dock's current state (items, theme, size, running apps, badges).
- Edit creatively: drag items to reorder, drop widgets in from a gallery, click an item to change its colour/size/label, drag the edges to resize, change theme on the fly. Changes apply to the real dock immediately.

## 5. Edit mode for all docks at once — ✅ Dock Map on the Docks page, and on-screen jiggle mode (⌃⌥⌘E, menu bar, right-click, Settings → Docks)
- A screen map showing every display and every dock on it; drag docks between edges and displays, resize them, toggle them, add new ones.
- Optionally an on-screen edit mode (like "jiggle mode") on the real docks themselves.

## 6. Dock sizes and orientation — ✅ landed (size presets, left/right vertical docks)
- Distinct size presets per dock (small / medium / large / custom) in addition to the icon-size slider.
- Vertical docks on the left or right screen edge (magnification, labels, popovers, profile strip and floating mode must all work vertically).

## 7. More
- Anything else in the same spirit that makes the docks more configurable.
