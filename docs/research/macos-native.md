# What macOS does natively, and what DockDock should copy (10 Dec 2026)

Rule from [VISION.md](../VISION.md) §4: copy macOS's behaviour first, then add our tweak on top, with an off switch.
This is the audit behind that rule for the Dock *and* the window manager around it, ranked by "how much finger memory
we still don't honour" divided by effort.

**How this was made.** Apple's own pages (Mac User Guide: tile app windows, Desktop & Dock settings), MacRumors, MacMost,
9to5Mac, TidBITS, OS X Daily and Howard Oakley's Eclectic Light posts, plus reading `com.apple.dock`,
`com.apple.WindowManager` and `NSGlobalDomain` on the build Mac (macOS 27.2.1, read only; nothing was written). Where a
claim comes from memory or a single non-Apple source it says *(unverified)*; check those by hand before putting them in
public text. The build Mac's Dock keys are not representative: DockDock's "Replace the macOS Dock" rewrites several of
them (autohide, delay, bouncing, tile size), so the values below were not used as "what macOS ships".

Effort: S under an hour, M a few hours, L a day. Fit: how well it sits with our glass, themes, widgets and several docks.

---

## 1. The ranked "copy more of this" list

| # | Copy this | Effort | Wow | Status after tonight |
| --- | --- | --- | --- | --- |
| 1 | **Move & Resize** (Fn-Control tiling actions: halves, quarters, Fill, Center, Return) from the dock, inside the area the docks leave free | M | high | shipped: right-click menu and window previews |
| 2 | **Modifier clicks** on an icon: ⌘ shows in Finder, ⌥ hides where you came from, ⌘⌥ hides all others | S | medium (fingers) | shipped |
| 3 | **Poof** when an item is dragged out (respecting Reduce Motion) | S | medium | shipped |
| 4 | **Minimised windows next to the divider**, click to restore, live mini thumbnail | L | high | not built; design below |
| 5 | **Spring-loaded folders**: hover a drag over a folder and it opens | M | medium | reasoned, see audit |
| 6 | **Dimmed icons for hidden apps** (`show-hidden`) | S | low-medium | reasoned; needs a published hidden set so it stays idle |
| 7 | **Reduce Motion / Increase Contrast** honoured by the dock itself (Reduce Transparency mostly comes free: the blur is an `NSVisualEffectView`) | M | high for accessibility, quiet otherwise | partly: the poof and Stacks honour Reduce Motion; the magnification and show/hide animations do not yet |
| 8 | **Recent apps section** (`show-recents`, `recent-apps` key) after the divider | M | medium | not built |
| 9 | **Apps grid** as the Launchpad replacement (macOS 26 removed Launchpad): /Applications as a stack with search | M | high for 3.x | not built; stacks already draw a grid |
| 10 | **Stage Manager awareness**: a left dock must not sit under its recent-apps strip | S-M | medium | not built; geometry agent's area |
| 11 | **Options ▸ Open at Login / Assign To** in the app menu | M, partly private API | low | skipped (Assign To is private API; Open at Login needs Automation) |
| 12 | **Per-display and per-Space profiles** | L | high | ROADMAP Later |

Things we should deliberately **not** copy are in §6.

---

## 2. Window layout (the part the user asked about)

### What macOS does

| Behaviour | Detail |
| --- | --- |
| Green button | Click = full screen (Sequoia and later). Hover shows a menu: *Enter Full Screen*, *Tile Window to Left/Right of Screen*, *Move & Resize* items. Option-click (or ⌥ while hovering) = old **Zoom** (fit to content). Verified in Apple's tiling page. |
| **Move & Resize** (Window menu, same icons in the green-button menu) | Fill (⌃Fn F), Center (⌃Fn C), Left/Right (⌃Fn ←/→), Top/Bottom (⌃Fn ↑/↓), four quarters (no shortcut), Return to Previous Size (⌃Fn R). Multi-window arrangements: Left & Right (⌃Fn⇧←/→), Top & Bottom (⌃Fn⇧↑/↓), Quarters, Left/Right/Top/Bottom & Quarters (⌃Fn⌥⇧ arrows). Verified, Apple Mac User Guide "Tile app windows". |
| Drag to the edge | Left/right edge = half; corner = quarter; menu bar = Fill (the "Drag windows to menu bar to fill screen" setting); top edge = Mission Control, as before. ⌥ while dragging tiles at once ("Hold ⌥ key while dragging windows to tile"). Settings listed on Apple's Desktop & Dock page. |
| Margins | "Tiled windows have margins" (default on) puts a gap around and between tiled windows. Stored in `com.apple.WindowManager` as `EnableTiledWindowMargins`; this key was present on the build Mac, set to 0. |
| Full Screen Tile (Split View) | *Window ▸ Full Screen Tile ▸ Left/Right of Screen*: two apps in their own full-screen Space. No shortcuts. |
| Stage Manager | Keeps one app (or window group) centre stage and the rest as thumbnails in a strip at the left edge. Needs "Displays have separate Spaces". Keys in `com.apple.WindowManager` (`GloballyEnabled`, `AutoHide` for the recents strip, `AppWindowGroupingBehavior` = all at once or one at a time). The strip is *not* taken out of `visibleFrame`. |
| Title-bar double-click | *Fill*, *Zoom*, *Minimize* or *None*, chosen in Desktop & Dock (`AppleActionOnDoubleClick` in `NSGlobalDomain`; `AppleMiniaturizeOnDoubleClick` is the older boolean, which reads 0 here). |
| Prefer tabs | *Never / Always / In full screen* (`AppleWindowTabbingMode`: manual, always, fullscreen). |
| Mission Control | Ctrl-↑ (all windows), Ctrl-↓ (App Exposé: current app's windows), F11 or a spread = Show Desktop. Hot Corners (`wvous-*-corner` in `com.apple.dock`; the build Mac has one set at bottom right = 14, Quick Note). *Group windows by application* is `expose-group-apps`. *When switching to an application, switch to a Space with open windows* is `AppleSpacesSwitchOnActivate`. *Displays have separate Spaces* is `spans-displays` in `com.apple.spaces` (inverted: true = one Space across displays). |

### How windows respect the Dock

The Dock process owns the reserved strip. Every app that maximises, zooms, tiles or snaps asks AppKit for
`NSScreen.visibleFrame`, which is the display frame minus the menu bar and minus the Dock when the Dock is pinned
(an auto-hidden Dock reserves nothing). Rectangle, Moom, Magnet and Vorssaint do the same arithmetic in Accessibility
(`AXPosition`/`AXSize`) coordinates; none of them can *shrink* `visibleFrame`, because only the Dock process may claim
that strip. A third-party dock therefore has exactly one honest option, which DockDock already takes in
`WindowClearance.swift`: pull windows back after the fact. The new `WindowLayout.swift` reuses the same strip
(`DockController.clearanceZone`) so the tile maths and the clearance never disagree.

### DockDock today and the gap

| Item | macOS | DockDock today | Gap | Effort | Fit |
| --- | --- | --- | --- | --- | --- |
| Tiling actions | Move & Resize, ⌃Fn shortcuts | **New:** right-click ▸ Move & Resize with the same names; hover buttons on a window preview card | Global shortcuts deliberately not added: they collide with the system's own ⌃Fn set on 15+ | done | Strong: it is the dock being a window-first tool, with the free-area maths (our bar included) that Rectangle can't know |
| Drag-to-edge snapping | system | system still does it; the clearance pulls snapped windows back above an always-visible bar | none | n/a | n/a |
| Respect the reserved area | `visibleFrame` | clearance for always-visible bars (clearance agent); layout actions use the same zone | auto-hide bars intentionally reserve nothing | done | good |
| Tile margins | follows the setting | **New:** layout actions read `EnableTiledWindowMargins` and leave the same 8 pt gap | the key is absent on a Mac where it was never toggled; we treat absent as "on", which is macOS's default *(verify on a clean Mac)* | done | good |
| Minimise to icon vs scale | `mineffect` genie/scale/suck; `minimize-to-application` | nothing: minimise is done by the app's own button | an effect would need a window-server animation we don't control | n/a | no |
| Minimised windows as tiles | right of the divider, live-updating mini window (or in the app icon with *minimize into application icon*) | previews list them dimmed and "Minimised" and click-to-restore; no tiles in the dock | the tiles themselves | L | good, see §3.4 |
| Title-bar double-click, Prefer tabs | system | not ours | none | n/a | n/a |
| Stage Manager | system | nothing; a left dock may sit on the strip | read `com.apple.WindowManager GloballyEnabled` and, when on, offset a left dock by the strip width (about 100 pt) or warn | S-M | good |
| Split View / Full Screen | system | docks leave full-screen displays (full-screen agent) | done | done | |
| Mission Control / App Exposé | system | "Replace the macOS Dock" shrinks the system Dock so it no longer doubles up | a DockDock "Show All Windows" item would need ⌃↓ synthesised, which we don't do | skip | |
| Hot Corners | `wvous-*` | none | not our job | skip | no |

### How it fits our style

* Glass and themes: the preview strip is a dark capsule of SF Symbols over the thumbnail, same family as the close and
  minimise dots; the menu is a plain NSMenu like the rest of the dock's menus.
* Several docks, several displays: the area is computed per display from `clearanceZone` of every dock on that display, so
  a bottom dock plus a left widget dock both stay clear. Windows tile on the display they mostly sit on.
* No permission nagging: without Accessibility the submenu and the strip are simply not there.

---

## 3. The Dock itself

### 3.1 Settings (System Settings ▸ Desktop & Dock) vs ours

| macOS setting | `com.apple.dock` key | DockDock today | Gap |
| --- | --- | --- | --- |
| Size | `tilesize` | per-dock icon size slider | none |
| Magnification + size | `magnification`, `largesize` | wave/zoom/lift effects, width, speed, magnified size | ours is richer |
| Position | `orientation` | per-dock edge, plus floating | ours is richer |
| Minimize effect | `mineffect` | none | n/a, see above |
| Minimize into application icon | `minimize-to-application` | none | needs the minimised-tile work |
| Animate opening applications | `launchanim`, `no-bouncing` | `bounceOnLaunch` per dock | none |
| Automatically hide and show | `autohide`, `autohide-delay`, `autohide-time-modifier` | always / auto-hide / hide when covered, delays, animation | richer |
| Show indicators for open applications | `show-process-indicators` | indicator style per theme | richer |
| Show suggested and recent apps | `show-recents`, `recent-apps` | none | §1 #8 |
| Show hidden apps dimmed | `showhidden` *(unverified spelling: `showhidden`)* | none | §1 #6 |
| Group windows by application, Spaces options | `expose-group-apps`, `spans-displays` | not ours | none |
| Double-click a folder/stack, scroll to open | `scroll-to-open` | none | very low |
| Spring-load actions on all items | `enable-spring-load-actions-on-all-items` | none | §1 #5 |
| Lock position/size (`position-immutable`, `size-immutable`) | | n/a | none |
| Hot corners | `wvous-tl-corner` … | none | skip |

### 3.2 Behaviours (each: macOS | DockDock today | gap | effort | fit)

| Behaviour | macOS | DockDock today | Gap | Effort | Fit |
| --- | --- | --- | --- | --- | --- |
| Right-click menu | window list; Options ▸ (Keep in Dock, Open at Login, Show in Finder, Assign To ▸ All Desktops / This Desktop / None); Show All Windows; Hide; Quit; ⌥ = Hide Others, Force Quit; the app's own items (New Window, recents) | windows, Options ▸ (Keep, Show in Finder), Show, Close All Windows, Hide, Quit, ⌥ alternates, **Recents**, **Move & Resize** | Open at Login, Assign To, Show All Windows | M, mostly private API | Open at Login would use `SMAppService` only for *our* login item, not other apps': for other apps the sanctioned way is an Automation-gated System Events script. Skip. |
| Dock menu of the app (its own NSDockMenu items: New Window, New Private Window …) | read from the running app | none of the app's own items (the dock's own menu is `DockSubmenu`); VISION lists reading them as Later | CoolDock builds New Window/Incognito/Chrome profiles by hand; macOS asks the app | L | high (CoolDock sells it) |
| Click | launches or activates; app with no windows gets a reopen event | `openFromDock`; optional hide-active-on-click | none | | |
| ⌘-click | show in Finder | **New** | | S | done |
| ⌥-click | switch and hide the previous app | **New** | | S | done |
| ⌘⌥-click | switch and hide all others *(Apple's Dock help only lists ⌘-click; the ⌥ variants are from OS X Daily and long-standing behaviour, unverified on macOS 27)* | **New** | | S | done |
| ⌃-click | menu | yes | | | |
| Drag out to remove + poof + sound | yes | removal + Pop sound; **poof new** | | S | done |
| Drag a file onto an icon | opens it with that app; the icon highlights | already handled: dropped on an app tile (or a running app's tile) it opens with that app | highlight while hovering is the system's, ours has none | S | partial |
| Drag onto a folder / Trash | adds / trashes; spring-loaded | adds / trashes | spring-load | M | good |
| Stacks | fan / grid / list, sort, Open in Finder | done in 2.4 | Tahoe changed folder icons and the grid's translucency | S | |
| Recent apps | up to 3 apps at the end of the Dock, next to the divider | none | §1 #8 | M | good |
| Divider | thin line between apps and the rest, draggable in dock edit | divider exists | | | |
| Minimised windows | live mini tiles after the divider; click restores; ⌘-click … | previews only | §3.4 | L | |
| Badges | red badge with count; Tahoe also dots | yes, plus peek and bounce | | | |
| Bounce | launch bounce and attention bounce until you open the app | launch bounce, attention bounce on new badges | the infinite attention bounce is not copied, on purpose (§6) | | |
| Cmd-Opt-D | toggle auto-hide | ⌃⌥⌘D toggles docks (set; avoids the system's ⌘⌥D) | none | | |
| ⌃F3 | focus the Dock | ⌃⌥D | different on purpose: F3 is Mission Control on laptops | | |
| Keyboard navigation | arrows, Return, ↑ menu, type | done in 2.4 | | | |
| Spotlight / Launchpad / Apps | Launchpad was replaced in macOS 26 by "Apps" (grid, categories, search) and Spotlight got Applications, Actions, Clipboard | none, apart from a stack of /Applications | an Apps grid button | M | good |
| Full screen | Dock hidden; slides in at the edge | done by the full-screen agent | | | |
| Mission Control | system | "Replace the macOS Dock" shrinks the real Dock to a sliver | done | | |

### 3.3 Window-bounds facts worth keeping

* `visibleFrame` excludes the menu bar and an *always visible* Dock; Stage Manager's strip and Notification Center's
  widgets are not excluded.
* On a Mac with several displays and "Displays have separate Spaces" on, the Dock appears on every display; with it off,
  only on the main one. Our docks are per-display, so the clearance is too.
* Apps round a snapped frame to their own size increments (Terminal columns, Xcode), so exact fits are not guaranteed.
  `WindowLayoutMath.settled` keeps a window inside the area on its tile's side when an app refuses to be as small as the tile.

### 3.4 Minimised windows next to the divider (design, not built)

What it needs: the list of minimised windows of every running app (AX `AXMinimized` + `AXWindows`, no public
notification for "any app minimised a window": observe `kAXWindowMiniaturizedNotification` per app with an AXObserver, as
`WindowClearance` does for the frontmost app, but for all regular apps), a thumbnail of each (Screen Recording, else the
app icon with a small window glyph), and a tile type in the dock layout after the divider. Idle: no timer; observers
only. Risks: the dock layout code (DockController, geometry agent) and AX observer count. A cheaper first step that fits one night is a
"Minimised" strip inside the window preview (exists) plus click-to-restore (exists); the tile row is the 3.x feature.

---

## 4. Mission Control, Spaces and Full Screen

* **Mission Control**: macOS ignores auto-hide for its own overlay and shows the full Dock. Done in 2.4 (shrinks the real
  Dock when we replace it).
* **Spaces**: our docks `canJoinAllSpaces`, like the Dock. "Assign To ▸ This Desktop" is private API; skip.
* **Full screen**: native full-screen Spaces report `type` through the private Spaces API; implemented by the full-screen
  agent. Split View is the same.
* **Displays have separate Spaces** off: the system Dock only shows on one display. We keep per-display docks; no change.

## 5. Things we already do better than the Dock

Several docks, per-dock themes, widgets, previews with thumbnails, close and minimise buttons, hide-when-covered,
keep-windows-clear, a theme editor, profiles with a swipe. These are our "tweak on top"; none needs to change.

## 6. Deliberately not copied

* Endless attention bounce (annoying; our peek-and-bounce is short).
* Genie/scale minimise effect (the app, not the Dock, minimises).
* "Dock position/size lock" (immutable keys): not our job.
* Hot Corners (a System Settings feature, not a Dock one).
* Synthesising ⌃↑/⌃↓ for Mission Control from an icon: we never synthesise input on the user's session.

## 7. Defaults cheat sheet (names as seen or reported)

`com.apple.dock`: autohide, autohide-delay, autohide-time-modifier, tilesize, largesize, magnification, orientation,
mineffect, minimize-to-application, launchanim, no-bouncing, show-process-indicators, show-recents, recent-apps,
persistent-apps, persistent-others, expose-group-apps, mru-spaces, scroll-to-open, enable-spring-load-actions-on-all-items,
wvous-{tl,tr,bl,br}-corner/-modifier, static-only, slow-motion-allowed (Eclectic Light: needed for the ⌃/⇧-held slow
minimise in recent macOS).
Seen on the build Mac in `com.apple.WindowManager`: AppWindowGroupingBehavior, AutoHide, EnableTiledWindowMargins,
HideDesktop, StageManagerHideWidgets, StandardHideWidgets. Reported elsewhere, not seen here: GloballyEnabled,
EnableTilingByEdgeDrag, EnableTilingOptionAccelerator, EnableTopTilingByEdgeDrag.
`NSGlobalDomain`: AppleActionOnDoubleClick, AppleWindowTabbingMode, AppleSpacesSwitchOnActivate, AppleMiniaturizeOnDoubleClick.

## Sources

* Apple: [Tile app windows on Mac](https://support.apple.com/guide/mac-help/mchl9674d0b0/mac) (verified: actions and shortcuts),
  [Change Desktop & Dock settings](https://support.apple.com/guide/mac-help/mchlp1119/mac) (verified: every setting listed in §2 and §3.1).
* [MacRumors: Sequoia window tiling](https://www.macrumors.com/2024/06/12/macos-sequoia-window-tiling/),
  [MacMost: window tiling in Sequoia](https://macmost.com/window-tiling-in-macos-sequoia.html),
  [9to5Mac](https://9to5mac.com/2024/06/13/use-automatic-window-tiling-macos-sequoia/),
  [Michael Tsai on tiling and snapping](https://mjtsai.com/blog/2024/06/11/window-tiling-and-snapping-in-sequoia),
  [TidBITS: tame Sequoia's tiling](https://talk.tidbits.com/t/how-to-tame-sequoia-s-window-tiling/29365).
* [MacMost: minimize into application icon](https://macmost.com/minimize-windows-into-application-icon.html),
  [OS X Daily](https://osxdaily.com/?p=37415), [Eclectic Light: the Minimise Easter egg lives on](https://eclecticlight.co/2026/04/27/the-minimise-easter-egg-lives-on/).
* This repo: `WindowClearance.swift` (visibleFrame and the clearance strip), `SystemDock.swift` (what the Dock needs for Mission Control).
