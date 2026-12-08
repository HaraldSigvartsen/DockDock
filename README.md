# DockDock

A customizable dock for macOS, written in Swift and SwiftUI. Run one or more docks on any screen edge, or
floating anywhere, and fill them with apps, folders and widgets.

DockDock is an independent project and is not affiliated with Apple.

## Features

- **Several docks at once.** Each dock has its own position (bottom, top, left, right or floating), display,
  size, theme and content. A Dock Map in Settings shows every dock on a map of your screens.
- **Profiles.** Switch what a dock shows, for example Work and Focus, from the menu, by scrolling on the dock
  or with ⌃⌥⌘1–9.
- **Widgets.** More than 50, in these groups: Time & Calendar, Productivity, Controls, Mac, Files & Content, and
  Work & AI. They include Next Meeting, Weather, Now Playing (Music and Spotify), To-Do, Reminders, Snippets,
  AI Agents and many more.
- **Looks.** Themes with glass and colour backgrounds, icon styles, magnification effects (wave, zoom, lift),
  labels, indicators and bounce.
- **Running apps.** Running apps, badges and window previews on hover.
- **Editing.** An Edit Dock page in Settings, and an on-screen edit mode (⌃⌥⌘E) where you drag items to
  rearrange them.
- **Replacing the macOS Dock (optional).** DockDock can hide the macOS Dock and brings it back when you turn
  the option off or quit.

## Requirements

- macOS 14 Sonoma or later on Apple silicon (`build.sh` builds for arm64).
- Xcode Command Line Tools. You don't need the full Xcode:

  ```bash
  xcode-select --install
  ```

## Build and run

```bash
./build.sh
open build/DockDock.app
```

To keep it, copy `build/DockDock.app` to `/Applications` or `~/Applications`.

`build.sh` signs the app ad hoc. macOS ties permissions to an app's signature, so after each rebuild macOS may
ask for permissions again. To avoid that, sign with a code-signing certificate of your own: replace
`--sign -` in `build.sh` with the certificate's name.

## Permissions

Each permission is needed only for the features next to it. You can decline any of them, and the rest of
DockDock keeps working.

| Permission | Used for |
| --- | --- |
| Accessibility | Badges on app icons, and the window list for window previews |
| Screen Recording | Thumbnails in window previews |
| Calendars | The Next Meeting widget |
| Reminders | The Reminders widget |
| Automation (Finder, System Events, Music, Spotify) | Trash, volume, dark mode and Now Playing |
| Desktop, Documents and Downloads folders | Showing the contents of folders you add to a dock |

The Next Meeting widget reads the calendars that macOS knows about. To see Outlook or Exchange meetings, add
the account under System Settings → Internet Accounts with Calendars turned on.

## Replacing the macOS Dock

When “Replace the macOS Dock” is on, DockDock sets the macOS Dock to auto-hide with a very long delay. It puts
your earlier settings back when you turn the option off or quit DockDock. If DockDock ever stops without
restoring them, for example after a crash, run:

```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

If you normally keep the macOS Dock visible, also turn off “Automatically hide and show the Dock” in
System Settings → Desktop & Dock.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌃⌥⌘D | Show or hide all docks |
| ⌃⌥⌘E | Turn edit mode on or off |
| ⌃⌥⌘1–9 | Switch profile in the dock under the pointer (or the first dock) |

## Settings and data

Settings are stored in `~/Library/Application Support/DockDock/config.json`.

## Development

- `Sources/` holds the app. `Sources/Widgets/` holds the add-on widgets, which are registered in
  `Sources/Widgets/WidgetRegistry.swift`.
- `Tools/make_icon.swift` draws the app icon during the build.
- Self-test: runs the dock, profile, layout and widget checks against a throwaway settings folder, prints each
  result and exits with 0 or 1. It never changes the macOS Dock.

  ```bash
  DOCKDOCK_SUPPORT_DIR="$(mktemp -d)" build/DockDock.app/Contents/MacOS/DockDock --selftest
  ```

- Snapshots render a dock or a settings page to a PNG without capturing the screen:
  `--snapshot <png> [hoverFraction] [dockIndex]` and `--snapshot-settings <png> <page> [dockIndex]`.
  Settings pages: docks, editor, theme, dock, content, widgets, behavior, shortcuts and about.

Planned work is listed in [BACKLOG.md](BACKLOG.md).

## License

MIT. See [LICENSE](LICENSE).
