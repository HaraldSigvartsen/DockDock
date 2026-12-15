# Widgets for the apps people use (15 Dec 2026)

Request (Harald, Norwegian): "more custom widgets, which apps do people use?", with Outlook, Teams and Slack "at a glance"
info in the CoolDock style. Question: which apps do Mac users run most, and what can a dock widget show about them
**without the network and without a permission DockDock does not already ask for**?

## How far to trust this

There is no public "most used Mac apps" ranking that measures time or daily use. What exists, and what I read on 15 Dec 2026:

- **Homebrew cask installs, last 365 days** ([formulae.brew.sh](https://formulae.brew.sh/analytics/cask-install/365d/), first 60 of the list). This
  is *developers*: it is dominated by CLIs and AI coding tools (Codex, Claude Code, gcloud, Docker, Android tools). The GUI
  apps in it: Visual Studio Code (4), Chrome (7), iTerm2 (13), Claude (15), Obsidian (19), Firefox (21), OrbStack (22),
  Tailscale (23), Postman (25), Stats (26), ChatGPT (27), Zed, Warp, Discord (38), Raycast (39), Rectangle (40), Spotify (44),
  VLC, Maccy (53, a clipboard manager), BetterDisplay (55), Slack (56), WhatsApp (58), Brave (60).
  Outlook, Teams and Office are not in the first 60 because most people get them outside Homebrew.
- **Setapp's Mac user survey** (reported by [TechRepublic](https://www.techrepublic.com/article/survey-reveals-mac-app-purchasing-trends/), 2022 and 2023): Safari (68 %)
  and Messages (65 %) are the most-used built-in apps, then Photos and Mail; 10 of the 13 apps used daily came with macOS;
  the average Mac has 51 apps installed and 15 used daily; third-party names that come up are Word, Excel, PowerPoint,
  Chrome, Adobe apps, Notion, Spark, Raycast, Grammarly, Asana. Old and a vendor survey, so a hint, not a count.
- **Mac App Store charts** ([regional Top Charts](https://apps.apple.com/lt/mac/charts/36) snapshots): WhatsApp, Slack, Microsoft 365 and Teams appear; no counts, no dates.
- **Not found:** any Norwegian or European usage statistic. For "knowledge workers in Norway" the ranking below is judgement: Norwegian offices are
  Microsoft 365 shops (Outlook, Teams, Word, Excel, OneDrive), with Slack in tech, WhatsApp and Messages for private chat,
  Chrome or Safari, Zoom as the guest tool, Spotify, and the usual Apple apps. Treat the order as an informed guess.

## What a dock widget can know about an app without new access

| Source | Gives | Needs | Already in DockDock |
| --- | --- | --- | --- |
| **Dock badge** read from the macOS Dock (`BadgeMonitor`) | Unread count or dot of any app in the Dock, running apps included | Accessibility + "Show badges" (already requested for the dock's own badges) | yes |
| NSWorkspace | which apps run, which is in front, launches, activation | nothing | yes (`RunningApps`) |
| `ps`, `lsof` (own processes) | memory per app, listening ports | nothing | `ps` in Top Processes |
| CoreAudio / CoreMediaIO "is running somewhere" | microphone or camera is in use by *some* app | nothing (no recording, no content) | CoreAudio in Mic Mute |
| File system | Downloads count and partial downloads, screenshot folder, Trash size | the Files & Folders prompt macOS already shows for Recent File | yes |
| Spotlight (`NSMetadataQuery`) | recently used documents, any app | nothing | Quick Search |
| EventKit | meetings | Calendars (already) | Next Meeting, Outlook, Agenda |
| Clock | workday, timesheet | nothing | yes |

What a widget **cannot** know without an account, the network or a scripting permission: Teams/Slack channel names or message text,
Outlook's inbox contents, WhatsApp chats, Notion pages. The badge is the honest ceiling for those apps, and it is
exactly the glance people want ("do I have anything waiting?").

## The top 40, ranked by usefulness x feasibility

Score 1-5 each. **Built** = shipped in this batch; **Existing** = DockDock already covers it; **Later/skip** with the reason.

| # | App (who uses it) | Widget idea without network or new permission | Use | Feas | Verdict |
| --- | --- | --- | --- | --- | --- |
| 1 | Outlook (Norwegian offices) | Unread badge; meetings already in Next Meeting / Outlook widget | 5 | 5 | **Built**: App Badge, Unread Hub, App Grid |
| 2 | Teams (offices) | Badge count; "in a call" shows as mic or camera in use | 5 | 4 | **Built**: App Badge / Hub; On Air |
| 3 | Slack (tech, creators) | Badge count (dot for "unread, no mentions") | 5 | 5 | **Built**: App Badge / Hub |
| 4 | Mail (everyone) | Badge count | 5 | 5 | **Built**: App Badge / Hub |
| 5 | Messages | Badge count | 5 | 5 | **Built**: App Badge / Hub |
| 6 | WhatsApp | Badge count | 5 | 5 | **Built**: App Badge / Hub |
| 7 | Safari / Chrome / Firefox / Brave | Memory use per browser (they are the biggest hogs); heavy-tab count is not readable | 4 | 4 | **Built**: App Memory |
| 8 | Word / Excel / PowerPoint, Pages / Numbers | Recently used documents, drag out or open | 4 | 4 | **Built**: Recent Documents |
| 9 | Discord, Telegram, Signal | Badge count | 4 | 5 | **Built**: App Badge / Hub |
| 10 | Zoom, Meet, Teams calls | "On air": mic or camera in use, with a pulse | 4 | 4 | **Built**: On Air |
| 11 | Finder | Downloads: count, in-progress downloads, Trash size | 4 | 5 | **Built**: Downloads |
| 12 | Screenshot tool | A shelf of the last screenshots, drag out | 4 | 4 | **Built**: Screenshots |
| 13 | Calendar / Outlook calendar | Existing (Next Meeting, Agenda, Week Strip) | 5 | 5 | Existing |
| 14 | Spotify / Music | Existing (Now Playing) | 4 | 5 | Existing |
| 15 | Visual Studio Code, Xcode, JetBrains, iTerm2, Warp, Ghostty | Listening ports of dev servers (`lsof`), click opens localhost | 4 | 4 | **Built**: Dev Ports |
| 16 | Docker / OrbStack | Running containers need the Docker CLI and socket; memory per app is covered | 3 | 2 | Later: App Memory shows their footprint; container list needs the CLI |
| 17 | Claude, ChatGPT, Codex, Cursor | Existing (AI Agents launcher); usage meters need accounts: skip | 3 | 5 | Existing / skip |
| 18 | Notion, Obsidian, Craft | Badge for Notion (rarely set); notes are in files, not readable: skip | 2 | 2 | Skip (App Badge works if the app sets a badge) |
| 19 | Notion Calendar, Fantastical | Next meeting already comes from EventKit | 3 | 5 | Existing |
| 20 | Time spent in apps (RescueTime, Timing, Screen Time) | Front-app time today from NSWorkspace activation, kept locally | 5 | 5 | **Built**: App Time |
| 21 | Toggl, Harvest, Clockify (Norwegian timesheet culture, 37.5 h week) | Local start/stop timer with today, week and a week target | 4 | 5 | **Built**: Timesheet |
| 22 | Pomodoro apps (Be Focused, Session) | Existing (Pomodoro, Focus) | 4 | 5 | Existing |
| 23 | Things, Todoist, TickTick, OmniFocus | Reminders count exists; other apps keep data in their own stores: skip | 3 | 2 | Existing (Reminders, To-Do) |
| 24 | Raycast, Alfred | Existing in spirit (Quick Search, Snippets, Clipboard) | 3 | 4 | Existing |
| 25 | Maccy, Paste, Raycast clipboard | Existing (Clipboard, 25 items) | 4 | 5 | Existing |
| 26 | Rectangle, Magnet, Moom | Window layout is in the dock's own previews | 3 | 5 | Existing |
| 27 | Stats, iStat Menus, Activity Monitor | Existing (CPU/Memory/Network graphs, Top Processes, Thermal) | 4 | 5 | Existing |
| 28 | 1Password, Bitwarden | Locked/unlocked state is not readable without their scripting; skip | 3 | 1 | Skip |
| 29 | Tailscale, VPN apps | Existing (VPN widget reads scutil) | 3 | 4 | Existing |
| 30 | Time Machine, Backblaze, Arq | Existing (Time Machine) | 3 | 4 | Existing |
| 31 | BetterDisplay, Lunar | Brightness needs private APIs: skip | 2 | 1 | Skip |
| 32 | AirPods, Magic Mouse | Existing (Bluetooth Batteries) | 4 | 4 | Existing |
| 33 | Final Cut, Logic, Premiere, DaVinci | Render progress is not readable; disk space exists (Volumes) | 3 | 1 | Existing (Volumes) / skip |
| 34 | Photos | Needs PhotoKit permission: skip | 3 | 1 | Skip (research/cooldock-widgets.md) |
| 35 | Figma, Sketch | Nothing readable offline | 2 | 1 | Skip |
| 36 | Linear, Jira, GitHub, Asana | Accounts and network: not allowed | 3 | 0 | Skip |
| 37 | OneDrive, Dropbox, iCloud Drive | Sync state is not public; Downloads covers the folder side | 3 | 2 | Skip |
| 38 | Weather, Clock, World Clock apps | Existing | 4 | 5 | Existing |
| 39 | Workday rhythm (any office) | Ring that counts down to the end of the working day | 4 | 5 | **Built**: Workday |
| 40 | Launch the apps above from one tile | Four apps, badge and running dot each | 4 | 5 | **Built**: App Grid |

## What was built, and why these

Twelve widgets, in three batches. The first four are the answer to "Outlook, Teams, Slack at a glance": one **App Badge** kind
that takes *any* app (so no separate Outlook, Teams and Slack widgets), an **Unread Hub** that adds several apps together, an
**App Grid**, and **Workday**. Each avoids a duplicate of the 96 that exist: Pomodoro, Focus, Habit Tracker, Note, Clipboard, Recent File,
Bluetooth Batteries, Volumes, Time Zones and Progress were checked and left alone. Data source and permission of each widget:
[../audit/app-widgets.md](../audit/app-widgets.md).

Not built on purpose: anything that needs an account, the network or a new macOS permission (service tiles, Photos, Contacts,
Mail/Teams message text); per-app widgets (App Badge covers them); battery devices, disk rings, world clock pair, clipboard peek,
quick note, pomodoro (all exist in some form).

## Hands-on checks the research could not do

Badges depend on the app setting one and on macOS exposing it in the Dock's accessibility tree: Outlook, Mail, Messages, Slack and
WhatsApp are believed to (from general knowledge, not checked on this Mac); Teams "new" builds and Slack may show a dot instead of a number. The widgets handle both (a dot is "something waiting").
Whether a given Mac's Teams shows a number was **not** tested here.
