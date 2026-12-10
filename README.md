<p align="center">
  <img src="docs/images/icon.png" width="112" height="112" alt="DockDock app icon">
</p>

<h1 align="center">DockDock</h1>

<p align="center">
  <b>Your Dock, but yours.</b><br>
  A free, open-source dock for macOS. It acts like the Dock you know,<br>
  then adds several docks, live widgets, window previews and looks of your own.
</p>

<p align="center">
  <a href="https://github.com/HaraldSigvartsen/DockDock/releases/latest"><img src="https://img.shields.io/badge/Download-DockDock-8b5cf6?style=for-the-badge&logo=apple&logoColor=white" alt="Download DockDock"></a>
  &nbsp;
  <a href="#install"><img src="https://img.shields.io/badge/brew%20install-dockdock-FBB040?style=for-the-badge&logo=homebrew&logoColor=white" alt="Install with Homebrew"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/github/v/release/HaraldSigvartsen/DockDock?style=flat-square&color=8b5cf6&label=release" alt="Latest release">
  <img src="https://img.shields.io/badge/macOS-14%2B-1f2937?style=flat-square&logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-arm64-1f2937?style=flat-square" alt="Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-22c55e?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/images/hero.jpg" alt="A Mac desktop with three DockDock docks: a glass dock at the bottom with the Music icon magnified, a widget dock on the right edge and a floating dock in the top left" width="100%">
</p>

<p align="center">
  <a href="#why-dockdock">Why</a> ·
  <a href="#what-you-get">Features</a> ·
  <a href="#widgets">Widgets</a> ·
  <a href="#themes">Themes</a> ·
  <a href="#install">Install</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="#how-it-compares">Compare</a>
</p>

## Why DockDock

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>It feels like the Dock</h3>
      Icons magnify, bounce and show badges. Menus open above the icon. The dock steps aside in full screen.
    </td>
    <td width="33%" valign="top">
      <h3>It does more</h3>
      Run several docks at once. Fill them with apps, folders and more than 70 live widgets.
    </td>
    <td width="33%" valign="top">
      <h3>It stays out of the way</h3>
      Every extra has an off switch. Every permission is optional. When nothing moves, DockDock does nothing.
    </td>
  </tr>
</table>

## What you get

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>Widgets</h3>
      Clocks, calendars, Now Playing, battery, CPU and RAM, to-dos, timers and more. They live in the dock and many open a popover when you click them.
    </td>
    <td width="33%" valign="top">
      <h3>Themes</h3>
      Liquid Glass, Midnight, Neon, Fjord, Sunset, Paper and others. Or make your own in the theme editor, and export it as a file to share.
    </td>
    <td width="33%" valign="top">
      <h3>Several docks and displays</h3>
      Put a dock on the bottom, top, left or right edge, or let it float. Each dock has its own display, size, theme and content.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <h3>Window previews</h3>
      Hover a running app to see its windows. Click one to bring it forward. With Screen Recording allowed, each card shows a thumbnail.
    </td>
    <td width="33%" valign="top">
      <h3>macOS-style menus</h3>
      Right-click an icon and the menu opens just above it. Windows, Options, Hide and Quit. Hold <kbd>⌥</kbd> for Hide Others and Force Quit.
    </td>
    <td width="33%" valign="top">
      <h3>Updates itself</h3>
      DockDock checks GitHub once a day and tells you. One click installs it, but only a download signed like the copy you run.
    </td>
  </tr>
</table>

<details>
<summary><b>More that is in the box</b></summary>

<br>

| | |
| --- | --- |
| **Profiles** | Switch what a dock shows (Work, Focus, Evening) from the menu, by scrolling on the dock, or with <kbd>⌃⌥⌘1</kbd>–<kbd>9</kbd>. |
| **Magnification** | Choose a wave, zoom or lift effect and set its width and speed. The dock grows around a fixed centre, so it never slides away from your pointer. |
| **Edit in place** | Press <kbd>⌃⌥⌘E</kbd> and drag items around on the real dock. Or use the Content page and the map on the Docks page in Settings. |
| **Windows stay clear** | While a dock is always visible at a screen edge, no ordinary window rests behind it: maximised and snapped windows end just before it, new, restored or dragged windows are slid up out of it. A dock that only shows on hover leaves the whole screen to your windows. |
| **Full screen** | A display showing a full-screen app (native, Split View, a game or video player's own full screen) has no dock at all. Turn on Show Docks in full screen to let it slide in when the pointer rests at the edge. |
| **Folders as stacks** | A folder opens as a fan (bottom dock), a grid or a list, or Automatic. Sort by name, date or kind. Each folder remembers its own choices. |
| **Keyboard access** | <kbd>⌃⌥D</kbd> puts the keyboard on a dock. Arrows move along it, <kbd>Return</kbd> opens, <kbd>↑</kbd> opens the menu, and typing a name jumps to it. The shortcut can be changed in Settings. |
| **Hide when a window covers it** | A visibility mode per dock. The dock stays up until a window reaches it, then slides away and comes back after the window has moved off. |
| **Badges** | Badges from your apps show up on their icons. |
| **Replace the macOS Dock** | Optional. DockDock hides the macOS Dock (auto-hide, no bouncing, smallest size, so only a sliver shows in Mission Control) and brings everything back when you turn the option off or quit, and a tiny idle helper puts it back a few seconds after a crash or force quit. |

</details>

## Widgets

<p align="center">
  <img src="docs/images/widgets.jpg" alt="Three rows of DockDock widgets: clocks, a month calendar, time zones and sun times; Now Playing, battery, CPU and RAM, storage, uptime, volume and dark mode; Pomodoro, timer, stopwatch, water, to-do, calculator and day progress" width="100%">
</p>

Click the **+** at the end of a dock (or **Open Widget Gallery…** in the menu bar icon, or right-click a dock ▸ Add to Dock ▸ Widget) to open the widget gallery: search, browse by category or what's new, see each widget as it will look on your dock, and add it with a click. You can also add widgets from Settings → Content.

<details>
<summary><b>All widgets</b></summary>

<br>

| | Widgets |
| --- | --- |
| **Time and calendar** | Clock · Analog Clock · Flip Clock · World Clock · Time Zones · Date · Month Calendar · Next Meeting · Weather · Sun Times · Week Number · Moon Phase · Timer · Countdown · Progress |
| **Productivity** | Pomodoro · Stopwatch · Drink Water · To-Do List · Reminders · Note · Snippets · Bookmarks · Shortcuts · Calculator · Dice & Coin · Generators · Quote of the Day · Mac Tips · Counter · Eye Break · Crypto Ticker |
| **Controls** | Volume · Dark Mode · Keep Awake · Hidden Files · Desktop Icons · VPN · Sleep & Screen Saver · Focus · Mic Mute · Sound Devices · Keyboard Layout · Show Desktop · Eject · Quick Actions |
| **Mac** | Now Playing · Battery · Battery Health · CPU & RAM · CPU Cores · Memory · Thermal State · Top Processes · Storage · Volumes · Network · Wi-Fi · Local IP · Time Machine · About This Mac · Internet Speed · Uptime · Bluetooth Batteries · Color Picker · Screenshot |
| **Files and content** | Trash · Clipboard · File Shelf · Recent File · Text Tools · Emoji · Converter · QR Code |
| **Work and AI** | Outlook (unread mail, and the week's meetings in its popover) · AI Agents (your AI apps in one tile) · Ask AI |

</details>

## Themes

<p align="center">
  <img src="docs/images/themes.jpg" alt="The same dock in six themes: Liquid Glass, Midnight, Neon, Fjord, Sunset and Paper" width="100%">
</p>

Every dock has its own theme. Start from a preset, then change the background, colours, border, corner radius, icon style (original, tinted or monochrome), icon shape, shadow and reflection.

## Made to feel like macOS

The rule behind DockDock: copy what the Dock does first, then add something on top, with an off switch.

- Menus open right above the icon, in the order the macOS Dock menu uses.
- Docks hide in full screen and slide back when you rest the pointer at the edge.
- Magnification keeps its centre where your pointer is.
- Maximised and snapped windows stop before an always-visible dock.
- The macOS Dock comes back when you quit DockDock or turn the option off.

<p align="center">
  <img src="docs/images/previews.jpg" alt="The DockDock dock with a window preview above the Safari icon: three windows listed by title, the middle one with close and minimise buttons, the last one marked Minimised" width="80%">
</p>

<p align="center"><sub>Window previews. Close and minimise buttons need Accessibility. This image was drawn without Screen Recording, so the cards show the app icon. With it allowed, each card shows a thumbnail of the window.</sub></p>

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask haraldsigvartsen/dockdock/dockdock
```

Or download it:

1. Get `DockDock-<version>.zip` from the [latest release](https://github.com/HaraldSigvartsen/DockDock/releases/latest).
2. Unzip it and move **DockDock.app** to your Applications folder.
3. Open it. DockDock isn't notarized by Apple, so macOS stops it the first time. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

You can also clear the quarantine flag in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/DockDock.app
```

DockDock needs macOS 14 Sonoma or later on a Mac with Apple silicon. It updates itself (Settings → About DockDock, or **Check for Updates…** in the menu bar icon), so `brew upgrade` leaves it alone. The Homebrew cask clears the quarantine flag for you.

## Permissions

All of them are optional. Decline any and the rest of DockDock keeps working.

| Permission | What it unlocks |
| --- | --- |
| Accessibility | Badges on app icons, the window list in previews and right-click menus, close and minimise buttons in previews, and keeping windows clear of an always-visible dock |
| Screen Recording | Thumbnails in window previews |
| Calendars | The Next Meeting widget and the meetings in the Outlook widget |
| Reminders | The Reminders widget |
| Automation (Finder, System Events, Music, Spotify) | Trash, volume, dark mode and Now Playing |
| Desktop, Documents and Downloads folders | Showing the contents of folders you add to a dock |

> [!TIP]
> The Next Meeting and Outlook widgets read the calendars macOS knows about. Meetings the organiser cancelled are left out of Next Meeting and struck through in the Outlook agenda. To see Outlook or Exchange meetings, add the account under **System Settings → Internet Accounts** with Calendars turned on.

## FAQ

<details>
<summary><b>Does it replace the macOS Dock?</b></summary>

<br>

Only if you want it to. Turn on **Replace the macOS Dock** and DockDock sets the Dock to auto-hide with a very long delay and shrinks it to its smallest size, because Mission Control shows the Dock even when it auto-hides; macOS has no setting to remove it there completely, so a thin sliver remains in Mission Control. Your pinned apps are never touched, and your settings come back when you turn the option off or quit. Leave it off and DockDock runs next to the Dock.

</details>

<details>
<summary><b>Is it free?</b></summary>

<br>

Yes. DockDock is open source under the MIT license.

</details>

<details>
<summary><b>Does it send my data anywhere?</b></summary>

<br>

There is no account and no telemetry. DockDock's own network use is the daily update check against GitHub. A few widgets fetch data when you add them, for example Weather, Crypto Ticker and Internet Speed.

</details>

<details>
<summary><b>Why does macOS block it the first time?</b></summary>

<br>

DockDock isn't notarized by Apple. Use **Open Anyway** in System Settings → Privacy & Security, or install with Homebrew, which clears the flag for you. Updates are checked against a checksum and must be signed with the same certificate as your copy.

</details>

<details>
<summary><b>Does it run on Intel Macs?</b></summary>

<br>

Not at the moment. The build targets Apple silicon on macOS 14 or later.

</details>

<details>
<summary><b>Something went wrong and the Dock is missing. How do I get it back?</b></summary>

<br>

Quit DockDock and the macOS Dock returns. If DockDock stopped without restoring it, for example after a crash, run this in Terminal:

```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

If you normally keep the Dock visible, also turn off **Automatically hide and show the Dock** in System Settings → Desktop & Dock.

</details>

<details>
<summary><b>Keyboard shortcuts</b></summary>

<br>

| Shortcut | Action |
| --- | --- |
| <kbd>⌃⌥⌘D</kbd> | Show or hide all docks |
| <kbd>⌃⌥⌘E</kbd> | Turn edit mode on or off |
| <kbd>⌃⌥D</kbd> | Keyboard access to the dock under the pointer (can be changed in Settings) |
| <kbd>⌃⌥⌘1</kbd>–<kbd>9</kbd> | Switch profile in the dock under the pointer (or the first dock) |

</details>

## How it compares

Figures for other apps are third-party: they come from review and listing pages, not from the vendors, and may be out of date. The sources are listed in [docs/VISION.md](docs/VISION.md). Last checked 9 December 2026.

| | macOS Dock | CoolDock | DockDoor | uBar / boringBar | **DockDock** |
| --- | --- | --- | --- | --- | --- |
| Replaces the Dock | It is the Dock | Reports differ: a second dock beside it, or a replacement layout | No, adds to it | Yes, as a taskbar | Optional |
| Several docks | No | Profiles, switched by swipe or hotkey | Not applicable | Multiple monitors (boringBar) | Yes, per edge and display |
| Live widgets | No | Yes, one listing says 160+ | No | Not reported | 50+ |
| Window previews | No | Not reported | Yes | Yes | Yes |
| Price (as reported) | Included | One-time, about $14.99 | Free | About $30 to $40 | Free |
| Open source | No | Not reported | Yes | Not reported | Yes, MIT |

CoolDock is the closest cousin. It is stronger on widget count and on widgets for online services. DockDock is a full dock replacement, runs several docks per display and is open source.

## Build from source

You only need the Xcode Command Line Tools, not the full Xcode:

```bash
xcode-select --install
./build.sh
open build/DockDock.app
```

<details>
<summary><b>Signing, releases and development</b></summary>

<br>

macOS ties permissions to an app's signature. An ad hoc signed build gets a new signature every time, so macOS forgets permissions such as Accessibility after each rebuild. Run `Tools/setup-signing.sh` once. It creates a local code-signing certificate in its own keychain in `~/.dockdock-signing`, and `build.sh` then signs every build with it. Without it, `build.sh` signs ad hoc.

To publish a release, raise `CFBundleShortVersionString` in `Resources/Info.plist`, commit, and run `Tools/release.sh`. It builds and zips the app, creates the GitHub release and updates the Homebrew tap ([homebrew-dockdock](https://github.com/HaraldSigvartsen/homebrew-dockdock)). It asks before it publishes anything.

- `Sources/` holds the app. `Sources/Widgets/` holds the add-on widgets, registered in `Sources/Widgets/WidgetRegistry.swift`.
- `Tools/make_icon.swift` draws the app icon during the build.
- Settings are stored in `~/Library/Application Support/DockDock/config.json`; before DockDock rewrites a file it could only partly read (or migrates one) it keeps the original next to it as `config.json.bak-<date>`.
- **Self-test.** Runs the dock, profile, layout and widget checks against a throwaway settings folder, prints each result and exits with 0 or 1. It never changes the macOS Dock.

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --selftest
  ```

- **README images.** The pictures above are rendered by DockDock itself from a demo setup with Apple's own apps: the hero, the widget and theme galleries, and the window preview. To render them again:

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --snapshot-readme docs/images
  ```

- **Snapshots.** `--snapshot <png> [hoverFraction] [dockIndex]` renders a dock, `--snapshot-widgets <png> <kind,kind>` renders widgets and `--snapshot-settings <png> <page> [dockIndex]` renders a settings page. Settings pages come out with placeholder boxes for the native controls, so they are for checking layout, not for screenshots.

</details>

## More

- [docs/VISION.md](docs/VISION.md): where DockDock is going and how it compares.
- [ROADMAP.md](ROADMAP.md): what is being built now.
- [CHANGELOG.md](CHANGELOG.md): what changed in each release.
- [BACKLOG.md](BACKLOG.md): ideas that are not scheduled.

Issues and pull requests are welcome.

## License

MIT. See [LICENSE](LICENSE). DockDock is an independent project and is not affiliated with Apple.
