# Research: how macOS reserves the Dock's strip, and what window managers do with it

Question (from the bug report): windows that Loop places end up behind an always-visible DockDock. How does macOS
itself solve "windows respect the Dock", can a third-party dock take part, and what do the window managers compute?
Everything below marked **measured** was run on this Mac (macOS 27, 1728 x 1117 pt MacBook, installed DockDock 3.0
running), **read** comes from source or symbol names, **reasoned** is inference. Experiment scripts and probes lived
in the session scratch directory; the system Dock's preferences were saved first and put back exactly (final state read
back: autohide 1, autohide-delay 1000, no-bouncing 1, launchanim 0, tilesize 1, magnification 0, show-recents 0,
show-process-indicators 0, no `orientation`, no `static-only`).

## 1. How macOS makes windows respect the Dock

1. **The Dock process owns the reservation.** It tells the system where it is. **Read** (`nm -u` on
   `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`): it imports `_SLSSetDockRectWithOrientation` and
   `_CGSSetMenuBarBounds` from SkyLight, and has `CoreDockRectChangedReason` / `DockRectMetrics` strings. SkyLight
   exports `SLSSetDockRectWithReason`, `SLSGetDockRectWithReason`, `SLSSetDockRectWithOrientation`,
   `SLSGetDockRectWithOrientation` (`dyld_info -exports`).
2. **AppKit asks the CoreDock SPI, not the window server.** **Read** (`dyld_info -imports` on AppKit): it imports
   `CoreDockGetRectAndOrientation` (ApplicationServices/HIServices) and `CGSGetRevealedMenuBarBounds`.
   `-[NSScreen visibleFrame]` is the screen frame minus the menu bar minus that Dock rectangle. Apps never see any
   "reserved" window or tag; there is nothing to set on a window.
3. **What it reports (measured).** `NSScreen.visibleFrame` and `CoreDockGetRect` follow the system Dock's *thickness
   on its edge* and ignore its length:

   | system Dock | visibleFrame inset | CoreDockGetRect |
   | --- | --- | --- |
   | autohide on (the DockDock replacement state, tilesize 1, delay 1000) | none (0 pt) | height 0, off screen |
   | autohide off, tilesize 1 | bottom 21 pt | 56 x 21 |
   | autohide off, tilesize 16 | bottom 36 pt | 273 x 36 |
   | autohide off, tilesize 48 | bottom 74 pt | 768 x 74 |
   | autohide off, tilesize 48, left / right | left / right 74 pt | 74 x 768 |
   | autohide off, tilesize 1, left | left 21 pt | 21 x 56 |
   | autohide on, any tilesize | none | height/width 0 |

   Menu bar on this Mac: top inset 33 pt (notch, `safeAreaInsets.top` 32). Everything that sizes windows reads this:
   the green button and double-click zoom, macOS 15+ tiling (Window > Move & Resize, drag to edge), Stage Manager,
   `NSWindow.constrainFrameRect(_:to:)`, and every window manager below.
4. **Is it communicable by others? Partly, and uselessly for AppKit (measured).** `SLSSetDockRectWithReason(cid, rect,
   reason)` is accepted by WindowServer from an ordinary process: a zero-height probe (x + 1 pt, no effect on any layout)
   was written, read back with `SLSGetDockRectWithReason` and restored (err 0, read back equal). But
   `CoreDockGetRectAndOrientation`, the path AppKit uses, kept answering with the Dock's own value after the write, so the
   write would not change `NSScreen.visibleFrame` in other apps. A non-zero reservation was deliberately **not** tried:
   it would have changed the layout of the real session. The only reader of the window-server rect that we found is yabai
   (`display_manager_dock_rect` uses `SLSGetDockRectWithReason` and `CoreDockGetAutoHideEnabled`).
   Verdict: private SPI, global state shared with the real Dock (which rewrites it on its own layout), no effect on the
   API every tool but yabai uses. Not adopted.
5. **No public API lets an app reserve screen space.** `NSScreen.visibleFrame` is read-only; there is no
   "work area" setter like Windows' `SPI_SETWORKAREA` or an `AppBar`. The documented behaviour is "excludes the Dock and
   menu bar". The only supported way to change it is for the real Dock to be present: not auto-hidden.

## 2. Can DockDock make `visibleFrame` right by keeping the macOS Dock "present"? (task 2 i)

Measured above: yes, the reservation is real and AppKit tools obey it, for any edge. But it is not clean:

- The reserved band is `tilesize + about 20-26 pt`: to cover DockDock's own strip (about 91 pt incl. gap) the macOS Dock
  would need a tile size near 64, and its pill (Finder, running apps, Trash, 768 pt wide at tilesize 48 with this Mac's
  apps) would be on screen next to or behind our bar. A pill at tilesize 1 is only 56 x 21 pt and reserves 21 pt, a quarter
  of what is needed: windows would still end 70 pt behind our bar.
- `static-only` does not shrink the reservation (measured: unchanged, rect 768 x 74).
- It undoes the 3.0 Mission Control sliver work (the Dock would be visible everywhere, with magnification and the system's
  bounce/launch settings back in play), and the macOS Dock's hit area would sit under DockDock's bar.
- It only reserves the Dock's own edge; DockDock's strip follows DockDock's edge, size, alignment and hover effect.
Decision: **not adopted**, no setting added. Not "clean, optional and restorable" in the sense of the brief.

## 3. What dock and bar replacements do

- **ExtraDock** ("Reserve Dock Space", its documentation): the same approach as DockDock. Needs Accessibility, checks
  overlap after the green button / title bar double-click, resizes the window to the free area; an optional "Active on
  Drag" also corrects manual drags. Only fixed docks.
- **uBar**: no reservation API either; its users report apps that "overlap uBar when maximised", partly cured by
  restarting uBar (MacRumors threads). **Reasoned:** the same limit.
- **SketchyBar / yabai / Bartender / Ice / notch apps**: none reserve space through the system. yabai's
  `external_bar main:<top>:<bottom>` and the tiling padding settings are the *window manager* being told by the user
  how much to leave; SketchyBar draws over the (hidden or transparent) system menu bar.
- **Window managers are told by the user.** Loop: Settings > padding, `externalBar`, top/bottom/left/right padding.
  Rectangle: `screenEdgeGapTop/Bottom/Left/Right` (Defaults.swift). yabai: `external_bar`, `*_padding`. AeroSpace:
  `outer.bottom` gaps. All of these are the supported "make room for my own bar" mechanism, and the immediate
  workaround for the colleague (bottom padding at the dock's height).

## 4. How the window managers compute the usable area and set frames (read from source, cloned to scratch)

- **Loop** (`MrKai77/Loop`, checked at 5d72ca4, 26 Nov 2026): the area is `NSScreen.visibleFrame`
  (`NSScreen+Extensions.swift: safeScreenFrame`, optionally minus the Stage Manager strip), converted to display
  coordinates and then reduced by `PaddingConfiguration` (user setting, default 0). No Dock logic of its own. With the
  macOS Dock hidden, `visibleFrame` is the full screen minus the menu bar, so *Maximize* = (0, menu bar, full width,
  to the bottom edge). Frames are set through Accessibility (`kAXPositionAttribute`, `kAXSizeAttribute`) by
  `WindowTransformAnimation`: an `NSAnimation`, 0.3 s, ease-out cubic, at the display's refresh rate, **one size write and
  one position write per step**, each a separate Accessibility event for observers; it temporarily switches
  `AXEnhancedUserInterface` off while writing. After the animation (or a non-animated write) it reads the frame back and
  **writes again** if it differs from the target (`WindowEngine.resizeWindow`: once for the same screen, plus a
  second after 25 ms when changing screens) and re-anchors windows that have a minimum size
  (`handleSizeConstrainedWindow`, `anchoredFrame`). On macOS 15+ it can instead press the system's Window > Move & Resize
  menu items (`useSystemWindowManagerWhenAvailable`), i.e. native tiling, which also uses `visibleFrame`.
  It never reacts to a later change by another app. Implication for us: a slow app makes the steps arrive far apart
  (each AX write to a busy Teams window waits for its answer), and the final write plus the read-back re-write arrive after
  everything else.
- **Rectangle** (`rxhanson/Rectangle`): `visibleFrameOfScreen` per action, minus `screenEdgeGap*` and `gapSize`; sets
  frames with AX position/size, order chosen per window (`ImmediateFrameOrder`), then a best-effort mover that retries and
  re-places windows that came out bigger than asked. No animation of its own.
- **AeroSpace**: `NSScreen.visibleFrame` per monitor (`MonitorInfo.visibleRect`), outer gaps from the user's config.
- **yabai**: the only one that reads the window-server dock rect (see 1.4) plus `external_bar` padding. Needs SIP
  pieces for some features; not relevant for ordinary users.
- **Magnet / Moom / BetterTouchTool / Raycast**: closed source; **reasoned** from their documented gap settings and from
  behaving identically to Rectangle on a hidden Dock: `visibleFrame` based, with user "screen edge gap" options.
- **macOS native tiling (Sequoia and later)**: done by the Dock/WindowManager against `visibleFrame` with the 8 pt
  margin option; the Window > Move & Resize menu commands do the same through the app's own AX handling.

## 5. What `visibleFrame` is on this Mac with DockDock's configuration (measured)

Installed config (autohide 1, delay 1000, tilesize 1): `frame (0,0,1728,1117)`, `visibleFrame (0,0,1728,1084)`. Bottom
inset **0**, left/right 0, top 33 (menu bar). `CoreDockGetRect` = (833,1117) 62 x 0. So **yes**: every window manager sees
the entire bottom edge as free, and a maximised window ends at y = 0 under DockDock's strip. This is by design of
"Replace the macOS Dock" and cannot be changed without keeping the macOS Dock visible (section 2). The fix therefore has
to be "put the window back afterwards", i.e. WindowClearance.

## 6. Conclusions

1. Nothing on macOS lets a third-party dock reserve space for other apps (no public API; the Dock-only SPI doesn't reach
   AppKit; keeping the macOS Dock present costs more than it gives).
2. Window managers cannot know about DockDock. Their supported answer is a user-set padding, which is the colleague's
   workaround today and should be in the docs.
3. DockDock's own answer (move windows afterwards) must therefore cope with how managers write frames: many writes,
   late answers from busy apps, a final write and a verifying re-write, apps with minimum sizes, maximised windows that
   cover a whole display when the menu bar is hidden. The pipeline offline reproduction and fixes are in
   `docs/audit/wm-compat.md`.

Sources: Loop, Rectangle, AeroSpace and yabai repositories on GitHub (read, cloned to scratch); ExtraDock documentation
(extradock.app/docs/respectdockspace.html); Apple's `NSScreen.visibleFrame` documentation; MacRumors uBar threads.
