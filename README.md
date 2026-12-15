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
  <a href="https://github.com/HaraldSigvartsen/DockDock/actions/workflows/ci.yml"><img src="https://github.com/HaraldSigvartsen/DockDock/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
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
  <a href="#permissions">Permissions</a> ·
  <a href="#privacy">Privacy</a> ·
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
      Run several docks at once. Fill them with apps, folders and 108 live widgets.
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
      <h3>108 widgets</h3>
      Clocks, calendars, weather, Now Playing, battery, CPU and RAM, to-dos, timers and more. Many animate, and many open a popover when you click them. Add them from a searchable gallery.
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
      <h3>Windows stay above the dock</h3>
      While a dock is always visible, windows stop at its edge instead of hiding behind it. Move &amp; Resize tiles a window from the right-click menu.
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
| **Widget gallery** | A window with search, categories, a "New" list and a live preview of each widget on a backdrop in your dock's theme. Add one with a click, or drag it onto a dock or into Settings → Content. |
| **Animated widgets** | Clock digits roll over, the weather draws moving sun rays, clouds, rain and snow, Now Playing shows equaliser bars, a charging battery shimmers. Nothing moves while a dock is hidden or when Reduce Motion is on. |
| **Theme editor** | Make a theme with a live preview over a light, dark or colourful desktop. Export it as a `.dockdocktheme` file and import other people's. |
| **Move & Resize** | Right-click a running app ▸ Move & Resize: Left, Right, Top, Bottom, the four quarters, Fill, Center and Return to Previous Size. Window previews have the same layout buttons. Needs Accessibility. |
| **Modifier clicks** | <kbd>⌘</kbd>-click shows an app in Finder, <kbd>⌥</kbd>-click switches and hides the app you came from, <kbd>⌘⌥</kbd>-click hides the others. Drag an item out of the dock for the macOS poof. |
| **Recents** | Right-click a running app to see its recent documents. |
| **`dockdock://` links** | `open dockdock://profile/Work`, `dockdock://profile/next` or `dockdock://toggle` from Shortcuts, a Focus automation or a script. No permission needed, and nothing else can be reached this way. Off in Settings → General. |
| **Hide from screen sharing** | Optional. Keeps the docks, previews and stacks out of screen shares, recordings and screenshots. |
| **Profiles** | Switch what a dock shows (Work, Focus, Evening) from the menu, by scrolling on the dock, or with <kbd>⌃⌥⌘1</kbd>–<kbd>9</kbd>. |
| **Magnification** | Choose a wave, zoom or lift effect and set its width and speed. The dock grows around a fixed centre, so it never slides away from your pointer. |
| **Customise a widget** | Right-click a widget ▸ Customise…: size (small, wide, large), style (glass card, flat, bare), accent colour, name on hover. Settings ▸ Layout ▸ Advanced ▸ Room around widgets sets how much air cards get next to icons. |
| **Back up settings** | Menu bar icon ▸ Back Up Settings… saves your docks, profiles and themes in one file; Restore Settings… brings them back (a copy of the current ones is kept first). Right-click a separator ▸ Make Blank Space for a gap without a line. |
| **Edit in place** | Press <kbd>⌃⌥⌘E</kbd> and drag items around on the real dock. Or use the Content page and the map on the Docks page in Settings. |
| **Windows stay clear** | While a dock is always visible at a screen edge, no ordinary window rests behind it: maximised and snapped windows end just before it, new, restored or dragged windows are slid up out of it. A dock that only shows on hover leaves the whole screen to your windows. |
| **Full screen aware** | A display showing a full-screen app (native, Split View, a game or video player's own full screen) has no dock at all. Turn on Show Docks in full screen to let it slide in when the pointer rests at the edge. |
| **Folders as stacks** | A folder opens as a fan (bottom dock), a grid or a list, or Automatic. Sort by name, date or kind. Each folder remembers its own choices. |
| **Keyboard access** | <kbd>⌃⌥D</kbd> puts the keyboard on a dock. Arrows move along it, <kbd>Return</kbd> opens, <kbd>↑</kbd> opens the menu, and typing a name jumps to it. The shortcut can be changed in Settings. |
| **Hide when a window covers it** | A visibility mode per dock. The dock stays up until a window reaches it, then slides away and comes back after the window has moved off. |
| **Window previews** | Hover a running app to see its windows. Close or minimise one from its card, or middle-click to close. Minimised windows are listed, dimmed. |
| **Badges** | Badges from your apps show up on their icons. |
| **Get set up** | The first launch opens a short checklist of what each permission unlocks and what works without it. |
| **Copy Diagnostics** | A redacted report for bug reports, put on your clipboard only: versions, permissions, settings, DockDock's own recent log. No app names, window titles or file names. |
| **Replace the macOS Dock** | Optional. DockDock hides the macOS Dock (auto-hide, no bouncing, smallest size, so only a sliver shows in Mission Control) and brings everything back when you turn the option off or quit, and a tiny idle helper puts it back a few seconds after a crash or force quit. |

</details>

## Widgets

<p align="center">
  <img src="docs/images/widgets.jpg" alt="Three rows of DockDock widgets: clocks, a month calendar, time zones and sun times; Now Playing, battery, CPU and RAM, storage, uptime, volume and dark mode; Pomodoro, timer, stopwatch, water, to-do, calculator and day progress" width="100%">
</p>

Click the **+** at the end of a dock (or **Open Widget Gallery…** in the menu bar icon, or right-click a dock ▸ Add to Dock ▸ Widget) to open the widget gallery: search, browse by category or what's new, see each widget as it will look on your dock, and add it with a click. Widgets that need a permission say so and ask when you click them. You can also add widgets from Settings → Content.

<details>
<summary><b>All widgets</b></summary>

<br>

| | Widgets |
| --- | --- |
| **Time and calendar** | Clock · Analog Clock · Flip Clock · Ring Clock · Pixel Clock · Overlap Clock · Binary Clock · World Clock · Time Zones · Date · Month Calendar · Agenda · Week Strip · Next Meeting · Weather · Forecast · Wind · Sun Times · Week Number · Moon Phase · Year Dots · Timer · Countdown · Progress · Workday |
| **Productivity** | Pomodoro · Stopwatch · Drink Water · To-Do List · Reminders · Note · Snippets · Bookmarks · Shortcuts · Calculator · Dice & Coin · Generators · Quote of the Day · Mac Tips · Counter · Eye Break · Habit Tracker · Breathe · Posture · Metronome · Soundscape · Crypto Ticker · Timesheet |
| **Controls** | Volume · Dark Mode · Keep Awake · Hidden Files · Desktop Icons · VPN · Sleep & Screen Saver · Focus · Mic Mute · Sound Devices · Keyboard Layout · Show Desktop · Eject · Quick Actions · Minimised Windows |
| **Mac** | Now Playing · Battery · Battery Health · CPU & RAM · CPU Cores · CPU Graph · Memory · Memory Graph · Thermal State · Top Processes · Storage · Volumes · Network · Network Graph · Wi-Fi · Local IP · Time Machine · About This Mac · Internet Speed · Uptime · Bluetooth Batteries · Color Picker · Screenshot · App Memory · Dev Ports · On Air |
| **Files and content** | Trash · Clipboard · File Shelf · Recent File · Text Tools · Emoji · Converter · QR Code · Quick Search · Screenshot Shelf · Downloads · Recent Documents |
| **Work and AI** | Outlook (unread mail, and the week's meetings in its popover) · AI Agents (your AI apps in one tile) · Ask AI · App Badge (any app's unread count) · Unread Hub · App Grid · App Time |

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
- Modifier clicks, the poof and Recents work the way they do on the macOS Dock.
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

The cask clears the quarantine flag, so DockDock opens without a prompt.

Or download it:

1. Get `DockDock-<version>.zip` from the [latest release](https://github.com/HaraldSigvartsen/DockDock/releases/latest).
2. Unzip it and move **DockDock.app** to your Applications folder.
3. Open it once. DockDock isn't notarized by Apple, so macOS refuses the first time. Click **Done** (not "Move to Bin").
4. Open **System Settings → Privacy & Security**, scroll to the **Security** section and click **Open Anyway** next to "DockDock was blocked to protect your Mac". Enter your password or use Touch ID, then click **Open Anyway** again. The button only shows for about an hour after step 3; if it's gone, repeat step 3.
5. DockDock starts, and macOS doesn't ask again for this copy.

Prefer Terminal? One line removes the quarantine flag on any macOS version:

```bash
xattr -dr com.apple.quarantine /Applications/DockDock.app
```

On macOS 15 and later, right-click ▸ Open no longer works for apps that aren't notarized, so use one of the routes above.

DockDock updates itself (Settings → About DockDock, or **Check for Updates…** in the menu bar icon). If you installed with Homebrew, `brew upgrade --cask dockdock` works too.

## Requirements

- macOS 14 Sonoma or later
- A Mac with Apple silicon (there is no Intel build)

## Permissions

All of them are optional. Decline any and the rest of DockDock keeps working. DockDock never asks for one before you use a feature that needs it.

| Permission | What it unlocks |
| --- | --- |
| Accessibility | Badges on app icons, the window list in previews and right-click menus, close, minimise and layout buttons in previews, Move & Resize, the Minimised Windows widget, and keeping windows clear of an always-visible dock |
| Screen Recording | Thumbnails in window previews |
| Notifications | Update alerts with an Install and Relaunch button (without it you get an alert window instead) |
| Calendars | The Next Meeting, Agenda and Week Strip widgets and the meetings in the Outlook widget |
| Reminders | The Reminders widget |
| Automation (Finder, System Events, Music, Spotify) | Trash, volume, dark mode and Now Playing |
| Full Disk Access | The Focus widget (macOS only lets apps with it read the current Focus) |
| Desktop, Documents and Downloads folders | Showing the contents of folders you add to a dock |

**Window managers.** Accessibility is also what lets DockDock keep windows clear of an always-visible dock when another app
places them: Loop, Rectangle, Magnet, Moom and macOS tiling all work out their layout from the area macOS says is free, and
macOS has no way for a third-party dock to take part of it. DockDock therefore waits for the move to finish and then pulls
the window's edge back to just before the dock. With Accessibility off, those tools will place windows behind the dock;
set a bottom (or side) padding in them as a workaround. See [docs/audit/wm-compat.md](docs/audit/wm-compat.md).

> [!TIP]
> The Next Meeting and Outlook widgets read the calendars macOS knows about. Meetings the organiser cancelled are left out of Next Meeting and struck through in the Outlook agenda. To see Outlook or Exchange meetings, add the account under **System Settings → Internet Accounts** with Calendars turned on.

## Privacy

There is no account and no telemetry, and nothing is uploaded. DockDock's own network use is the daily update check against GitHub. A few widgets go online only while they are on a dock: Weather, Forecast, Wind and Sun Times look up your city and its weather on Open-Meteo, and Crypto Ticker asks CoinGecko for the coins you chose. Internet Speed runs macOS's own `networkQuality` tool when you start it. Settings stay in `~/Library/Application Support/DockDock`.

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

There is no account and no telemetry. DockDock's own network use is the daily update check against GitHub. A few widgets go online while they are on a dock: Weather (and Forecast, Wind and Sun Times) use Open-Meteo, and Crypto Ticker uses CoinGecko. See [Privacy](#privacy).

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
| Live widgets | No | Yes, one listing says 160+ | No | Not reported | 108 |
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
- **Self-test.** `Tools/selftest.sh` runs the dock, profile, layout, widget, settings and idle-budget checks against throwaway settings folders and ends with `selftest: PASS` or the list of failures. It never changes the macOS Dock or your own settings. GitHub Actions runs the logic checks on every push.

  ```bash
  ./build.sh && Tools/selftest.sh
  ```

- **README images.** The pictures above are rendered by DockDock itself from a demo setup with Apple's own apps: the hero, the widget and theme galleries, and the window preview. To render them again:

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --snapshot-readme docs/images
  ```

- **Snapshots.** `--snapshot <png> [hoverFraction] [dockIndex]` renders a dock, `--snapshot-widgets <png> <kind,kind>` renders widgets, and `--snapshot-settings <png> <page>` and `--snapshot-gallery <png>` capture the real Settings and widget gallery windows from the screen (the window is on screen for a few seconds). See [docs/AUTOPILOT.md](docs/AUTOPILOT.md).

</details>

## More

- [docs/VISION.md](docs/VISION.md): where DockDock is going and how it compares.
- [ROADMAP.md](ROADMAP.md): what is being built now.
- [CHANGELOG.md](CHANGELOG.md): what changed in each release.
- [BACKLOG.md](BACKLOG.md): ideas that are not scheduled.

Issues and pull requests are welcome.

## License

MIT. See [LICENSE](LICENSE). DockDock is an independent project and is not affiliated with Apple.
