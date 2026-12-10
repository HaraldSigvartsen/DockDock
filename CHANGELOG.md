# Changelog

Each release's section is used as its GitHub release notes and in the update alert, so the first lines should be
the ones people read. `Tools/release.sh` takes the section for the version in `Resources/Info.plist`.

## Unreleased

- **Recents in an app's menu.** Right-click an app in the dock and its menu lists up to 8 documents it opened recently (from the list macOS keeps per app), with file icons; click one to open it in that app. Apps without a list, or a Mac that won't let us read it, just show the menu as before. Shown for running apps for now.
- **Profile buttons no longer run off-screen on a side dock.** On a dock at the left or right edge the profile switcher was one long row, wider than the dock's narrow window, so with many profiles half of it ended up off the screen. It now stacks the buttons in a column and cuts very long names to fit.
- **A widget gallery window.** The + button, **Open Widget Gallery…** in the menu bar icon, the dock's right-click menu (Add to Dock ▸ Widget) and **Settings → Content** now open a proper window instead of a small popover: a sidebar with All, Added to this dock, New (the 23 newest) and the six categories with counts, a search that matches name, category and keywords, and a grid of large cards that each draw the widget's real tile from sample data on a backdrop in the dock's own theme. Every widget has a one-line description. Click a card for its popover, what it needs (Calendars, Full Disk Access, the internet …) and **Add to <dock>**, with a dock picker if you have several. Double-click or **Add** adds it; ⌘F searches, arrows move, Return adds, Esc closes. The window remembers its size. Previews run no timers, polling or prompts. Dragging a card onto a dock is not in yet.
- **A new README.** It now reads like a landing page: hero image, feature cards, widget and theme galleries, a permissions table, FAQ and a comparison. The README images are drawn by `--snapshot-readme` with a designed wallpaper, and there is a new window-preview picture.
- **Idle stays idle.** The docks' frame loop used to run at the display's refresh rate even with the pointer far away (two docks: 240 frames a second, about 3 % of a core). It now sleeps after 0.3 s without movement and wakes on any pointer event or change. Hidden docks no longer redraw widgets: CPU and RAM bars, volume, Now Playing and the clock-style widgets only poll or tick while a dock is showing, and the CPU/RAM monitor only redraws when a whole percent changes. Accessibility is no longer polled every 3 s once it is on. Nothing looks different. A new self-test measures two idle docks and fails above 2 frames a second or 2 % of a core.

- **New app icon and menu bar icon.** Two docks, one in front of the other, drawn flat in three colours on a deep blue squircle, instead of the old glossy gradient. The menu bar icon is the same two bars as a template image, so it follows light and dark menu bars. The update dot sits on it as before.
- **Make your own themes.** **Settings → Theme → New Theme** opens an editor with a live preview of your dock over a light, dark or colourful desktop, and every look setting in one place: background, text, border, corner radius, shadows, icons (style, tint, saturation, brightness, shape, reflection), running-indicator colour and accent (which also colours the menu bar update dot). Name, duplicate, rename, delete (with confirmation) and reset to where you started. **Export…** saves a theme as a `.dockdocktheme` file; **Import…** or dropping a file on the Theme page adds it as a new theme without overwriting anything. Built-in themes can only be duplicated.
- **Window previews: close, minimise, middle-click.** Hover a thumbnail for a red close and a yellow minimise button, or middle-click it to close that window. Minimised windows are listed last, dimmed and marked Minimised; click one to bring it back. The list updates in place, and the preview closes when no windows are left. The buttons need Accessibility; without it previews work as before.
- **Right-click menus sit right above the icon.** The menu checks where it really landed and moves to the right spot, and follows a theme's light or dark text.
- **No wave over widgets.** Hovering a widget no longer makes the icons around it grow in a wave; the wave eases away.
- **The update dot uses your theme's accent colour** instead of always being red.

- **Hide when a window covers it.** A new choice under **Settings → Dock → When the Dock is shown**, next to Always visible and Auto-hide. The dock stays up until an ordinary window reaches it, slides away like an auto-hidden dock, and comes back 0.3 s after the window has moved off. Resting the pointer at the screen edge still shows it. The window list is only read (4 times a second) while a dock uses this mode.

- **Folders are stacks.** A folder in the dock opens as a fan (icons rising from the tile, bottom dock only), a grid or a compact list, or Automatic: a fan for a few items, a grid for many. Sort by Name, Date Added, Date Modified, Date Created or Kind. Click an item to open it, ⌥ or ⌘-click to show it in Finder. Folders list at most 60 items, then "N more in Finder", and end with **Open in Finder**. Each folder keeps its own choices: right-click ▸ Options ▸ Display as / Sort by, or Settings ▸ Content.
- **Get set up.** The first time DockDock starts, Settings opens on General with a short checklist: Accessibility, notifications for update alerts, open at login and hiding the macOS Dock. Each row shows whether it is on, what it unlocks and what still works without it, and has one button that opens the right place. The card stays at the top of General while anything is off and shrinks to "All set" when everything is on; it never pops up again by itself. It replaces the old Permissions card and the Accessibility prompt at launch.

- **Keyboard access.** <kbd>⌃⌥D</kbd> puts the keyboard on the Dock under the pointer, like <kbd>⌃Fn A</kbd> on the macOS Dock: ← → move a ring along the icons (↑ ↓ on a side Dock) and magnify the one it is on, Return or Space opens it, ↑ opens its menu (↓ on a top Dock), typing a name jumps to it, Esc or a click elsewhere leaves. An auto-hidden Dock stays out while you use it. Turn it off or record another shortcut under **Settings → Shortcuts**.

- **23 new widgets, none needing a permission.** Battery Health (health, cycles), CPU Cores (load per core), Memory (pressure and breakdown), Thermal State (with Low Power Mode) and Volumes (free space per disk), plus Wi-Fi (signal and speed; the network name needs Location, which we don't ask for), VPN (shows and switches the VPNs set up in System Settings), Local IP (click to copy), Top Processes, About This Mac, Time Machine (last backup, Back Up Now) and Sleep & Screen Saver. They only measure while they're on screen. The full list of what macOS and CoolDock offer, and what we have, is in `docs/WIDGETS.md`. Also Hidden Files and Desktop Icons toggles (they restart Finder), Dice & Coin (3d6+2 notation), Generators (UUID, password that stays out of clipboard history, lorem ipsum, Unix time) and Text Tools (plain text, case, trim, sort lines on the clipboard). Plus Week Number, Moon Phase, Mac Tips (a keyboard shortcut a day), Counter, Eye Break (20-20-20 reminder) and Focus (shows the current Focus; macOS only lets apps with Full Disk Access read it, so without it the tile says so and links to the setting).

## 2.3

- **Update notifications.** When a new version is out, DockDock shows a notification with an **Install and Relaunch** button, once per version. Click the notification for the release notes. The menu bar icon gets a red dot, and the menu starts with **Update to DockDock …**, until you've updated. Without notification permission you get the alert instead.

Upgrading from 2.2: DockDock offers the update itself. If you'd rather do it by hand: **Settings → About DockDock → Check Now**, or `brew upgrade --cask dockdock`.

## 2.2

- **DockDock updates itself.** It checks GitHub once a day and offers new versions: Install and Relaunch, Later or Skip This Version. An update is only installed when its checksum matches and it's signed with the same certificate as the copy you're running, so your permissions stay. Check by hand under **Settings → About DockDock** or from the menu bar icon.
- **Right-click menus like the macOS Dock.** The menu opens just above the icon instead of under the pointer. It lists the app's open windows (needs Accessibility), then Options ▸ with Keep in Dock and Show in Finder, then Show, Close All Windows, Hide and Quit. Hold ⌥ for Hide Others and Force Quit. Folders and the dock itself got the same layout.
- **A tidier Settings window.** Every setting now lives in one place: Docks, Content, Layout, Theme, General, Shortcuts and About. Profile choice is in the bar above the editor, which can also delete a Profile. The Docks page is the map and the list.
- **Full screen.** A dock in full screen only slides in when the pointer rests against the screen edge for half a second, like the macOS Dock, so reaching for a video's controls doesn't bring it over them. Full screen is also recognised when the menu bar is set to stay visible.

Upgrading from 2.1: install 2.2 once (`brew upgrade --cask dockdock`, or download it below). From then on DockDock updates itself. 2.2 is signed like 2.1, so macOS keeps the permissions you granted.

## 2.1

- **Windows stay clear of the dock.** While a dock is always visible at a screen edge, windows you maximise or snap to that edge end just before it. Needs Accessibility.
- **Docks step aside in full screen**, the way the macOS Dock does.
- **Outlook widget** with the week's meetings, **Homebrew** install, and every release signed with the same certificate.

## 2.0

Window previews, 18 more widgets, per-dock looks, the Edit Dock page, the Dock Map, on-screen edit mode and vertical docks.
