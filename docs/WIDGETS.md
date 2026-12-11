# Widget candidates

What DockDock has, what macOS ships and what CoolDock lists, with what each one needs. Written 9 Dec 2026, updated 10 Dec with the CoolDock research ([research/cooldock-widgets.md](research/cooldock-widgets.md)).

**Sources and how far to trust them.** The macOS list is what Apple's own apps offer as desktop and Notification
Center widgets (Apple marketing pages confirm Clock, Calendar, Reminders and Weather on the Tahoe desktop; the rest is
from using the system, so treat it as "as far as we know"). CoolDock is a paid second dock; third-party listings
([AlternativeTo](https://alternativeto.net/software/cooldock/about/), [Gappsy](https://www.gappsy.com/tools/cooldock/),
[Toolradar](https://toolradar.com/tools/cooldock)) say 160+ widgets in about 20 categories (music, to-dos, reminders,
calendar, weather, clocks, timers, CPU/RAM/battery/storage/network stats, search, screenshots, files, bookmarks, quick
toggles, clipboard, AirDrop, a file shelf) plus service tiles (GitHub, Shopify, Linear, analytics). There is no official
full list, so the "CoolDock" column is a best guess.

**Rules for new widgets** (from [AUTOPILOT.md](AUTOPILOT.md)): optional permissions only, a clear "needs permission"
state instead of failing, no timers or polling while the widget isn't on screen, no network calls beyond the ones in
[audit/widgets.md](audit/widgets.md) (Open-Meteo for Weather, Forecast, Wind and Sun Times; CoinGecko for Crypto Ticker), so no public-IP,
stock or sports widgets until Harald decides otherwise. Pure logic gets a check in `Sources/SelfTestWidgets.swift`.

Effort: S under an hour, M a few hours, L a day. Status: **have** (shipped), **later**,
**skip** (with the reason).

## Widgets DockDock already had

| Widget | Source | Permission |
| --- | --- | --- |
| Clock, Analog Clock, Flip Clock, World Clock, Time Zones, Date, Month Calendar, Sun Times | macOS + CoolDock | none |
| Next Meeting, Outlook (meetings) | macOS (Calendar) + CoolDock | Calendars |
| Weather | macOS + CoolDock | network (city lookup) |
| Timer, Countdown, Progress, Pomodoro, Stopwatch, Drink Water | CoolDock + ours | none |
| Reminders | macOS + CoolDock | Reminders |
| To-Do List, Note, Snippets, Bookmarks, Shortcuts, Calculator, Quote of the Day | macOS (Notes, Shortcuts) + CoolDock | none |
| Crypto Ticker, Internet Speed | CoolDock | network, started by the user for speed |
| Volume, Mic Mute, Sound Devices, Keyboard Layout, Dark Mode, Keep Awake, Show Desktop, Eject, Quick Actions | CoolDock | Automation for some |
| Now Playing | macOS (Music) + CoolDock | Automation |
| Battery, CPU & RAM, Storage, Network, Uptime, Bluetooth Batteries | macOS (Batteries) + CoolDock | none |
| Color Picker, Screenshot, Clipboard (25-item history), Trash, File Shelf, Recent File, Emoji, Converter, QR Code | CoolDock + ours | none |
| AI Agents, Ask AI | ours | none |

## Added on 10 Dec (motion and the CoolDock gap)

Each has a tile, a gallery blurb, sample data for previews and a check in `Sources/SelfTestMotion.swift`.
"Motion" says when it moves: **live** = while the dock shows, **hover** = under the pointer and for 4 s after the dock
comes out, **started** = only after you start it. Nothing moves under Reduce Motion, in a hidden dock, or in a gallery
preview that isn't hovered.

| Widget | Source | Needs | Motion | Popover |
| --- | --- | --- | --- | --- |
| Ring Clock (`ringClock`) | CoolDock (Ring clock) | nothing | rings sweep once a second | big face, week and day of the year |
| Pixel Clock (`pixelClock`) | CoolDock (Pixel clock) | nothing | dots fade between digits | none (menu: 12 or 24 hours) |
| Overlap Clock (`overlapClock`) | CoolDock (Overlap clock) | nothing | digits roll | none (menu: 12 or 24 hours) |
| Binary Clock (`binaryClock`) | ours | nothing | dots fade | none |
| Year Dots (`yearDots`) | ours | nothing | today's dot breathes on hover | the year by month, days and weeks left |
| Forecast (`forecast`) | CoolDock (hourly, 7 days) | network: the Weather tile's Open-Meteo request, nothing extra | icon animates on hover | week with highs and lows, wind, UV, sun |
| Wind (`wind`) | CoolDock (weather: wind) | network: the Weather tile's Open-Meteo request | needle sways on hover | speed, direction, feels like |
| Week Strip (`weekStrip`) | CoolDock (calendar) | Calendars | none | meetings per day |
| Agenda (`agenda`) | CoolDock (Agenda) | Calendars | countdown ring sweeps | next days, Join buttons |
| CPU, Memory, Network Graph (`cpuGraph`, `memGraph`, `netGraph`) | CoolDock (system charts) | nothing | the line scrolls (10 fps, live) | bigger graph, now, average, peak |
| Posture (`posture`) | CoolDock | nothing (plays a system sound) | figure slouches, springs up | interval choice |
| Breathe (`breathe`) | ours | nothing (plays a system sound at the end) | circle breathes (started) | pattern and length |
| Habit Tracker (`habits`) | CoolDock (added in 1.8) | nothing | ring fills, check pops | last 28 days, streaks |
| Metronome (`metronome`) | CoolDock | nothing (system sounds) | pendulum swings (started) | tempo, beats per bar, tap tempo |
| Soundscape (`soundscape`) | CoolDock (Background Sounds) | nothing; sound is made on the Mac | bars dance (started) | sound, volume, sleep timer |
| Quick Search (`quickSearch`) | CoolDock (Search) | nothing; Spotlight decides what you may find | none | search field and results |

Motion on existing widgets: Clock and Battery digits roll, Analog Clock second hand ticks with a spring, Weather
tile has the animated picture, Now Playing has equaliser bars, Battery fill glides and shimmers while charging.

**Needs a hands-on look** (only checked as stills and in tests): the Weather tile and Forecast animation, the analog
second hand's spring, Now Playing bars, Battery shimmer, Posture, Breathe, Metronome and Soundscape (sound and
timing), Quick Search results, Agenda with real calendars.

## Candidates

| Widget | Source | Needs permission? | Effort | Status |
| --- | --- | --- | --- | --- |
| Battery Health (health %, cycles, temperature) | ours | no | S | have (`batteryHealth`) |
| CPU Cores (per-core load) | CoolDock-style | no | S | have (`cpuCores`) |
| Memory (pressure, app/wired/compressed, swap) | CoolDock-style | no | S | have (`memory`) |
| Thermal State and Low Power Mode | ours | no | S | have (`thermal`) |
| Volumes (free space per disk) | ours | no | S | have (`volumes`) |
| Wi-Fi (signal, rate, name) | CoolDock-style | name needs Location, degrades | M | have (`wifi`) |
| VPN state and toggle | ours | no | S | have (`vpn`) |
| Local IP (click to copy) | ours | no | S | have (`localIP`) |
| Top Processes | ours | no | S | have (`topProcesses`) |
| About This Mac (chip, RAM, macOS, serial) | ours | no | S | have (`aboutMac`) |
| Time Machine (last backup, Back Up Now) | ours | no | S | have (`timeMachine`) |
| Sleep & Screen Saver actions | ours | no | S | have (`powerActions`) |
| Hidden Files toggle | CoolDock-style | no | S | have (`hiddenFiles`) |
| Desktop Icons toggle | ours | no | S | have (`desktopIcons`) |
| Dice & Coin (2d6+3 notation) | ours | no | S | have (`dice`) |
| Generators (UUID, password, lorem ipsum) | ours | no | S | have (`generator`) |
| Text Tools (plain text, case, trim on the clipboard) | ours | no | S | have (`textTools`) |
| Week Number (week, day of year, quarter) | ours | no | S | have (`weekNumber`) |
| Moon Phase | ours | no | S | have (`moonPhase`) |
| Mac Tips (keyboard shortcuts, one a day) | macOS (Tips) | no | S | have (`macTips`) |
| Counter (tap to count, resets daily) | ours | no | S | have (`counter`) |
| Eye Break (20-20-20 reminder) | ours | no | M | have (`eyeBreak`) |
| Focus (current Focus, open settings) | macOS (Focus) | Full Disk Access to read the state | M | have (`focus`) |
| CPU temperature and fan speed | CoolDock | would need private SMC/HID sensors | L | skip: no public API, see Thermal State |
| Display brightness | CoolDock | no public API on Apple Silicon | M | skip |
| Public IP | CoolDock-style | network | S | skip: no network calls (AUTOPILOT) |
| Stocks | macOS | network | M | later, needs the network decision |
| Sports, News | macOS | network | M | later, same |
| Screen Time | macOS | no public API | L | skip |
| Podcasts, Photos (memories) | macOS | Automation / Photos | M | later |
| Home, Find My | macOS | HomeKit / private | L | skip |
| Maps / Transit | macOS | network, Location | L | skip |
| Freeform | macOS | no API | L | skip |
| Tips | macOS | no | S | have (`macTips`, see Mac Tips) |
| Shortcuts | macOS | no | S | have |
| Weather radar | VISION.md | network | M | later |
| Music queue | VISION.md | Automation | M | later |
| Calendar next event | macOS | Calendars | S | have (Next Meeting) |
| World clocks, several zones | macOS (Clock) | no | S | have (Time Zones, World Clock) |
| Clipboard history | CoolDock | no | S | have (25 items; a dedicated Text Tools widget adds transforms) |
| Empty Trash with count | CoolDock-style | Automation | S | later (the Trash widget empties it; the count needs Full Disk Access) |
| Screen recording shortcut | CoolDock | would prompt for Screen Recording | S | skip: the Screenshot widget opens the capture toolbar |
| Business tiles (GitHub, Shopify, Linear, analytics) | CoolDock | accounts, network | L | skip |
| Visibility triggers (show a tile only while playing, on high CPU, low battery, before meetings) and a Hidden Widgets menu | CoolDock | none | M | later: touches the strip and the dock models, see research/cooldock-widgets.md |
| Voice Memo, Quick Contacts, Recent Photo, Keyboard Lock | CoolDock | Microphone, Contacts, Photos, Accessibility | M | later |
| Wallpaper widget, Custom GIF | CoolDock | system change / content source | M | skip |
| Scripted widgets (manifest + script) | VISION.md | none | L | later (3.0) |
