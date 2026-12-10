# Native-features audit: what was verified, what was only reasoned, what to try by hand

Written by the native-features agent, 10 Dec 2026. Research: [macOS](../research/macos-native.md),
[CoolDock](../research/cooldock-features.md). Release one-liners: [3.0-feature-notes](../research/3.0-feature-notes.md).

Everything below that moves another app's window needs **Accessibility** and could not be tried by the agent (no
synthesised input and no touching the real session). Logging categories (subsystem `app.dockdock.mac`):
`log stream --predicate 'subsystem == "app.dockdock.mac" AND category == "layout"'` (also `native`, `urlcommands`, `windows`).

## What the self-test proves (headless)

| Piece | Checked |
| --- | --- |
| Move & Resize | the usable area (visible frame minus each always-visible bar on that display), halves, quarters, Fill, Center, tile margins, the settle step for apps that refuse to shrink, which display a window belongs to, Return to Previous Size memory (bounded), where the submenu goes in a menu, setting default and old-config decoding |
| Modifier clicks | key combinations to actions, the previous app is never DockDock or the clicked app, setting default |
| Poof | shown on removal, not with Reduce Motion |
| Hide from screen sharing | `NSWindow.sharingType` goes to `.none` and back; default off |
| dockdock:// links | parsing, resolution (name, 1-based number, next/previous with wrap), refusal of every other host, scheme in Info.plist, setting default |
| Diagnostics | report shape, settings listed, home folder never present |

## Only reasoned (needs a human, in this order)

1. **Move & Resize from the right-click menu.** Accessibility on. Open two Finder windows or TextEdit. Right-click the app in the dock ▸ Move & Resize ▸ Left. Expect: the window fills the left half of the display, with an 8 pt gap on all sides *if* System Settings ▸ Desktop & Dock ▸ "Tiled windows have margins" is on, none if off. Right ▸ the other half. Then Return to Previous Size.
   * With an always-visible bottom dock and "Keep windows clear" on: the tile ends above the bar (6 pt gap, same as the clearance). With an auto-hide dock: the tile reaches the screen edge.
   * On an external display: the window tiles on the display it is on, not the main one.
   * A window with a minimum size (Calculator, System Settings): it should stay on the tile's side and inside the screen, not hang off.
   * Check the menu item is missing, not broken, with Accessibility off, with the setting off, and for an app without windows.
2. **Layout buttons on a preview card.** Hover a running app (previews on), then hover one card: a dark capsule with Left, Right, Fill and four corner icons appears over the thumbnail (about a third down). Click one: the window tiles and the preview goes away. Check the capsule does not hide the close/minimise dots and that a plain click on the card still raises the window. Minimised windows should show no strip.
3. **Modifier clicks.** ⌘-click Safari: Finder opens with Safari selected, Safari is not launched. ⌥-click Mail while in Safari: Mail comes forward, Safari hides. ⌘⌥-click: everything else hides. Same with the keyboard (⌃⌥D, arrows, ⌘Return). I could not confirm on a Mac that Apple's behaviour for ⌥ and ⌘⌥ matches exactly (Apple's page lists only ⌘-click); compare with the real Dock before the 3.0 text claims "like macOS".
4. **Poof.** Drag an app out of a dock and let go over the desktop: a cloud and the Pop sound. Not with System Settings ▸ Accessibility ▸ Display ▸ Reduce motion on. Dropping on another dock still moves the item and no poof.
5. **Hide from screen sharing.** Turn it on, start a screen recording (⇧⌘5) or a screen share in Zoom/Meet: the docks and previews should be missing from the capture but visible on screen. Known limit: macOS 15+ ScreenCaptureKit lets the *capturing app* decide; a few tools can still include windows with sharing type none. Widget popovers (SwiftUI popovers) are not covered, only the dock, preview and stack panels.
6. **dockdock:// links.** From Terminal: `open "dockdock://profile/next"`, `open "dockdock://toggle"`. Make a Shortcut "Open URL" and a Focus automation. The first launch after install must register the scheme (macOS learns it from the app bundle; if `open` says no application, launch DockDock once from /Applications and retry; the dev build in `build/` may need `lsregister -f`). Verify that a link from a web page asks the browser's own "open DockDock?" question; nothing else should happen silently beyond switching profiles and toggling.
7. **Copy Diagnostics.** Menu bar icon ▸ Copy Diagnostics, paste anywhere: no app names, no home folder, log lines present.

8. **Minimised Windows widget** (gallery ▸ Controls). Minimise two windows in two apps. Add the widget: the badge should say 2 within about two seconds of switching apps (it only refreshes on app activation and when opened, so minimising and not switching can leave the badge one step behind). Click: both listed with their app icons; click one: the window returns and the app comes forward. Restore All brings back all. Without Accessibility: the popover explains and offers Allow. Hung apps are skipped after 0.6 s each (read off the main thread).

## Known gaps left on purpose

* Minimised windows as real tiles *next to the divider*, like the macOS Dock (needs an AX observer per app and a layout tile type: DockController territory); the widget above is the stand-in.
* Spring-loaded folders, dimmed icons for hidden apps, Reduce Transparency / Increase Contrast: small but touch the dock views the geometry and transient-UI agents were editing.
* Layout scenarios and a Settings search belong to the settings-qa agent.
* Click-to-restore of an app whose windows are all minimised: AppKit apps differ in how they react to the reopen event; needs trying app by app.
