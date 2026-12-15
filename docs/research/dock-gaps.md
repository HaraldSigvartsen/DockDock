# What other docks have that DockDock lacks (15 Dec 2026)

Task: from the public feature lists, changelogs and reviews of Cool Dock, uBar, ActiveDock, Dockey, DockDoor, HyperDock and the
macOS Dock (Sequoia and Tahoe), list what people ask for and DockDock lacks, ranked by demand times effort. Settings polish
(sticky preview) and new popular-app widgets belong to other agents and are left out.

**Evidence, and its limits.** Read on 15 Dec 2026: the [DockDoor changelog](https://dockdoor.net/CHANGELOG.html) (the best
source: every release names what changed and sometimes who asked), the ActiveDock changelog and listings
([Softpedia](https://mac.softpedia.com/progChangelog/ActiveDock-Changelog-142787.html), [MacTech](https://www.mactech.com/2020/08/10/activedock-2-for-macos-adds-new-drag-and-drop-features-more)),
HyperDock's [App Store page and changelog](https://apps.apple.com/us/app/hyperdock/id449830122), uBar's
[App Store page](https://apps.apple.com/us/app/ubar-3/id1073691121?mt=12) and reviews, Product Hunt pages for Dockey and DockFix, a
r/macapps post mirrored on Telegram about DockDoor Pro, Apple Community threads about the Tahoe Dock and Apps panel, and our own earlier
read of Cool Dock's changelog and public roadmap ([cooldock-features.md](cooldock-features.md)). **Not reachable:** actual Reddit threads
(search returned only mirrors), uBar's and Cool Dock's own sites in this session (403/404), Dockey beyond its listing. "Demand" is therefore
an estimate from how many of these products ship the feature, whether it was credited to a user request, and how often it appears in
reviews and Apple Community complaints; it is not a vote count. Treat the order as judgement, not measurement.

**Columns.** Demand: how many of the products above have it, plus any user signal (H high, M medium, L low). Effort: S under an hour,
M a few hours, L a day or more. Offline and no new permission: can it be built without a network call and without asking macOS for
anything new (Accessibility, Screen Recording, Automation count as new unless DockDock already asks for them optionally)?

| # | Gap | Who has it, and the signal | Demand | Effort | Offline, no new permission? | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | **Export and import all settings** (docks, profiles, themes) as one file | DockDoor 1.41 (JSON backup), Cool Dock (export, import, restore with preview), our own BACKLOG F4 and "share a dock as a file" | H | S-M | yes | **built in this change** (menu bar: Back Up / Restore Settings) |
| 2 | **Blank space between items** (no line) to group apps | macOS Dock (the well-known `spacer-tile` Terminal trick, still no UI in Tahoe), Cool Dock spaces, DockFix 3.5 spacers | H | S | yes | **built in this change** (Add Space in the dock menu and the editor's separator) |
| 3 | Hide or exclude one running app from the dock | DockDoor Pro (a reviewer calls it something Apple won't add), ActiveDock "hide or exclude individual apps", Cool Dock hides running apps | M-H | S-M | yes | next candidate |
| 4 | Click restores minimised windows; minimised windows as tiles | macOS Dock, Cool Dock (fixed three times in 2.2.x), HyperDock previews list minimised windows | H | L | no: Accessibility (already optional) | ROADMAP 3.1 #2 |
| 5 | Preview only while holding a modifier, or on middle-click | DockDoor 1.39.5 (hover, middle-click or modifier), Cool Dock | M | S | yes (reads modifier state only) | open |
| 6 | Running-app indicator size and colour | ActiveDock (size, colour, hide), DockDoor 1.40.2 dots | M | S | yes | open |
| 7 | Per-app badge on/off (and a dot instead of a number) | macOS (per-app badges in Notifications settings), Cool Dock ("Discord-style" dot) | M | S-M | yes | open (global switch only today) |
| 8 | Quit an app when its last window closes (optionally for chosen apps) | DockDoor 1.32 and 1.42.3 | M | M | no: Accessibility | open |
| 9 | Scroll over an icon: cycle or minimise its windows | HyperDock (scroll on preview to minimise, on title bar to zoom or move), DockDoor 1.35 | M | M | no: Accessibility for the window part | open |
| 10 | Folder colour or custom folder icon | Cool Dock (11 presets and custom), macOS Apple Community threads about Tahoe folder glyphs | M | S-M | yes | open |
| 11 | Copy a dock to every display in one switch | Cool Dock Screens pane | M | S-M | yes | open (each dock picks a display today) |
| 12 | Icon size per dock section (pinned, running, widgets) | uBar (taskbar sizes), user request from this project | M | M | yes | open: touches the fit maths |
| 13 | Layout scenarios first on the Layout page ("Swap at the bottom", "Replace the macOS Dock") | Cool Dock | M | M | yes | settings agent's area |
| 14 | Solid background switch and Increase Contrast pass | Cool Dock, macOS Reduce Transparency | M | S-M | yes | open |
| 15 | Profile triggers from Shortcuts and Focus | Cool Dock (links, Shortcuts actions, Focus filters) | M | S | yes | **already covered** by `dockdock://profile/<name>` (use Shortcuts "Open URL") |
| 16 | Spring-loaded folders, drop a file on an app icon to open it with that app | macOS Dock, ActiveDock 2 (drag and drop) | H | M | yes | ROADMAP 3.1 #3 |
| 17 | Folder previews on hover | DockDoor 1.39 | L-M | M | yes | open |
| 18 | Media controls for any audio app, not only Music and Spotify | DockDoor 1.33 | M | M | no: Automation per app, or a private API | open; Now Playing covers Music and Spotify |
| 19 | Window switcher (Cmd+Tab style) with search | DockDoor 1.23 and 1.25, 1.34 (H J K L) | M | L | no: Accessibility and Screen Recording | BACKLOG L4 |
| 20 | Trackpad gestures on title bars, icons and the menu bar | DockDoor 1.41, 1.40.5 | L-M | L | no: Accessibility and event taps | not planned |
| 21 | Pin a window as its own tile | Cool Dock | M | L | no: Accessibility and Screen Recording | not planned |
| 22 | Live (moving) window previews | DockDoor 1.28 and Pro 1.9.4, off by default | L-M | L | no: Screen Recording | not planned |
| 23 | App-specific menu commands (New Window, Incognito, browser profiles, recent events) | Cool Dock, HyperDock (Calendar events on hover) | M | L | no: Accessibility or per-app Automation | BACKLOG C3 |
| 24 | Space number badges and "bring windows to this Space" | DockDoor 1.39 and 1.40.2 | L | M | no: private Spaces API and Accessibility | not planned |
| 25 | Shake to minimise others (Aero Shake) | DockDoor 1.6 | L | M | no: Accessibility | not planned |

## Ranking, in words

Demand times effort puts three at the top because they are cheap, need nothing from macOS and keep coming up: **settings backup and
restore** (#1), **blank space** (#2) and **hide a running app** (#3). #5, #6 and #7 follow (each under an hour or two, each a copy of
something two or three products already ship). The expensive rows (#4, #19, #21 to #23) are where the demand is real but each needs
Accessibility or Screen Recording and live checking per app, so they stay on the roadmap rather than being built blind.

## Built in this change

* **#2 Blank space.** A separator item can now be a blank gap instead of a line (`config["gap"] = "1"`): right-click any
  separator and choose Make Blank Space, or add one from the dock menu. It is a separator under the hood, so every old config
  and every code path that knows separators (editor, drag, drop, jiggle mode) keeps working.
* **#1 Back up and restore settings.** Menu bar icon: Back Up Settings… writes the whole config to a JSON file you choose; Restore
  Settings… reads one, checks it, keeps a copy of what you had (`config.before-restore.json` next to the config) and applies it.
  Nothing leaves the Mac; no permission.
