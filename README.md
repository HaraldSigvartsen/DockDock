<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="DockDock app icon">
</p>

<h1 align="center">DockDock</h1>

<p align="center">
  <b>Docks that work the way you do.</b><br>
  A free, open-source dock for macOS. Run several docks at once, on any screen edge or floating anywhere,<br>
  and fill them with apps, folders and more than 50 widgets.
</p>

<p align="center">
  <a href="https://github.com/HaraldSigvartsen/DockDock/releases/latest"><img src="https://img.shields.io/github/v/release/HaraldSigvartsen/DockDock?style=flat-square&color=8b5cf6&label=download" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-1f2937?style=flat-square&logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-arm64-1f2937?style=flat-square" alt="Apple silicon">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift and SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-22c55e?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/HaraldSigvartsen/DockDock/releases/latest"><b>Download</b></a> ·
  <a href="#-widgets">Widgets</a> ·
  <a href="#-themes">Themes</a> ·
  <a href="#-install">Install</a> ·
  <a href="#-build-from-source">Build from source</a>
</p>

<br>

![A Mac desktop with three DockDock docks: a glass dock at the bottom with the Music icon magnified, a widget dock on the right edge and a floating dock in the top left](docs/images/hero.jpg)

## ✨ Highlights

| | |
| --- | --- |
| 🧩 **Several docks at once** | Put a dock on the bottom, top, left or right edge, or let it float anywhere. Each dock has its own display, size, theme and content. |
| 🎛️ **More than 50 widgets** | Clocks, calendars, Now Playing, battery, CPU and RAM, to-dos, timers, AI apps, quick controls and more. They live right in the dock. |
| 🎨 **Themes** | Liquid Glass, Midnight, Neon, Fjord, Sunset, Paper and others, or build your own from colours, glass, borders and icon styles. |
| 🔍 **Magnification that feels right** | Choose a wave, zoom or lift effect and set its width and speed. The dock grows around a fixed centre, so it never slides away from your pointer. |
| 🗂️ **Profiles** | Switch what a dock shows (for example Work, Focus or Evening) from the menu, by scrolling on the dock, or with <kbd>⌃⌥⌘1</kbd>–<kbd>9</kbd>. |
| 🪟 **Window previews and badges** | Hover over a running app to see its windows. Badges from your apps show up on their icons. |
| ✏️ **Edit in place** | Press <kbd>⌃⌥⌘E</kbd> and drag items around on the real dock, or use the Content page and the map on the Docks page in Settings. |
| 📐 **Windows stay clear** | While a dock is always visible at a screen edge, windows you maximise or snap to that edge, with the green button or a window manager, end just before it, like with the macOS Dock. A dock that only shows on hover leaves the whole screen to your windows. |
| 🎬 **Steps aside in full screen** | When an app goes full screen, a dock on that display hides, the way the macOS Dock does. Rest the pointer against the edge for a moment to bring it back. |
| 🪟 **Hide when a window covers it** | A visibility mode per dock, as in Dash to Dock: the dock stays up while nothing is in its way, slides away when a window reaches it and comes back a moment after the window has moved off. Resting the pointer at the edge still shows it. |
| 🖱️ **Menus like the macOS Dock** | Right-click an icon and its menu opens just above it: the app's open windows, Options for Keep in Dock and Show in Finder, then Hide and Quit. Hold <kbd>⌥</kbd> for Hide Others and Force Quit. |
| 📚 **Folders as stacks** | A folder opens as a fan (bottom dock), a grid or a list, or Automatic. Sort by name, date or kind; each folder remembers its own choices. Click to open, <kbd>⌥</kbd> or <kbd>⌘</kbd>-click to show in Finder. |
| 🔄 **Updates itself** | DockDock checks GitHub once a day and tells you with a notification, a red dot on its menu bar icon and a menu item. One click installs it, but only a download that's signed like the copy you're running. |
| 🫥 **Replace the macOS Dock** | Optional. DockDock hides the macOS Dock and brings it back when you turn the option off or quit. |

## 🎛️ Widgets

![Three rows of DockDock widgets: clocks, a month calendar, time zones and sun times; Now Playing, battery, CPU and RAM, storage, uptime, volume and dark mode; Pomodoro, timer, stopwatch, water, to-do, calculator and day progress](docs/images/widgets.jpg)

Add a widget from the menu bar icon, from Settings → Content, or by right-clicking a dock (Add to Dock). Many widgets open a
popover with more detail when you click them.

| | Widgets |
| --- | --- |
| 🕒 **Time & Calendar** | Clock · Analog Clock · Flip Clock · World Clock · Time Zones · Date · Month Calendar · Next Meeting · Weather · Sun Times · Timer · Countdown · Progress |
| ✅ **Productivity** | Pomodoro · Stopwatch · Drink Water · To-Do List · Reminders · Note · Snippets · Bookmarks · Shortcuts · Calculator · Dice & Coin · Generators · Quote of the Day · Crypto Ticker |
| 🎚️ **Controls** | Volume · Dark Mode · Keep Awake · Hidden Files · Desktop Icons · VPN · Sleep & Screen Saver · Mic Mute · Sound Devices · Keyboard Layout · Show Desktop · Eject · Quick Actions |
| 💻 **Mac** | Now Playing · Battery · Battery Health · CPU & RAM · CPU Cores · Memory · Thermal State · Top Processes · Storage · Volumes · Network · Wi-Fi · Local IP · Time Machine · About This Mac · Internet Speed · Uptime · Bluetooth Batteries · Color Picker · Screenshot |
| 📁 **Files & Content** | Trash · Clipboard · File Shelf · Recent File · Text Tools · Emoji · Converter · QR Code |
| 🤖 **Work & AI** | Outlook (unread mail, and the week's meetings in its popover) · AI Agents (your AI apps in one tile) · Ask AI |

## 🎨 Themes

![The same dock in six themes: Liquid Glass, Midnight, Neon, Fjord, Sunset and Paper](docs/images/themes.jpg)

Every dock has its own theme. Start from a preset and change the background, colours, border, corner radius,
icon style (original, tinted or monochrome), icon shape, shadow and reflection.

## 📦 Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask haraldsigvartsen/dockdock/dockdock
```

DockDock updates itself (Settings → About DockDock, or **Check for Updates…** in the menu bar icon), so
`brew upgrade` leaves it alone. DockDock isn't notarized by Apple, so the cask clears the quarantine flag after
installing and macOS opens it without asking.

Or install it by hand:

1. Download `DockDock-<version>.zip` from the [latest release](https://github.com/HaraldSigvartsen/DockDock/releases/latest).
2. Unzip it and move **DockDock.app** to your Applications folder.
3. Open it. DockDock isn't notarized by Apple, so macOS stops it the first time. Open
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You can also clear the
   quarantine flag in Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/DockDock.app
   ```

DockDock needs macOS 14 Sonoma or later on a Mac with Apple silicon.

## 🛠️ Build from source

You only need the Xcode Command Line Tools, not the full Xcode:

```bash
xcode-select --install
```

Then build and run:

```bash
./build.sh
open build/DockDock.app
```

macOS ties permissions to an app's signature. An ad hoc signed build gets a new signature every time, so macOS
forgets permissions such as Accessibility after each rebuild. Run `Tools/setup-signing.sh` once: it creates a
local code-signing certificate in its own keychain in `~/.dockdock-signing`, and `build.sh` then signs every
build with it, so permissions are kept. Without it, `build.sh` signs ad hoc.

To publish a release, raise `CFBundleShortVersionString` in `Resources/Info.plist`, commit, and run
`Tools/release.sh`. It builds and zips the app, creates the GitHub release and updates the Homebrew tap
([homebrew-dockdock](https://github.com/HaraldSigvartsen/homebrew-dockdock)). It asks before it publishes anything.

## ⌨️ Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| <kbd>⌃⌥⌘D</kbd> | Show or hide all docks |
| <kbd>⌃⌥⌘E</kbd> | Turn edit mode on or off |
| <kbd>⌃⌥D</kbd> | Keyboard access: arrows move along the dock, <kbd>Return</kbd> opens, <kbd>↑</kbd> opens the menu, type a name to jump to it, <kbd>Esc</kbd> leaves (the shortcut can be changed in Settings) |
| <kbd>⌃⌥⌘1</kbd>–<kbd>9</kbd> | Switch profile in the dock under the pointer (or the first dock) |

## 🔐 Permissions

Each permission is needed only for the features next to it. You can decline any of them, and the rest of
DockDock keeps working.

| Permission | Used for |
| --- | --- |
| Accessibility | Badges on app icons, the window list in window previews and right-click menus, and keeping windows clear of an always-visible dock |
| Screen Recording | Thumbnails in window previews |
| Calendars | The Next Meeting widget and the meetings in the Outlook widget |
| Reminders | The Reminders widget |
| Automation (Finder, System Events, Music, Spotify) | Trash, volume, dark mode and Now Playing |
| Desktop, Documents and Downloads folders | Showing the contents of folders you add to a dock |

> [!TIP]
> The Next Meeting and Outlook widgets read the calendars macOS knows about. Meetings the organiser cancelled are
> left out of Next Meeting and struck through in the Outlook agenda. To see Outlook or Exchange meetings, add the
> account under **System Settings → Internet Accounts** with Calendars turned on.

## 🫥 Replacing the macOS Dock

When **Replace the macOS Dock** is on, DockDock sets the macOS Dock to auto-hide with a very long delay. It puts
your earlier settings back when you turn the option off or quit DockDock. If DockDock ever stops without
restoring them, for example after a crash, run:

```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

If you normally keep the macOS Dock visible, also turn off **Automatically hide and show the Dock** in
System Settings → Desktop & Dock.

## 🧑‍💻 Development

- `Sources/` holds the app. `Sources/Widgets/` holds the add-on widgets, which are registered in
  `Sources/Widgets/WidgetRegistry.swift`.
- `Tools/make_icon.swift` draws the app icon during the build.
- Settings are stored in `~/Library/Application Support/DockDock/config.json`.
- **Self-test.** Runs the dock, profile, layout and widget checks against a throwaway settings folder, prints
  each result and exits with 0 or 1. It never changes the macOS Dock.

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --selftest
  ```

- **README images.** The pictures above are rendered by DockDock itself from a demo setup with Apple's own
  apps. To render them again:

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --snapshot-readme docs/images
  ```

- **Snapshots.** `--snapshot <png> [hoverFraction] [dockIndex]` renders a dock, and
  `--snapshot-settings <png> <page> [dockIndex]` renders a settings page. The pages are docks, editor, theme,
  dock, content, widgets, behavior, shortcuts and about.

Planned work is listed in [BACKLOG.md](BACKLOG.md). Issues and pull requests are welcome.

## 📄 License

MIT. See [LICENSE](LICENSE). DockDock is an independent project and is not affiliated with Apple.
