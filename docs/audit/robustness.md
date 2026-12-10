# Audit: crashes, data safety, lifecycle

Scope: a static crash audit of `Sources/`, config persistence (`Models.swift`, new `ConfigSafety.swift`), the macOS
Dock hide/restore (`SystemDock.swift`), app lifecycle (`main.swift`), the updater, theme import and a privacy
check. Checks live in `Sources/SelfTestRobustness.swift` (about 100 checks; run `Tools/selftest.sh`). Nothing here
was verified by eye or on the real Dock: the watchdog is tested against fake `defaults`/`killall` tools, the updater
swap against copies of the running app in a temp folder. See "Not verified" at the end.

## Found and fixed

### Data safety (config.json)

| # | Problem | Fix |
|---|---------|-----|
| 1 | One item with an unknown widget or kind (a config written by a newer DockDock), one wrong-typed field in a profile, or `profiles` missing made the **whole config fail to decode**; the file was then moved to `config-backup-<n>.json` and the app started from defaults. | Decoding is tolerant at every level: `DockItem`/`Profile` have lenient decoders, lists use `LossyArray` (unreadable elements are left out), every field in `DockConfig`/`DockSettings`/`Theme` falls back on its own. Unknown enum cases (edge, visibility, hover effect, appMenu entries …) cost only that field or entry. |
| 2 | No backup before a migration or lossy load. | `config.json.bak-<yyyy-MM-dd>` (`-<time>` if that day has one already) is written **before** anything rewrites the file: for a damaged file, a partly understood one (the decoder counts what it gave up on, `DecodeIssues`), a single-dock/older-`uiRevision` migration. Identical backups are reused (no pile-up on repeated launches), the newest 8 are kept. A config that loads fine is also copied once a day, so a bug or "Reset everything" can be undone by copying a `.bak-<date>` back. `config-before-docks.json` stays as before. |
| 3 | Damaged file handling: truncated JSON, empty file, `[]`, `null`, garbage, a 2 GB file (read fully into memory), zero profiles (whole config thrown away, docks lost). | All give a usable config; huge files (> 32 MB) are moved aside, not read; zero profiles gets the default profiles and **keeps the docks and settings**. |
| 4 | Duplicate dock/profile/item ids (items are found by id across profiles: a duplicate edits or deletes the wrong one); docks on missing profiles; zero docks; every dock disabled. | `Store.normalized` makes ids unique (new UUIDs, nothing dropped), re-points docks, adds a dock, enables one. `Store.config` re-normalizes at once if any code ever assigns an empty dock or profile list (`docks[0]`/`profiles[0]` are indexed everywhere). |
| 5 | NaN/negative/absurd numbers (icon size -40, spacing 1e300, trigger size 0 …) flowed straight into frames. | `Config.clampValues` bounds every number to a range a little wider than the Settings sliders, themes too (`ThemeLibrary.clamped`), names to 60 characters, floating positions to 0...1. Values in range are untouched. |
| 6 | A negative or enormous `keyboardShortcut.keyCode` in config.json made `UInt32(keyCode)` **trap in `HotKeys.register` at launch** (a crash loop that survives relaunch, with the Dock hidden). | The shortcut is validated on load (reset to the default) and `HotKeys.register` refuses codes that don't fit a `UInt32`. |
| 7 | Saves: failures were silently dropped (`try?`), a disk-full or unwritable folder lost every change without a word; a steady stream of changes (slider drag) kept pushing the 0.6 s debounce back for ever; every quit rewrote the file. | `Store.save()` is serialised (lock), atomic (temp file + rename, a full disk leaves the old file), skips unchanged data, saves at least every 5 s under a steady stream, remembers `saveFailure`, retries every 60 s, and tells the person **once per launch** with a plain alert ("The disk is full …" / "can't write to its settings folder …"). |
| 8 | `DOCKDOCK_SUPPORT_DIR` with `~` was taken literally; the support dir was recomputed (and re-created) on every access. | Tilde expanded, computed once; the write creates the folder again if it vanished while running. |

### The macOS Dock (SystemDock.swift)

| # | Problem | Fix |
|---|---------|-----|
| 9 | A crash, force quit or `kill` while "Replace the macOS Dock" is on leaves the Dock **hidden through its preferences**: the user has no dock until they relaunch DockDock (or never, if it crash-loops or was deleted). | **Watchdog**: while the Dock is hidden, a tiny `sh` helper (no timer, no polling, blocked on a pipe only we hold) waits. When the pipe closes because we died, it waits 8 s, and unless another DockDock now owns the hidden Dock (owner pid file in the support folder: an update relaunch, a login) it writes the user's saved values back (same code path as `restore()`, recorded as shell commands) and restarts the Dock. A normal restore sends it `cancel`. Idle cost is one sleeping process. |
| 10 | Launch with the Dock hidden by a previous run but "Replace" off (config edited, restored from a backup, lost, or the previous run died before restoring). | `SystemDock.reconcileAtLaunch()` (off the main thread, 8 `defaults` reads): saved originals + Dock still hidden → restore them; saved record but the Dock is fine → forget the record; **no record but every one of our eight values present → restore the macOS defaults** (keys deleted). A Dock the user auto-hides themselves, or another tool's long delay alone, is left alone. Not run in tool runs. |
| 11 | `kill`, a closing terminal and Ctrl-C ended the app without restoring or saving. | SIGTERM/SIGHUP/SIGINT now quit the normal way (`applicationWillTerminate` restores and saves); a second signal restores and exits at once. The first hide also saves the originals to disk immediately. |

### Lifecycle (main.swift)

| # | Problem | Fix |
|---|---------|-----|
| 12 | A second instance just quit. | It asks Launch Services to reopen the running copy (which opens Settings, as for any app that's already open) and quits, having touched neither the config nor the Dock; a 3 s cap if the answer never comes. |
| 13 | AX calls on other processes (the hidden Dock for badges, apps' windows for "Close all windows") used the default 6 s messaging timeout **on the main thread**: a hung or restarting Dock/app froze every dock. The Dock restarts whenever we hide it. | 0.4 s for the badge poll, 1 s for close-all-windows. |
| 14 | NowPlaying AppleScript could block its queue for the 2-minute AppleEvent default. | `with timeout of 3 seconds`. |

### Updater

| # | Problem | Fix |
|---|---------|-----|
| 15 | Replaced the app with `replaceItemAt` and deleted the old copy at once: a new copy that fails to launch (or fails its signature in place) cannot be rolled back. | `swap`: the old copy is kept next to the app as `DockDock-previous-<ver>.app` until the new one has been checked **in its final place** (bundle id, version, designated requirement); if the swap or the check fails the old copy is put back (tested with copies of the signed app: wrong version, tampered signature, good swap). A leftover from a cut-off update is removed at the next start. |
| 16 | Running from a DMG, a translocated Downloads copy or a read-only volume: "a folder you can't write to". An app moved/renamed while running would have been "replaced" at its stale path. | `installProblem` says plainly what is wrong and what to do ("Move DockDock to your Applications folder, open it from there, and update again."). `checkTarget` detects a moved, renamed or deleted running copy before downloading. |
| 17 | After a failed install the update disappeared from the menu bar (`status = .failed`) so there was no retry path but "Check Now"; a failed automatic check offline also hid a known update. | A failed install returns to "update available" (Install and Relaunch is there again, with the reason in the alert and "nothing was changed"); a quiet automatic check that can't reach GitHub keeps the known update. |
| 18 | Offline, rate-limited (403/429), 5xx, non-JSON and oversized answers all read "GitHub answered with status N" or the system's wording. | One plain sentence each (`statusMessage`, `friendly`). Malformed JSON, zero assets, non-GitHub or `http`/`file` download links are refused (tested). |
| 19 | Disk full or short download: opaque errors; no size sanity. | Needs 150 MB free before downloading, caps the download at 400 MB, names a failed `ditto` with its own error text, refuses a symlinked `DockDock.app`, re-checks quarantine removal as before. |
| 20 | `relaunch` terminated the app even if its helper could not start (nothing would reopen it); the helper could loop for ever. | If the helper doesn't start we stay running and say "Quit DockDock and open it again"; the helper waits at most a minute. |

### Crash audit of the rest of `Sources/`

Searched for `!`, `try!`, `as!`, `fatalError`, `.first!`/`.last!`, `[0]`, `Dictionary(uniqueKeysWithValues:)`, `removeFirst`/`remove(at:)`, `abs()`, `UInt32(...)` on config values, unowned, unprotected division, main-thread blocking and observers.

* `JiggleMode` seed: `abs(hashValue)` traps on `Int.min` (1 in 2^64 per item, but per launch and per item). Now `& Int.max`.
* `Pomodoro.progress` divided by `duration` (0 for `reset(minutes: 0)`): NaN into a ring's trim. Clamped.
* `WidgetRegistry.byRaw` and `NWGen` previews used `Dictionary(uniqueKeysWithValues:)`: one duplicated widget id (easy to introduce when several people add widgets) would crash every launch. Now `uniquingKeysWith`.
* `Store.dock(_:)`/`profile(forDock:)` and friends index `docks[0]`/`profiles[0]`; invariant now enforced in `Store.config`'s `didSet`.
* `fm.urls(...)[0]` (support dir, Downloads) now `first ?? fallback`.
* `as!` after `CFGetTypeID` checks (AppActions, Services, WindowClearance) are safe (CF casts always succeed once the type id matches); `try! NSRegularExpression` on constant patterns (WorkAIWidgets) are safe; `fatalError` in `DockMenus.required init(coder:)` is never reached (not decoded from a nib); `Dictionary(uniqueKeysWithValues:)` in the self-test is over constant keys; `removeFirst`/`removeLast` calls are all guarded by a count check; `history[id]!` in the calculator is right after an insert.
* Retain cycles / observers: every `sink`, `addObserver` and monitor closure in the tree captures `self` weakly or belongs to an app-lifetime singleton (RunningApps, BadgeMonitor, SetupModel, Updater, WindowPreview); the self-test already checks that a deleted dock's controller is released. Timers: Pomodoro invalidates on pause; PresenceTimer stops with the last dock; the Updater's hourly timer is deliberate and `.common`-mode.
* Division by zero / NaN into frames: dock geometry is the geometry agent's area; its inputs (every config number) are now clamped on load, and `DockEditor`/`SettingsView` already use `max(1, iconSize)`.

### Theme import (`ThemeLibrary`)

Already had a 512 KB cap, clamping, fresh ids and unique names. Added checks (and no code change was needed): hostile numbers, newline/NUL/path-trick names, a 3 MB name, 3000-level nesting, a symlink to a non-theme, an unreadable path. Gap closed: themes **inside config.json** were not clamped on load (only imports were); `customThemes` and each dock's theme now go through `ThemeLibrary.clamped`. No images are involved in theme files, so there is no path to traverse.

### Privacy

* Network: the only calls are the Updater's (GitHub API and the release zip). Widgets that a person places themselves also call out: Weather and Sunrise/Sunset (`open-meteo.com`: the city name typed in the widget, then its coordinates), Crypto Ticker (`coingecko.com`: coin ids), Now Playing (the https artwork URL Spotify reports, i.e. Spotify's own image CDN). No telemetry, no analytics, nothing is sent unless the widget is on a dock.
* Logging: `os.Logger` is used by FullScreenWatch (notice, names the full-screen app, `privacy: .public` on purpose for the diagnostics feature), WindowClearance (debug, not persisted; app names and a hash of the window, never titles) and DockMenus (geometry only). `print` is only in tool modes (`--selftest`, `--snapshot*`, `--updater-dry-run`). Nothing logs file paths, window titles, document names or config contents. Left as is; see open items.

## Open / not done

* **Reset everything** (About page, Settings area) replaces the config without taking a backup of its own; the once-a-day snapshot taken at launch is the undo. A one-line `ConfigFiles.backUp(Store.configURL)` before the reset would make it exact; left for the Settings owner.
* Item `config` values (strings per widget) are not validated centrally. Clamped here: Quote of the Day's skip counter, the Generator's password length and word count (a hand-edited `Int.max` overflowed, a negative length trapped). Other widgets that parse numbers out of their config (`Int(...)`/`Double(...)` of a hand-edited value) were scanned, the ones found are safe (timer minutes are clamped); the widgets audit should keep that rule for new ones.
* The watchdog restores whatever DockDock saved; it does not run if `/bin/sh` is blocked by an MDM policy (then the launch-time reconcile still applies on the next start). If a second DockDock (a development build) is launched and *hides* the Dock within the 8 s grace, the watchdog correctly stands down, the new instance's own watchdog takes over.
* `AppRecents.urls` resolves bookmarks and checks `fileExists` on the main thread; a recent document on a disconnected network volume can delay opening a menu (`.withoutMounting` prevents the mount prompt, not a slow stat).
* Clearance's debug log and the full-screen notice log use `privacy: .public` for app names. Only local; flip to `.private` if the diagnostics are no longer wanted.
* The Updater's download is not resumable and the app is not notarized-checked (`spctl`) after the swap; it relies on the code-signature requirement, which is stricter for our purpose.
* `LoginModel` (SettingsView.swift) surfaces a failed login-item registration in `error`; the onboarding card's "Turn on" button doesn't show it. Not a crash, left for the Settings owner.

## Not verified

* The watchdog against the real macOS Dock (it must not be run on the user's Mac tonight); verified end to end with fake `defaults`/`killall` scripts and a real pipe, including EOF, `cancel`, live/dead owner and missing owner file.
* Disk-full saving (simulated with the error mapping and an unwritable folder, not a full volume).
* The second-instance hand-over (needs two copies running).
* Sleep/wake, fast user switching and screen lock paths were read, not exercised: `SystemDock`'s wake/display/session observers use no timer and re-check 4 s later; nothing else in this area holds state across them.
