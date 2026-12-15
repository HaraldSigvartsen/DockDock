# App widgets: data sources and permissions (15 Dec 2026)

The widgets in `Sources/Widgets/AppWidgets*.swift` (research and ranking: [../research/app-widgets.md](../research/app-widgets.md)). The rules from
[../AUTOPILOT.md](../AUTOPILOT.md) apply: **no network call of any kind, no new permission**, nothing runs while a dock is hidden, nothing moves under
Reduce Motion, no synthesised input. Nothing here was tried against real Outlook, Teams or Slack: the pictures show sample data,
and the logic (badge parsing, totals, ordering, hours maths) is covered by `Sources/SelfTestAppWidgets.swift`.

Legend: **Badge** = the Dock badge BadgeMonitor already reads through Accessibility (needs Accessibility and Settings → "Show badges", exactly like the dock's own
badges; without them the tile still opens the app and says what is missing). Info.plist already has every usage string these need; none was added.

| Widget | Data source | Permission | Runs when | Motion | Degrades to |
| --- | --- | --- | --- | --- | --- |
| App Badge (`appBadge`) | Badge of one app, `RunningApps` for the running state | Accessibility (optional) | publishes only when the badge changes (BadgeMonitor's own 1.5 s poll, already running) | one rim flash and a pop on the badge when the count changes; none under Reduce Motion | icon, dimmed when the app is closed, a small lock when Accessibility is off |
| Unread Hub (`unreadHub`) | Badges of up to six apps, summed | Accessibility (optional) | same | digits roll and pop when the total changes, rim flash | "Allow Accessibility" in the tile |
| App Grid (`appGrid`) | Badges of four apps, running state | Accessibility (optional) | same | rim flash when the total changes | icons and running dots only |
| Workday (`workday`) | The clock and the working hours in the widget's config (default 08:00-16:00, Monday to Friday) | none | once a minute while the dock shows (`VisibleTimeline`) | ring sweeps, digits roll | - |
| App Time (`appTime`) | NSWorkspace activation (which app is in front, launches, sleep/lock) and the seconds since the last key or mouse event (read, not synthesised) | none | event driven while the widget exists, also with the dock hidden; the tile redraws once a minute while the dock shows | ring and digits roll when the value changes | "0 min" |
| App Memory (`appMemory`) | `ps -axo rss=,comm=` grouped per app bundle, only apps that are running regular apps | none | every 15 s while a dock shows | bars ease | "Reading" until the first answer |
| Dev Ports (`devPorts`) | `lsof -nP -a -u <you> -iTCP -sTCP:LISTEN` (your own sockets only); opening a port hands `http://localhost:N` to the default browser on click | none | every 8 s while a dock shows | digit roll, pop when the count changes | "No servers" |
| On Air (`onAir`) | CoreAudio "device is running somewhere" on input devices (nothing is recorded or opened; no microphone prompt) | none | every 2 s while a dock shows | red glow pulses at 12 fps only while a microphone is in use | "Quiet" |
| Screenshot Shelf (`screenshotShelf`) | the screenshot folder (`com.apple.screencapture location`, else Desktop), thumbnails made with ImageIO | Files & Folders for Desktop/Documents/Downloads, the prompt Recent File already causes | every 5 s while a dock shows | new shots scale in | "No screenshots yet" |
| Downloads (`downloads`) | the Downloads folder: unfinished browser files (`.crdownload`, `.download`, `.part`) and their growth | Files & Folders for Downloads (as Recent File) | every 4 s while a dock shows | arrow bobs while a download runs (12 fps) | count of files that arrived today |
| Recent Documents (`recentDocs`) | one Spotlight query (`kMDItemLastUsedDate`, last 7 days, home folder) every minute while a dock shows, stopped after it answers | none beyond what Spotlight returns to any app | once a minute while a dock shows | - | search glyph |
| Timesheet (`timesheet`) | the clock and a start/stop button; days are stored in the widget's config (`ts`, `tsStart`, `tsTarget`) | none | once a minute while a dock shows (the pulse on the pause button runs at 8 fps only while the timer runs) | ring sweep, digit roll | 0:00 |

Notes
- The app choice is saved per widget in the dock's `config.json` (`app` / `apps`, paths). Gallery previews use Mail, Messages, FaceTime and Reminders so a picture never shows the apps on this Mac.
- A badge can be a dot ("!", "•") instead of a number; that reads as "something is waiting" and adds to a hub as attention, not as a count.
- Slack and Teams only show a badge while they run; closed apps read as "closed", not as zero.
- App Time writes `app-time.json` (bundle ids and seconds per day, a week) next to `config.json`; nothing is sent anywhere. Time with no keyboard or mouse for more than two minutes, and the time the Mac is locked or asleep, is not counted. It only follows apps while an App Time widget exists.
- On Air reads one flag per microphone. It cannot say *which* app is listening (that needs the Microphone privacy list, which has no public API). Camera use is not shown: reading the camera flag goes through CoreMediaIO and the app has no camera usage string in Info.plist, so it was left out rather than risk a prompt or a crash.
- Dev Ports lists TCP listeners owned by your user, minus apps in the dock and a short list of system daemons. A port marked "network" is open to other devices, not only to this Mac.
- Recent Documents shows what Spotlight says was used, not which app opened it; the list is as complete as Spotlight is for the folder (Spotlight does not index excluded folders).
- Timesheet keeps counting while the Mac sleeps (a work timer, not a screen-time meter), capped at 16 hours per stretch.
