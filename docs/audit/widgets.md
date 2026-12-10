# Widget audit (10 Dec 2026)

All 77 widgets were read against `docs/AUTOPILOT.md` and `docs/WIDGETS.md`: sources, models, timers, processes, permissions, config, accessibility. Tiles were rendered with `--snapshot-widgets … --sizes 24,40,128` (dark live row and light gallery row; AppKit-backed views such as the File Shelf draw a placeholder in that tool, see AUTOPILOT.md). **Nothing here was tried with a real mouse, a real permission prompt, a real network outage or a real second time zone**; the list at the end says what to try by hand.

Legend: *tile ok* = no clipping or overlap from 40 pt up; at 24 pt text-heavy tiles are tiny but never overlap (inherent to a 24 pt icon). *perf* lists what runs and when. The app's locale is deliberately British English with a 24-hour clock, Monday-first weeks, Celsius and SI units (`AppLocale.swift`), so every date, time and number goes through `appLocale`; comma decimals are accepted as *input* (Calculator, Timer, Converter).

| Widget | Tile | Popover | Permission / network | Offline | Empty state | Light/dark | Locale | Perf | Verdict |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Clock | ok | - | none | - | - | ok | 24 h, en_GB | fixed: 1 Hz -> once a minute | fixed |
| Analog Clock | ok | - | none | - | - | ok (fixed white face) | - | fixed: seconds hand optional (menu), aligned to the second | fixed |
| World Clock | ok | - | none | - | - | ok | 24 h | fixed: formatter per second -> cached, once a minute | fixed |
| Date | ok | - | none | - | - | ok (fixed white card) | en_GB day names | once a minute | ok |
| Next Meeting | ok | - | Calendars | local only | "No meetings" | ok | 24 h, Tomorrow/weekday | fixed: PresenceTimer, publishes only on change | fixed: Allow state, denied opens Settings, gallery sample, 36 h day label |
| Weather | ok | - | network (2 hosts) | fixed: dimmed last reading, Offline / City not found, back-off | "–" + loading | ok | Celsius | fixed: 8 s time-out, 5 min back-off, persisted cache | fixed |
| Pomodoro | ok | - | none | - | - | ok | - | fixed: wakes once at the end while the dock is hidden | fixed |
| Stopwatch | ok | - | none | - | - | ok | - | 10 Hz only while running and visible | ok |
| Drink Water | ok | - | none | - | 0/8 | ok | - | - | fixed: midnight/wake/clock rollover, goal clamped 1-30 |
| Battery | ok | - | none | - | desktop Mac: plug + "Power" | ok | - | 2 s only while visible | ok |
| CPU & RAM | ok | - | none | - | - | ok | - | 2 s only while visible, whole percents | ok |
| Volume | ok | - | none (AppleScript volume read, no app) | - | - | ok | - | fixed: script compiled once, preview is a sample | fixed |
| Dark Mode | ok | - | Automation: System Events (on click) | - | - | ok | - | - | fixed: refusal explained with a Settings button |
| Screenshot | ok | - | none | - | - | ok | - | - | ok |
| Clipboard | ok | ok | macOS 26 paste prompt (OS) | - | "Nothing copied yet" | ok | - | fixed: history starts/stops with the widget, 1 s loose poll | fixed (was: only collected after the first popover open) |
| Now Playing | ok | - | Automation: Music, Spotify | - | "Nothing playing" / "Allow Music…" | ok | - | PresenceTimer 1.5 s, off the main thread | fixed: checks consent without prompting, prompt only from a click |
| Trash | ok | - | Automation: Finder (open/empty, falls back) | - | empty icon | ok | - | 1 FS read per 2 s while visible | ok |
| Flip Clock | ok | - | none | - | - | ok (fixed dark cards) | 24 h | once a minute | ok |
| Timer | ok | - | none | - | - | ok | m:ss / h:mm:ss, decimal comma | fixed: sleeps while hidden, 4 Hz only while visible | fixed |
| Progress | ok | - | none | - | - | ok | ISO weeks, Monday | 30 s | ok (tests: DST, leap years) |
| Countdown | ok | - | none | - | "Choose Date" | ok | d/m/y, ISO, month names | 60 s | fixed: 29 Feb -> next real leap year, "32 Dec" refused |
| Reminders | ok | ok | Reminders | local only | "Click to Grant Access" | ok | 24 h | fixed: PresenceTimer | fixed |
| Note | ok | ok | none | - | "New Note" | ok | - | - | ok |
| Bookmarks | ok | ok | none | - | empty list hint | ok | - | - | ok (any scheme the user types; javascript: refused) |
| Color Picker | ok | ok | none | - | "Pick" | ok | - | - | ok |
| Keep Awake | ok | - | none | - | "Off" | ok | - | 5 s only while a duration runs | ok |
| Quick Actions | ok | ok | none (Finder prefs via defaults) | - | - | ok | - | - | ok |
| Network | ok | - | none | "-" rates | - | ok | kB/s, MB/s | sampler while visible | ok |
| Storage | ok | - | none | - | - | ok | SI units | - | ok |
| File Shelf | ok | ok | none | - | empty hint | ok | - | - | ok |
| Recent File | ok | - | Files & Folders (Desktop/Downloads, on first use) | - | folder hint | ok | - | FS event, scan off the main thread | ok |
| Emoji | ok | ok | none | - | recent list | ok | - | - | ok |
| Converter | ok | ok | none | - | - | ok | comma decimals accepted | - | ok |
| Outlook | ok | ok | Calendars (+ Accessibility for unread) | local only | "Grant Calendar Access" | ok | 24 h | fixed: agenda capped at 300 events | fixed |
| AI Agents | ok | ok | Accessibility (badges, optional) | - | - | ok | - | shared badge poll | ok |
| Ask AI | ok | ok | none | opens the browser | - | ok | - | - | fixed: long prompts cut to a 8,000-character address |
| Month Calendar | ok | ok | none | - | - | ok | Monday first, ISO weeks | 60 s | ok (tests: 4/5/6-row months) |
| Time Zones | ok | - | none | - | - | ok | 24 h, +1/-1 day | fixed: 10 s -> once a minute, cached formatters | fixed |
| Sun Times | ok | - | network (geocoder, once per city) | fixed: Offline note, retry after 5 min | "Locating…" | ok | 24 h | once a minute | fixed (tests: polar day/night, equinox) |
| To-Do List | ok | ok | none | - | "Add a task" | ok | - | - | ok |
| Quote of the Day | ok | ok | none | - | - | ok | - | fixed: 10 min -> 1 min so it changes at midnight | fixed |
| Crypto Ticker | ok | - | network (CoinGecko) | "Offline", last value kept | "Loading…" | ok | $ 97,412 / kr | fixed: PresenceTimer, 8 s time-out | fixed |
| Shortcuts | ok | ok | none (runs /usr/bin/shortcuts) | - | "No shortcuts found" | ok | - | fixed: list 10 s, run 10 min time-out | fixed |
| Uptime | ok | - | none | - | - | ok | - | 30 s | ok |
| Bluetooth Batteries | ok | ok | none expected (system_profiler) | - | "None" | ok | - | fixed: 5 min poll only while a dock shows, 25 s time-out | fixed |
| Mic Mute | ok | - | none (CoreAudio) | - | "No Mic" | ok | - | 2 s only while visible | ok |
| Sound Devices | ok | ok | none | - | "No Output" | ok | - | listener, no poll | ok |
| Show Desktop | ok | - | none | - | - | ok | - | - | ok |
| Eject | ok | ok | none | unreachable shares | "No Disks" | ok | - | fixed: volume scan off the main thread | fixed |
| Keyboard Layout | ok | - | none (TIS) | - | - | ok | - | - | ok |
| Calculator | ok | ok | none | - | - | ok | 1,5 and 1.5, 1.000,5 | - | fixed: input capped (stack overflow on pasted brackets) |
| Snippets | ok | ok | none | - | placeholder | ok | - | - | ok |
| QR Code | ok | ok | none | - | "Type or paste something" | ok | - | - | ok |
| Internet Speed | ok | - | network (Apple networkQuality, on click) | "Offline" via NWPathMonitor | "Test Speed" | ok | Mbps | fixed: 90 s watchdog | fixed |
| Battery Health | ok | ok | none (IORegistry) | - | "…" (no battery) | ok | - | 5 min while visible | ok |
| CPU Cores | ok | ok | none | - | - | ok | - | 2 s while visible | ok |
| Memory | ok | ok | none | - | - | ok | SI units | 5 s while visible | ok |
| Thermal State | ok | ok | none | - | - | ok | - | notification driven | ok |
| Volumes | ok | ok | none | - | "No volumes" | ok | SI units | 2 min while visible | ok |
| Wi-Fi | ok | ok | Location for the network name (degrades to "Wi-Fi") | "Not connected" | - | ok | dBm | 10 s while visible | ok |
| VPN | ok | ok | none (scutil) | - | "No VPN" | ok | - | 20 s while visible, 10 s time-out | ok |
| Local IP | ok | ok | none | placeholder | - | ok | - | 30 s while visible | ok |
| Top Processes | ok | ok | none (ps) | - | - | ok | decimal comma parsed | 10 s while visible | ok |
| About This Mac | ok | ok | none | - | - | ok | - | once | ok |
| Time Machine | ok | ok | none (preferences) | - | placeholder | ok | - | 10 min while visible | ok |
| Sleep & Screen Saver | ok | ok | none | - | - | ok | - | - | ok |
| Hidden Files | ok | - | none (defaults + Finder restart on click) | - | - | ok | - | - | ok |
| Desktop Icons | ok | - | none (defaults + Finder restart on click) | - | - | ok | - | - | ok |
| Dice & Coin | ok | ok | none | - | - | ok | - | - | ok |
| Generators | ok | ok | none | - | - | ok | - | - | ok (length/words clamped) |
| Text Tools | ok | ok | none (clipboard on click) | - | - | ok | - | - | ok |
| Week Number | ok | - | none | - | - | ok | ISO | minute | ok |
| Moon Phase | ok | ok | none | - | - | ok | - | - | ok |
| Mac Tips | ok | ok | none | - | - | ok | - | - | ok |
| Counter | ok | - | none | - | 0 | ok | - | - | ok |
| Eye Break | ok | - | none | - | "Eye Break" | ok | - | one timer for the next phase | ok |
| Focus | ok | - | Full Disk Access (to read the state) | - | "…" until read, Off | ok | - | 15 s while visible | ok |


Rows marked *ok* for the files `FileWidgets.swift` (File Shelf, Recent File, Emoji, Converter), `NewWidgets1-3.swift`, Notes, Bookmarks, Color Picker, Quick Actions, Network and Storage were checked for processes, timers, network, permissions and config handling, and rendered; their view code was skimmed rather than read line by line. Empty-state texts in the table are the ones seen in renders or tests; "placeholder" means the tile shows a neutral placeholder.

## Network calls (every widget that goes online)

| Widget | Host | When | Limits |
| --- | --- | --- | --- |
| Weather | `geocoding-api.open-meteo.com` | once per city, then cached for good (UserDefaults `widgets.geocache.v1`) | 8 s time-out |
| Weather | `api.open-meteo.com` | when a reading is older than 15 min and a dock is showing | 8 s time-out, 5 min back-off after a failure (30 min for an unknown city); last readings persisted |
| Sun Times | `geocoding-api.open-meteo.com` | once per city (same cache as Weather) | 8 s time-out, retry after 5 min offline / 30 min unknown |
| Crypto Ticker | `api.coingecko.com` | every 2 min while a dock is showing | 8 s time-out |
| Now Playing | the artwork URL Spotify reports (https only) | once per new Spotify track | 8 s time-out |
| Internet Speed | Apple's `networkQuality` tool | only when you click | stopped after 90 s |
| Ask AI, Bookmarks, Crypto (click), Quote | the browser | only when you click | nothing is fetched by DockDock |

All of them use `WidgetNet.session` (ephemeral, no cookies, no disk cache, `waitsForConnectivity` off) and run off the main thread. No new network call was added by this audit; Weather and Sun Times make *fewer* than before (the geocoder answer is kept).

## What changed

- **Processes**: `mwRunProcess` (used by Bluetooth, Shortcuts, `NW.run`, the Mac tools) now stops a tool after a time-out (default 10 s), kills it a second later and returns status -2; output is collected as it arrives, so a helper holding the pipe can't block us. Arguments are always arrays, never a shell string. The three private copies of the runner were folded into it.
- **Clock events** (`ClockEvents`): time-zone change, clock change, midnight, locale change and wake restart every `VisibleTimeline` and reset the cached zone. `appCalendar` follows the system zone (it used the zone at launch before: after travelling, the Clock showed the old zone until restart).
- **Timers while hidden**: Timer and Pomodoro tick 4 Hz / 2 Hz while a dock shows and sleep until the end time when every dock is hidden (`DeadlineTicker`); Reminders, Next Meeting, Bluetooth and Crypto use `PresenceTimer`.
- **Permissions**: Next Meeting and Now Playing never trigger a prompt by themselves; they say *Allow…*, ask on click, and after a refusal open the right pane of System Settings. Dark Mode explains a refusal. Previews in the gallery never touch EventKit, Music, Spotify or System Events.
- **Accessibility**: Clock, Analog Clock, World Clock, Date, Next Meeting, Weather, Battery, CPU & RAM, Pomodoro, Stopwatch, Drink Water, Volume, Dark Mode, Trash and Now Playing have label and value ("Clock, 20:57"); every other widget is a group named after its title whose texts VoiceOver can step into.
- **Tests** (`SelfTestWidgetAudit.swift`): process time-out and kill, weather back-off/parse/format, geocoder parse, timer parsing and formatting, countdown and progress date maths (DST, month ends, leap years, midnight), month grid, sun times (polar day/night, equinox, Sydney), Bluetooth/ioreg/speed/CoinGecko parsers, coin-id sanitising, Ask AI address length, calculator limits. The Focus parser already had fixtures.
- Tooling: `--snapshot-widgets` takes `--sizes 24,40,128`.

## Found but not changed

- Volume reads its level with AppleScript on the main thread every 2 s while a dock shows (about a millisecond; a CoreAudio read would be cleaner).
- The Clipboard history polls the pasteboard once a second (macOS has no change notification); on macOS 26 the system may ask once whether DockDock may read the pasteboard.
- Bookmarks open whatever scheme the user typed (except `javascript:`), by design.
- The tile text at 24 pt icon size is tiny on text-heavy widgets (Month Calendar, Time Zones, Mac Tips); they never overlap, but nobody can read them.
- BadgeMonitor (Outlook unread, AI Agents) polls Accessibility every 1.5 s even while hidden so a new badge can still bounce the icon; it is the one deliberate exception to "no polling while hidden".

## Needs a hands-on test by you

1. **Calendar prompt**: `tccutil reset Calendar app.dockdock.mac`, relaunch, add *Next Meeting*. Expect "Allow access…" and no prompt until you click it; click, allow; deny instead and click again: System Settings opens on Calendars.
2. **Reminders** the same way (`tccutil reset Reminders app.dockdock.mac`).
3. **Now Playing**: `tccutil reset AppleEvents app.dockdock.mac`, start Music, add the widget. Expect "Allow Music…", then the system prompt only after you click it. Check Spotify too and that the artwork shows.
4. **Dark Mode**: click once (system prompt for System Events). Refuse, click again: the alert with *Open Settings…*.
5. **Weather offline**: add Weather, switch Wi-Fi off for 10 minutes, switch it on: a dimmed last reading while offline, fresh within 5 minutes after. Type a nonsense city: "City not found".
6. **Time zone**: System Settings › General › Date & Time, switch time zone by hand: Clock, World Clock and Date update within a second or two.
7. **Hidden timer**: Timer 1 min, set Auto-Hide, move the pointer away: the alarm still sounds on time; Activity Monitor shows no wake-ups from DockDock in between.
8. **Clipboard**: add Clipboard, copy three things, open it: three items. Remove the widget: copy again, add it back: history starts empty (nothing is collected without the widget).
9. **VoiceOver** (⌘F5): move over Clock, Weather, Battery, Volume: each reads label and value.
10. **Big calendar**: subscribe a public holiday calendar with years of events, open the Outlook popover: it opens at once.
11. **Eject** with an unreachable network share mounted: the dock stays responsive when plugging or unplugging a disk.
12. **Bluetooth Batteries** with a Magic Mouse or AirPods connected; **Wi-Fi** name (needs Location), **Focus** (Full Disk Access), **Recent File** on Downloads (Files & Folders prompt on first use), **Speed Test** (about 20 s).
13. **Vertical dock and tiny icons**: put Next Meeting, Outlook, Quote of the Day and Time Zones on a side dock at 24 pt and 64 pt and look for clipping.
