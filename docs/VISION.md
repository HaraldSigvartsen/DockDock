# DockDock – target picture (9 Dec 2026)

**One sentence:** DockDock is what the macOS Dock would be if Apple let you keep everything you like about it and
change everything else: it behaves like the original in every small way people have in their fingers, and then adds
several docks, live widgets, window previews and looks of your own.

**Rule of thumb for every decision:** copy macOS's behaviour first, then add our tweak on top. If a user can't tell
DockDock from the Dock until they open Settings or right-click a widget, we got the base right.

Sources for the comparisons are listed at the end. Most of them are reviews and listing pages, so prices and feature
counts are *as reported there*, not verified on the vendors' own pages.

---

## 1. Where we want to be (the picture)

A Mac user installs DockDock with one command or one download. Within a minute:

1. The macOS Dock is gone and DockDock's dock sits in its place. Icons magnify, bounce, show badges and progress, open
   menus above them, hold folders as stacks, and step aside in full screen, exactly as they're used to.
2. A second dock on the left of the external display shows their calendar, Now Playing, mail count and quick actions.
   A Work profile and an Evening profile swap with a swipe.
3. Hovering an app shows its windows. Windows that are snapped to the edge stop above the dock.
4. It looks like it belongs to the system (Liquid Glass) or like something entirely their own.
5. It updates itself, tells them when it did, never nags, never asks for a permission before the feature that needs it,
   and never leaves the Mac without a Dock, even after a crash.

Three promises that never bend: **it's fast** (idle near 0 % CPU), **it's safe** (signed updates, optional permissions,
nothing leaves the Mac), **it's recoverable** (the macOS Dock always comes back).

---

## 2. How others solve it, and what we take from each

### macOS Dock (the original: our base layer)

What people have in their fingers, and what we must match:

| Behaviour | Status in DockDock |
| --- | --- |
| Right-click menu: app windows, Options ▸ (Keep in Dock, Show in Finder), Hide, Quit | 🟡 2.2: layout done, window list needs Accessibility |
| Hold ⌥ for Force Quit (and Hide Others) | ✅ 2.2 |
| Folders as stacks: fan, grid or list, sorting, "Open in Finder" | ✅ 2.4 (fan needs the dock at the bottom) |
| Keyboard access (⌃Fn A, arrows, ↑ for the menu, type to select) | ⬜ |
| Recent items per app | ⬜ |
| Progress and bounce while launching, badges incl. counts | 🟡 bounce and badges, no progress |
| Drag an item out to remove it (poof), drag files onto an app | ✅ remove, ⬜ poof, 🟡 drop onto apps |
| Spring-loaded folders, drop to open | ⬜ |
| Hide in full screen, slide in at the edge after a short rest | 🟡 2.3, needs a full test matrix |
| Show on all displays, or only where the pointer is | ✅ per dock |
| Minimise effects, minimised windows to the right of the divider | ⬜ |
| Recents / "Show Recents" section, open apps divider | 🟡 divider only |

The reported Tahoe change that a hidden app's menu lists its windows under Recents is worth copying exactly.

### CoolDock (our closest cousin: widgets as a dock)

- Runs **beside** the macOS Dock as a second dock made of live widgets, apps, folders, bookmarks and quick actions.
- Reports vary on the widget count; one listing says 160+. Business widgets (Shopify, Plausible) need third-party accounts.
- One-time price (reported ≈ $14.99 per year-licence, lifetime option with one year of updates), 14-day refund.
- Permission prompts only appear for the widgets you turn on.

**Our position:** we have 50+ widgets, several docks, profiles and themes, and we are free and open source. We lose on
widget count and on *business/service* widgets. We win on being a full dock replacement, on multi-display, and on
trust (open source, signed updates). **Take:** a widget catalogue that grows faster (see §3, pillar C), permission
prompts only on first use of a widget (we already do this), a gallery that shows live previews.

### Window-first replacements (DockDoor, uBar, ActiveDock, boringBar)

- **DockDoor:** adds window previews on hover and a Cmd+Tab with thumbnails on top of the existing Dock; free, open
  source. No replacement, no folders.
- **uBar / boringBar:** a Windows-style taskbar. Windows grouped per app or per desktop, previews, one-click desktop
  switching, multiple monitors (boringBar), perpetual licence ≈ $30–40.
- **ActiveDock:** a themable Dock with global shortcuts, drag and drop, Show Desktop. Reported as slow to update.

**Take:** window grouping *per Space/desktop*, minimised windows in the dock, preview click-through (close, minimise),
a ⌘⇥-style switcher with thumbnails, and a "taskbar mode" preset that turns on all of it for people who miss Windows.

### Linux docks (Dash to Dock, Plank, Latte)

- Dash to Dock added a dock **on every monitor** and an all-windows picker; Plank's multi-monitor story stays weak and
  it can't sit on the edge between two screens; Latte shows docks over a full-screen app on another display.

**Take:** what *not* to do. Multi-display is the place where docks fail, and where DockDock already has a lead. Test
every dock behaviour with two displays, mixed scales, a notch and full screen on one of them. Intellihide (hide when a
window overlaps) is the one Linux idea we don't have: **"hide when a window would cover it"** as a visibility mode.

### Windows taskbar (reference only)

Jump lists, progress bars on the icon, taskbar badges, grouping with labels, "show desktop" corner. **Take:** progress
on icons (downloads, builds), recent files per app, labels next to icons as an option.

---

## 3. The picture, in pillars

Each pillar has a *now*, a *next* (2.x) and a *later* (3.0).

### A. Feels like macOS
- **Now:** magnification, bounce, badges, menus above icons, ⌥ alternates, full-screen behaviour.
- **Next:** stacks (fan, grid, list), keyboard navigation, Recents per app, drag onto an icon to open the file with it,
  spring-loaded folders, progress ring on the icon, minimised windows, a poof when dragging out.
- **Later:** read an app's own Dock menu items (New Window, recent documents) through its menu bar; a "Mission Control
  aware" dock that follows Spaces; match the system's accessibility settings (reduce motion, increase contrast, VoiceOver).

### B. Windows
- **Now:** hover previews, keep windows clear of an always-visible dock.
- **Next:** previews with close and minimise buttons, grouping per Space, ⌘⇥ switcher with thumbnails, per-app
  exclusions for the clearance, "hide when covered" visibility, Stage Manager awareness.
- **Later:** window actions from the dock (snap left or right, move to display), a taskbar preset.

### C. Widgets
- **Now:** 50+ widgets in 6 categories, Outlook and AI Agents, popovers.
- **Next:** a widget gallery with live previews, per-widget settings page, 20 more widgets (CPU temperature, Music
  queue, screen recorder, clipboard history upgrade, Focus mode, Wi-Fi, VPN, weather radar), and a Mic Mute shortcut.
- **Later:** widgets written by others: a small manifest plus a script or Shortcut ("run this and show the result"),
  and a share format for a whole dock so people can post their setups.

### D. Many docks, many displays
- **Now:** several docks per display, profiles, dock map, jiggle edit mode.
- **Next:** per-display and per-Space profiles, dock per full-screen exception, a "presentation" profile that turns on
  when a display mirror starts, tested matrix of displays and notch.
- **Later:** docks that follow the pointer across displays and docks that morph (compact on battery, full when docked).

### E. Looks
- **Now:** presets, custom themes, icon styles, shapes, reflection.
- **Next:** Liquid Glass tuned to the system's own, icon packs, per-app icon replacement, theme import and export, light
  and dark variants that follow the system.
- **Later:** animated themes, wallpaper-aware tint.

### F. Trust and everyday quality
- **Now:** signed, self-updating from GitHub with checksum, notification and a red dot, Homebrew cask, always recoverable.
- **Next:** Developer ID signing and notarization (no "Open Anyway"), first-run checklist for permissions, a
  rollback copy after an update, release notes inside the app, crash reporter that stays on the Mac, CI that builds
  and self-tests every commit, idle CPU and wakeup budget in the self-test.
- **Later:** stay on GitHub and Homebrew; no App Store, since the dock needs permissions the sandbox doesn't allow.

### G. Community
- **Next:** README with real screenshots, a docs site for widgets and themes, issue templates, a short "why DockDock"
  page next to the comparison table.
- **Later:** widget and theme gallery contributed by others.

---

## 4. Principles for decisions

1. **macOS first.** If macOS has a behaviour, copy it before inventing one. Deviate only with a reason a user can name.
2. **Our tweak is optional.** Anything beyond the original has an off switch and a sensible default.
3. **One place per setting.** Every setting lives on exactly one page (see Settings in 2.2).
4. **Permissions are earned.** Ask at first use, explain why, work without it, never nag.
5. **Fast by default.** Frame loop only while something moves; every feature has a CPU budget.
6. **Never trap the user.** The macOS Dock comes back on quit, crash and uninstall.
7. **Tested on two displays.** Anything about position, visibility or windows is checked on a notched laptop display
   and an external one, with full screen on each.

## 5. Non-goals

A launcher or window manager of its own, a store, telemetry, an account, anything that sends the user's data off the Mac.

## 6. How we'll know (success measures)

- Idle CPU below 1 % and no wakeups while nothing moves, measured with two docks.
- A new user gets from install to a working dock in under 2 minutes with no manual permission steps for the basics.
- Every item in the macOS table above is ✅ or has a written reason.
- Zero reports of "my Dock didn't come back".
- 90 % of updates install from the in-app prompt without a download by hand.

## 7. Open questions for Harald

1. Is it free forever, or do we want a paid tier for widgets that need services (CoolDock sells a licence)?
2. Do we want Developer ID signing and notarization (needs a paid Apple developer account)?
3. Do we accept widgets written by others (scripts), or keep the widget set curated?
4. Taskbar mode (Windows-style) as a preset: yes or no?
5. Which of A–G first? Suggested order: A (stacks and keyboard), F (notarization and CI), B (preview buttons), C (gallery).

---

## Sources

- CoolDock: [Product Hunt](https://www.producthunt.com/products/cooldock), [Gappsy](https://www.gappsy.com/tools/cooldock/), [Toolradar](https://toolradar.com/tools/cooldock), [AlternativeTo](https://alternativeto.net/software/cooldock/about/)
- Dock replacements: [DEV Community: best Dock apps 2026](https://dev.to/appish/best-dock-apps-for-mac-whats-actually-worth-installing-in-2026-57em), [uBar alternatives](https://dev.to/appish/ubar-alternative-for-mac-better-dock-replacements-worth-considering-5c1), [boringBar on AlternativeTo](https://alternativeto.net/software/boringbar/), [ActiveDock 2 alternatives](https://alternativeto.net/software/activedock)
- macOS Dock behaviour: [Apple HIG: Dock menus](https://developer.apple.com/design/human-interface-guidelines/dock-menus.md), [MacMost: Dock menus](https://macmost.com/get-the-most-from-the-mac-dock-with-dock-menus.html), [TidBITS: Dominate the Dock](https://tidbits.com/2017/03/06/macos-hidden-treasures-dominate-the-dock/), [Macworld: stacks and Dock tips](https://www.macworld.com/article/2915171/8-mac-settings-and-features-youre-not-using-but-should.html), [Apple: Desktop & Dock settings](https://support.apple.com/guide/mac-help/mchlp1119)
- Linux docks and multi-monitor: [OMG! Ubuntu: Dash to Dock multi-monitor](https://www.omgubuntu.co.uk/2017/06/dash-dock-picks-multi-monitor-improvements/amp), [Plank multi-monitor request](https://bugs.launchpad.net/plank/+bug/1259816), [Latte fullscreen on second display](https://invent.kde.org/plasma/latte-dock/-/issues/72), [Mac multi-monitor Dock behaviour](https://dev.to/appish/mac-multiple-monitor-setup-why-your-dock-behaves-weird-and-how-to-fix-it-4p6e)
