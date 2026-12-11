# CoolDock widgets: research, gap list, what we built

Written 10 Dec 2026 for the 3.0 release. Question: what does CoolDock (cooldock.app, now made by Appit Studio) do with
widgets, how does it present them, and what should DockDock take.

## How far to trust this

CoolDock's own pages are thin on visuals. The site is a text summary plus static screenshots and two YouTube
videos; the widget library, the docs and the changelog name widgets and options but almost never describe how a tile
looks or moves. I could not watch the videos. So:

- **Observed (stated on cooldock.app):** the widget names, categories, options, permissions, visibility triggers,
  pricing, changelog, roadmap, testimonials. Pages read: `/`, `/widgets`, `/widgets/clock-app-for-mac`,
  `/widgets/pomodoro-timer-app-for-mac`, `/guides/160-widgets-for-mac`, `/updates`, `/roadmap`, `/reviews`,
  `/docs` (index), `/docs/widgets`, `/docs/customizingwidgets`, `/docs/permissions`, `/press`; Product Hunt and
  third-party listings (Gappsy, Toolradar, AlternativeTo). `/docs/integrations` returned a 503. Nothing useful
  turned up on Reddit or Hacker News, and there is no App Store listing (the dock needs permissions the sandbox
  doesn't allow; "Another Dock" in the App Store is an unrelated app).
- **Reasoned (not stated anywhere):** how an individual tile animates. The site says nothing about animation.
  Where this document describes motion it is either from a testimonial or Product Hunt comment ("snappy", "glass
  style", "music controls above the separator") or our own judgement of what a good version looks like.

## What CoolDock is

A paid second dock that sits beside the macOS Dock (it can also replace it, with the macOS Dock hidden). Live widgets,
apps, folders, bookmarks, quick actions, profiles you swap with a two-finger swipe, floating layouts, a wallpaper
library for the glass styles. 160+ widgets in about 20 categories. €14.99 a year, €29.99 lifetime (one year of
updates), €99.99 "Forever Edition" (all updates, 5 Macs). 14-day refund. Awards: CSS Design Awards, Awwwards listing.
Acquired by Appit Studio from its original author in September 2026. Reviewers praise breadth of widgets, profiles,
stability and fast support; the one criticism is "rough edges".

## How they present widgets (the common model)

From `/docs/widgets` and `/docs/customizingwidgets`:

| Aspect | CoolDock |
| --- | --- |
| Tile | A glass card the size of an icon or wider. Sizes are adjustable; the dock shrinks tiles to fit ("Adapt Size") or scrolls. |
| Click | Does the widget's main action, or opens an **expanded mini window** (a folder opens a gallery inside the dock, an app shows live window previews). Clickable Music, Calendar and Weather tiles were a roadmap item they shipped. |
| Hover | A label, compact controls, or a preview. 2.0.8 added "per-tile hover and click reactions". |
| Right-click | Customize (durations, locations, symbols, calendars, accounts, colours), Refresh, open the service, visibility, remove. |
| **Visibility triggers** | A tile can hide until it matters: *show while playing*, *when CPU is high*, *when memory is high*, *when temperature is above 80 °C*, *on low battery*, *before meetings*, *while in a Zoom meeting*. A "Hidden Widgets" menu lists what is currently hidden. Temperature widgets have a "Show When Above" threshold with hysteresis ("stays until the reading drops a few degrees below"). |
| Conditional by hardware | Battery only on Macs with a battery; AirPods and Apple Watch only while connected; App Volume only where supported. |
| Setup panel | A widget that needs an account, location, symbol or folder shows a setup panel first. |
| Permissions | Asked only when a widget that needs it is added; explained before the macOS prompt; encrypted local storage option. |
| Look | "Clean glass-style macOS design", Liquid Glass style, per-widget colour pickers, custom wallpapers behind glass. |

## CoolDock's widget catalogue, as listed

Categories are theirs. "DockDock" is our status after this work (`have` = shipped before tonight, `new` = built tonight,
`gap` = not built, with the reason).

### Apps, files and quick access

| CoolDock widget | DockDock |
| --- | --- |
| Apps and folders (gallery in the dock), App Switcher, Bookmarks | have (stacks, window previews, Bookmarks) |
| File Shelf (Quick Look on Space) | have (File Shelf) |
| Files and Downloads, Recent Photo | have (Recent File); Photos needs PhotoKit: gap |
| Search | **new** (Quick Search, Spotlight index) |
| Dropbox | gap: account and network |

### Productivity and daily focus

| CoolDock widget | DockDock |
| --- | --- |
| Pomodoro (focus, short and long break, rounds) | have |
| Drink Water | have |
| Posture reminder | **new** |
| Habit Tracker (added in 1.8) | **new** |
| Clicker, Metronome, Focus Timer | Counter, Timer have; Metronome **new** |
| Breathing / guided breaks | **new** (Breathe) |
| Progress (day, month, year) | have |
| Notes, Reminders, Todos (Todoist, Linear) | have (Notes, Reminders, To-Do); Todoist and Linear gap: accounts |
| Calendar and Meetings, agendas, Zoom Meeting, Teams join links | have (Next Meeting, Outlook); Agenda **new** |
| Mail, Gmail unread | gap: Mail needs Automation and a scripting dictionary that changes; Outlook has the unread badge |
| Quick Contacts (Contacts permission) | gap: Contacts permission, low demand |

### Time

Digital, analog, flip, **pixel**, **ring**, **overlap** and world clocks, each with seconds and date on or off, colours,
sizes. DockDock had digital, analog, flip, world and Time Zones; **new**: Pixel Clock, Ring Clock, Overlap Clock, Year Dots.

### Weather

"Conditions, wind, sun cycle, hourly forecast"; separate *Today* and *7 Days* tiles; custom city without Location
Services (2.0.3). DockDock had a one-line Weather tile (temperature and an SF Symbol) and Sun Times. **New**: animated
weather icons on the tile (rays, clouds, rain, snow), and a Forecast widget (hourly strip and the coming days) from the
same Open-Meteo request the Weather tile already makes.

### System

CPU, RAM, network, temperature and top-app *charts*; battery, storage, mic status; Audio Controls, Quick Toggles,
Clipboard, Screenshots, Voice Memo, Emoji, Converter, Calculator, Color Picker, App Volume, Keyboard Lock.

| CoolDock widget | DockDock |
| --- | --- |
| CPU, RAM, network charts | **new** (CPU, Memory and Network Graph: scrolling sparklines) |
| Top apps | have (Top Processes) |
| Temperature (Show When Above) | skip: needs private SMC/HID sensors; Thermal State is the public substitute |
| Battery, Storage, Mic | have |
| Audio Controls, Volume, App Volume | have (Volume, Sound Devices); per-app volume skip: private |
| Voice Memo | gap: Microphone permission and a recorder UI; later |
| Keyboard Lock | gap: needs an Accessibility event tap |
| Background Sounds (2.0.1, volume and looping fixes) | **new** (Soundscape: noise synthesised on the Mac, no files, no network) |
| Wallpaper widget and library | gap: changing the wallpaper is a system change and the library is a paid asset feed |
| Custom GIF widget | gap: low value without a content source |

### Media

Now Playing (Apple Music, Spotify, Cider, YouTube tabs, "any app on the system Now Playing surface"), YouTube Video,
Background Sounds. DockDock has Now Playing for Music and Spotify; **new**: animated equaliser bars while a track plays.

### Business, developer, AI usage, social

Revenue and analytics (Stripe, Shopify, Polar, Dodo, Plausible, DataFast, Simple Analytics, Dub, Resend, Supabase),
GitHub, Linear, Dropbox, Home Assistant, ten AI-usage tiles (Claude, Codex, Cursor, Copilot, Antigravity, GLM, Grok,
OpenCode, Gemini API, Perplexity; "percent used or remaining", click to refresh), X/YouTube/TikTok follower tiles,
Crypto and stock charts. All need accounts or API keys and the network. **Skip**: DockDock's rule is that nothing
leaves the Mac except the update check and the few off-until-added widgets. (Crypto Ticker and Weather already exist.)

## What DockDock already had (77 widgets)

See [../WIDGETS.md](../WIDGETS.md). The overlap with CoolDock is large for clocks, timers, system health, files and
tools. We were missing: the visual clock styles, graphs (we only had bars), the forecast, wellness widgets (posture,
breathing, habits), sound widgets, search, and **motion**.

## Gap list, ranked by wow / effort

1. **Motion in the widgets we already have** (S to M). Digit roll on clocks and counters, a ticking second hand with
   spring, animated weather icons, equaliser bars, a charging shimmer on the battery, smooth ring sweeps. Biggest
   difference in how "alive" the dock feels, cheapest to do once there is a shared kit. Built: `WidgetMotion.swift`.
2. **Scrolling system graphs** (S). CPU, memory and network as a live sparkline. CoolDock leads its System category
   with charts; our bars said less. Built.
3. **Clock styles** (S each): Pixel, Ring, Overlap. Three of the seven clock faces CoolDock names. Built.
4. **Hourly and multi-day Forecast** (M). Reuses the Weather request. Built.
5. **Wellness set** (S each): Posture, Breathe, Habit Tracker, Metronome. Cheap, animated, no data. Built.
6. **Soundscape / Background Sounds** (M). Wow because it needs no files. Built.
7. **Search** (M). Spotlight-backed. Built.
8. **Visibility triggers** (M, touches the dock's strip and models, so not in this lane): "show when CPU is high / on low
   battery / before meetings / while playing", plus a Hidden Widgets menu. Recommended next; a widget-level config key
   (`config["show"]`) plus a filter in the widget strip would do it.
9. **Per-tile hover and click reactions** (M): needs a decision about the dock's hover model; not widget-local.
10. **Service tiles** (L, off the table): revenue, analytics, AI usage, social. Accounts and network.
11. **Voice Memo, Quick Contacts, Recent Photo, Keyboard Lock** (M each): each needs a permission DockDock does not
    otherwise ask for.

## What we built from this (tonight)

**Motion kit** `Sources/Widgets/WidgetMotion.swift`: one switch decides whether anything moves
(`WMMotion.animating`): the dock must be showing, Reduce Motion must be off, and a gallery preview only moves while
the pointer is over its card. Pieces: `WMLive` (a 24 fps phase clock that does not run otherwise), `.wmRoll` (digit
roll), `WMRing`, `.wmPop`, `.wmShimmer`, `WMSparkline`, `WMEqualizer`, `WMWeatherIcon`, `WMSecondHand`, `WMBatteryGlyph`. Ambient motion (weather, shimmer) plays while the pointer is
over the tile and for 4 s after the dock appears; graphs, the equaliser and started timers run only while a dock shows.

**Applied to existing widgets** (small edits): Clock and Date digits roll; Analog Clock second hand ticks with a spring;
Weather tile uses the animated icon; Now Playing gets equaliser bars; Battery fills and shimmers while charging;
Weather's single Open-Meteo request now also carries wind, feels-like, 24 hours and 7 days (no new network call).

**18 new widgets** (data source and permission in [../WIDGETS.md](../WIDGETS.md)): Ring Clock, Pixel Clock, Overlap Clock,
Year Dots, Binary Clock, Forecast, Wind, Agenda, Week Strip, CPU / Memory / Network Graph, Posture, Breathe, Habit
Tracker, Metronome, Soundscape, Quick Search. Only Forecast and Wind use the internet (the Weather request); Agenda and
Week Strip use Calendars; Soundscape plays audio (no files, no permission).

## Notes for the README owner

- The widget count in the README ("more than 70 live widgets") goes up with the number of new widgets in the
  CHANGELOG's Unreleased section; use the real count from `WidgetKind.allCases.count` after the last merge.
- The CoolDock comparison row can say: *"CoolDock lists 160+ widgets, about half of them service tiles (revenue,
  analytics, AI usage, social) that need accounts. DockDock's widgets are local-first and animated; it adds a full
  dock replacement, several docks and open source."* Both halves are checkable on cooldock.app/widgets.
- Do not claim "more widgets than CoolDock". Do not claim anything about how CoolDock animates; their site does not say.

## What to look at by hand

Everything animated was checked in a still snapshot and in logic tests only; nothing was watched live. The list is in
the final report and in `docs/WIDGETS.md` ("Needs a hands-on look").
