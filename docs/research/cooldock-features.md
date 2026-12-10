# CoolDock: everything that is not a widget (10 Dec 2026)

Widgets and animations are covered by the cooldock-widgets agent (see [../WIDGETS.md](../WIDGETS.md)). This is the rest:
layout, screens, profiles, privacy, settings structure, onboarding, themes, interaction polish, performance claims, and
the way the product is presented. Ranked at the end by wow divided by effort for DockDock.

**Sources, and their limits.** Read on 10 Dec 2026: [cooldock.app](https://cooldock.app/) (features, pricing, FAQ),
[/updates](https://cooldock.app/updates) (the full changelog, Jun to Nov 2026, v1.2 to v2.2.4),
[/roadmap](https://cooldock.app/roadmap) (public, with votes), [/reviews](https://cooldock.app/reviews),
[/guides](https://cooldock.app/guides), and the docs pages Quick Start, General, Layout, Appearance, Shortcuts, Apps & Folders and Profiles
under [/docs](https://cooldock.app/docs), plus [AlternativeTo](https://alternativeto.net/software/cooldock/about/).
**Not found:** Reddit, Hacker News or any independent hands-on review (searches returned only directory listings:
Gappsy, Toolradar, Peerlist, HuntScreens, Hunted). I could not run the app, so everything about the *look* of its
Settings window is inferred from its documentation, which names sections and copy but does not describe the visuals.
Treat design conclusions below as "what the docs reveal", not as a screenshot review.

## 1. What CoolDock is

A second Dock (by Appit Studio, who bought it from its first developer on 2 Sep 2026) that normally sits *beside* the
macOS Dock, with a "Replace the macOS Dock" scenario. macOS 14+, Apple silicon and Intel. One-time price: one year of
updates 14.99 EUR, lifetime (one year of updates) 29.99 EUR, 2 or 3 Macs 49.99 or 59.99, Forever 99.99 for 5 Macs;
14-day refund. The home page shows CSS Design Awards badges and a 90-second video; it has a public roadmap with
votes, a feedback form, a reviews page, a changelog page, docs, guides and a press page. It claims "local first",
no telemetry and permissions only when a feature needs them.

## 2. Non-widget features, with how we compare

| CoolDock feature | What it does | DockDock today | Verdict |
| --- | --- | --- | --- |
| **Layout "scenarios"** | Seven named presets in Settings ▸ Layout and the menu bar: Swap at the Bottom (recommended), Reveal at the Bottom, Fixed (six screen positions), Reveal on Top, Replace the macOS Dock, Replace & Auto-Hide, Floating. Each sets the macOS Dock's auto-hide for you | Per dock: edge, alignment, distance, visibility (always / auto-hide / hide when covered), replace the macOS Dock as one switch | They win on **discoverability**: one named choice instead of four settings. We win on freedom (any number of docks, any edge). Gap: a "Where should this dock live?" preset row |
| **Reserve Dock Space** (+ "also after dragging") | Keeps windows out of the dock band, Accessibility, not while floating | `keepWindowsClear`, clearance agent hardened it tonight | Parity |
| **Hide on Window Hover** | Fades when a window overlaps, per display, clicks pass through | "Hide when a window covers it" (Intellihide) | Parity |
| **Hide During Fullscreen**, **Show at Screen Edge While Hidden** | On by default; edge reveal opt-in | Same, layered detection | Parity or better |
| **Screens pane** | One display, selected displays, or a copy on every display; remembered across sleep, reconnects, clamshell | Each dock picks its display; pointer-follow mode | Parity; their "copy on every display" in one click is nicer than adding a dock per display (gap, S-M) |
| **Profiles** (up to 8) | Switch by hover tabs, swipe, ⌃⌥⌘ + digit, a **profile link**, **Shortcuts actions** and **Focus filters**; rename, duplicate, export, copy link, reorder; profile *appearance* still a roadmap item with 7 votes (the top "Planned" item) | Profiles with menu, swipe, ⌃⌥⌘1-9, per-dock look | Gap: **links / Shortcuts / Focus** triggers. This is cheap for us (a `dockdock://` URL) and makes "Work profile when the Work Focus is on" possible without a permission |
| **Export / Import profiles, Backups, Restore with preview** | Move to another Mac; imports never replace existing; restore shows what changes first | Theme export/import; no dock/profile export (ROADMAP Later, M) | Gap, M. Robustness agent area for backups |
| **Export Diagnostics** | Redacted local report, nothing uploaded; later versions add update logs and badge detail | Full-Screen Diagnostics and Window Clearance report only | Gap: one general "Copy Diagnostics" for support, S-M. High value for a public launch |
| **Reset Layout** (menu bar) | Recovers a lost dock: one display, centred floating bar, restores macOS Dock, turns off the risky options | The macOS Dock always comes back on quit or crash; no one-click "recover my docks" in the menu | Gap, S. A single menu item matches the "never trap the user" promise |
| **Privacy pane** | "Hide dock from screen sharing and recordings", encrypted local file option, permissions explained *before* macOS asks | Shipped tonight: Hide Docks from screen sharing. Permissions are explained in the first-run checklist | Parity after tonight |
| **Click behaviour** | Click the active app hides it (off by default); an app with no window on this desktop opens one; an app with all windows minimised **restores them** (this broke twice and was fixed in 2.2.1, 2.2.2 and 2.2.4) | Click-active-to-hide; reopen event only | Gap, S-M: restore minimised windows on click (Accessibility). Needs live checking per app, so not shipped blind |
| **Window layout controls in previews** | Full screen, halves, corners on hover; can be turned off; places windows on their own display | Shipped tonight (halves, Fill, quarters) | Parity |
| **Previews on hover or with ⌥/⌘/⌃** | Setting in Dock ▸ Apps; blank previews explain a missing Screen Recording permission | Hover with delay; no modifier-only mode | Gap, S: a "hold ⌥ to preview" choice |
| **Pin a window** | A preview can be pinned to become its own dock tile | none | Gap, L (it is the minimised-tiles problem again) |
| **Running apps cluster** | Left / right / before / after the pinned apps / hidden, individual tiles or one folder; hidden by default on new installs | `showRunning` per dock | Gap, M |
| **Context menus** | New Window, Incognito, Chromium profiles, Open Recent, Get Info, Force Quit, Remove, Add to Folder | Windows, Options, Recents, Hide, Quit, ⌥ alternates | Gap: app-specific commands read from the app (L) |
| **Folders** | Colour (11 presets, custom), custom icon, in-dock gallery with search, sort, file-type filters, breadcrumb | Stacks fan/grid/list, sort, Open in Finder | Gap: folder colours (S-M); their gallery search is the widget agent's kind of work |
| **Spaces and separators** | A spacer item and dividers in the dock | one divider | Gap, S |
| **Styles** | Light Glass, Dark Glass, Liquid Glass (macOS 26+), White, Black, Transparent with a separate widget surface; 150+ wallpapers via a partner site; wallpaper cycling | Liquid Glass, Midnight, Neon, Fjord, Sunset, Paper … and a **theme editor** with export/import | We win: user-made themes are an area they do not have |
| **Reduce transparency** | A switch that swaps blur for solid fills; automatic when macOS Reduce Transparency is on | The dock's blur is an `NSVisualEffectView`, which macOS turns opaque by itself when Reduce Transparency is on; our own tints and glows on top are not adjusted, and there is no switch for people who want solid fills without the system setting *(not verified by eye)* | Small gap, S: a theme-level "solid background" switch, plus checking the tints with the system setting on |
| **App appearance** | Auto / Light / Dark for their own windows | follows the system | fine |
| **Fit** | Adapt Size (shrink icons before scrolling) or Scroll | scroll | Gap, S |
| **Hide/show shortcut** | ⌃⌥⌘D | ⌃⌥⌘D | Same |
| **AI Assistant (MCP)** | Claude, Codex, Cursor and others can read, and with "Allow changes" configure the dock | none | Gap, but a niche; not for 3.0 |
| **Licensing, updates** | In-app activation, portal, updates | Free, signed self-updates | We win on price and trust |

## 3. Settings window, onboarding and copy (what the docs reveal)

**Structure.** Settings pages, in the order the docs list them: General, Dock (click behaviour, running apps, previews),
Layout, Screens, Appearance, Profiles, Shortcuts, Privacy, AI Assistant, License. Ours: Docks, Content, Layout, Theme, General,
Shortcuts, About. They split *where the dock goes* (Layout) from *which displays* (Screens) from *how it looks*
(Appearance); we mix per-dock geometry with the look in Layout and Theme. A short list of why theirs reads well:

1. **Scenario first.** Layout opens on named situations ("Swap at the Bottom, recommended"), not on numbers. Each says in one line what happens to the macOS Dock.
2. **Status next to the control.** Layout shows whether the macOS Dock currently auto-hides and offers "Turn On Dock Auto-Hide" when the scenario needs it, plus "Restore Original macOS Dock". The row states the *consequence* and fixes it in one click. Our onboarding checklist does this for permissions only.
3. **Dependencies are written on the setting.** "Requires Accessibility", "Unavailable while floating", "Choosing Reserve Dock Space turns it off." No setting silently does nothing.
4. **Copy.** Sentence-case section headings, one lead sentence per section, second person, bold UI names with arrows (Settings → General), verbs on buttons. The 2.4 redesign already cut ours to a title plus (i); keep that and add the dependency lines.
5. **Recovery lives in the menu bar**, not in Settings (Reset Layout, Layout presets, Export Diagnostics).
6. **Setup is a story, not a form.** Quick Start: open the widget browser, add a few, rearrange (⌘-drag or plain drag), pick a layout, set the look, learn two shortcuts, optionally connect an AI assistant. Permissions are explained *before* the system prompt, and each only when its feature is turned on.

**What we do better.** Per-dock everything, the dock map, edit-in-place, the theme editor with live preview over three desktops, a widget gallery with real previews and a settings snapshot test harness. Their roadmap says a "layout gallery / ready-made templates" and "copy layouts between Macs" are still requested; so is "profiles that include appearance".

## 4. Themes

Six style presets and wallpapers; no user-made themes and no theme sharing. Their only per-element colouring is on widgets (Colorful or Monochrome) and a few colour pickers added in 2.2.3. We are ahead with the editor, the file format, three built-in dark and light variants. Possible gap: "monochrome widgets" as a one-switch look (widget-agent territory).

## 5. Interaction polish worth noticing (from their changelog)

The 2.x release notes read like a list of things that go wrong in a dock, which is why they are useful to us:

* Clicks beside a revealed auto-hide dock must reach the app underneath; hidden docks must pass clicks through.
* Reserve-space recovers by itself from stuck windows; windows must be tiled on *their* display.
* All docks return after screensaver, lock, display sleep, Spaces, Mission Control, full screen, Sidecar.
* "Discord-style" badges show a dot, not a "1"; badges clear when apps quit; menu-bar-only apps get no running dot.
* The macOS Dock must not flash under theirs in Replace mode; quitting restores the user's Dock settings.
* Each tile handles its own hover and clicks (fewer view invalidations on big docks).
* Safari, Chrome web apps and Chrome Beta/Dev/Canary appear with running apps.

We already handle several (restore on quit, shrink for Mission Control, return after wake). Worth a quick audit by the
robustness agent: dot instead of "1" for Discord-style badges, running-app oddities (web apps, menu-bar-only apps).

## 6. Performance claims

None numeric. Claims are "lower CPU while idle" (2.1.1, 2.2.3), "smoother hover, reveal and profile switching", "much
less disk writing, with size limits for caches, clipboard history and backups" (2.2.1) and "lighter pop-ups". We *measure*
idle in the self-test (two docks: under 2 frames a second, under 2 % of a core; measured 0 wakeups, about 0.02 %). That is a
**claim we can print**: "0 wakeups while nothing moves".

## 7. The product's own presentation

Features grid ("Everything useful, one Dock away"), a 90-second video, widgets by audience (founders, developers,
creators, daily focus), seven short testimonials, awards badges, a pricing table with a lifetime ladder, a FAQ of 13
questions, a public changelog with every fix, a public roadmap with votes (the most-voted item is community widgets, 15
votes; second is profiles including appearance, 7). The credibility comes from the changelog and roadmap, not the
claims. For us: README and CHANGELOG already carry it; a GitHub Discussions "Ideas" board would give the voting for free.

## 8. Ranked gap, wow divided by effort

| Rank | Gap | Wow | Effort | Done tonight? |
| --- | --- | --- | --- | --- |
| 1 | Window layout buttons in previews and a Move & Resize menu | high | M | yes |
| 2 | Hide from screen sharing | medium (presenting, streaming) | S | yes |
| 3 | Layout scenarios as the first thing on the Layout page, with the macOS Dock's state and a fix button | high | M | no; Settings UI belongs to the settings-qa agent |
| 4 | Profile triggers: `dockdock://profile/<name>` for Shortcuts, Focus automations, scripts | high for power users | M | see audit doc |
| 5 | General "Copy Diagnostics" (redacted) | medium, big for support | S-M | see audit doc |
| 6 | One-click "Reset layout" in the menu bar menu | medium | S | see audit doc |
| 7 | Solid-background switch and an Increase Contrast pass over the tints (the blur already follows Reduce Transparency) | medium | S-M | no |
| 8 | Preview only while holding ⌥/⌘/⌃ | low-medium | S | no |
| 9 | Click restores minimised windows; apps with no window on this desktop open one | medium | S-M, live-only | no |
| 10 | Export/import a dock or profile as a file, backups with preview | medium | M | no (ROADMAP Later) |
| 11 | Pin a window as a tile | high | L | no |
| 12 | Running-apps cluster options; folder colours; spacer item; Adapt Size | low-medium | S-M each | no |
| 13 | App-specific menu commands (New Window, Incognito, browser profiles) | medium | L | no |
| 14 | AI assistant (MCP) access to the config | niche | L | no |
