# Performance, CI and build hygiene audit

Written by the perf-ci agent, night of 2026-12-10. Measured with `--idle-report` on a loaded Mac (load average 7 to 12, other agents building),
two docks, a fresh default config, in a throwaway `DOCKDOCK_SUPPORT_DIR`. Not touched: the installed app and the real Application Support.

## 1. Why the idle checks flaked

Found:
- The checks already used the app's own counters (frame ticks, `getrusage` CPU time of this process), not machine load. What failed them was
  a single 3 s window: any stray event inside it (another app launching or activating changes `RunningApps`, which relayouts and wakes the frame loop for
  about 20 frames; a pointer event from the user's own mouse) counted fully. A one-off wake of 20 frames in 3 s is 7 frames/s, over the budget of 2.
  The first `--idle-report` run showed exactly this (9 frames/s hidden, then 0.0 on the next run, same binary).
- The hotkey check waited a fixed 0.8 s for the dock to show and hide; under load the display link can be later than that.
- The gallery check compared an "open" wakeup count to a "closed" one with 3 s windows; wakeups are whole numbers, so one extra one moves the result by 0.3/s.
- The self-test never exercised four real periodic sources, because they are switched off in tool runs (`AppDelegate.isToolRun`): FullScreenWatch (1 Hz),
  Intellihide (4 Hz), NowPlaying, the Updater. The budget checks were therefore green while the shipped app had a 1 Hz wake-up. Not a flake, a blind spot.

Fixed (budgets unchanged: 2 frames/s, 2 % of a core, +3 wakeups/s and +1.5 % for the gallery):
- `SelfTestPerf.read`: median of 5 windows of 0.6 s (3 windows of 1.2 s for the gallery), own frame counter, own CPU time, own run-loop wakeups.
  A global pointer-event monitor throws away windows in which the pointer moved or clicked (the self-test must not fake input, and a moving pointer rightly wakes a dock);
  fewer than 3 quiet windows prints `skip`, never `ok`. One stray event no longer decides; a source that keeps the app busy shows in every window and fails.
- A failure message lists the per-window values and what woke the frame loop (`IdleStats`, caller of `DockController.wake`).
- The hotkey check waits for the state (up to 4 s) instead of a fixed sleep.
- `--selftest-group=logic|timing`: `Tools/selftest.sh` runs the logic checks without the machine-wide lock (about 30 s) and only the timing checks under it
  (about 25 s), so agents queue for less. `DockDock --selftest` alone still runs everything and prints `selftest: PASS` for the autopilot gate.
  `Tools/selftest.sh` ends with `selftest: PASS (N ok, F failed, S skipped, Ts)` and a list of every FAIL. `check` now flushes stdout, so a crash keeps the lines before it.
- `--idle-report [s] [widgets]` (new `Sources/IdleReport.swift`): per scenario frames/s, main-thread wakeups, process-wide wakeups (kernel `task_power_info`, all threads),
  CPU, and a per-source counter (`IdleStats`) for the frame loop, `PresenceTimer`, `AdaptiveTimer`. In this mode FullScreenWatch and Intellihide run for real.

Open: the logic pass still takes about 30 s because the steps are spaced 0.4 s apart; shortening that risks flakes in other agents' checks, so it was left.

## 2. Real idle cost of the shipped app

Measured (process wakeups per second / CPU of one core), before then after, two docks:

| Scenario | Before | After |
|---|---|---|
| hidden (auto-hide) | 1.7 to 2.0 / 0.10 % | 0.5 to 1.0 / 0.02 % |
| showing, apps only | 2.5 / 0.11 % | 0.5 to 0.9 / 0.03 % |
| showing, default widgets (clock with seconds, date, stats, battery, trash) | 35 to 47 / 2.6 to 3.5 % | 18 / 1.1 to 1.8 % |

Found and fixed:
- `FullScreenWatch`: a 1 Hz window-list scan forever. Now `AdaptiveTimer`: 1 s while the user is about, 5 s after 60 s without input, nothing while the screen is locked or the displays sleep, half speed in Low Power Mode.
- `BadgeMonitor`: a 1.5 s Accessibility poll forever, even with no Accessibility permission or badges off. Now 10 s then (it only watches the trust flag), 1.5 s when it has work, 12 s when the user is away, stopped when locked.
- `ClipboardModel`: same adaptive timer (1 s, 6 s away, stopped when locked).
- `SystemMonitor`: its 2 s timer ran whenever a dock showed, even with no Stats, Battery or Trash widget. It now runs only when one is on an enabled dock.
- `PresenceTimer` (every widget model's poll): stops while the screen is locked or the display sleeps, fires once at unlock, half speed in Low Power Mode. `VisibleTimeline` stops ticking likewise.
- Stats bars animated 0.5 s after every 1 % sample, which kept the dock redrawing at display rate (about 30 wakeups/s for two docks). They now animate only on a 5 % step.
- `IdlePolicy` (new `Sources/IdlePolicy.swift`): one place that knows locked, asleep, session in the background, Low Power Mode and "user away". Detects lock/sleep by notifications, "away" with one 15 s timer that stops itself.

Open:
- Clock with seconds costs about 4 wakeups/s per dock while showing (SwiftUI commit per tick). By design; a minutes-only clock is free.
- Intellihide docks still run a 4 Hz frame loop plus a 4 Hz window poll while nothing moves (about 8 wakeups/s per such dock). Fixing it means the dock registers with the watch
  instead of the frame loop "asking" every tick; touches `Intellihide.swift` and `DockController.rest()`, which other agents were editing. Opt-in mode, not the default.
- Reduce Motion is not consulted by the frame loop or the widgets' own animations.
- WindowClearance (Accessibility observers on every app) is event-driven when idle; not measured here because the tool runs never start it (it would move real windows).
- The 10-minute memory soak (`--soak-report`) is written but was not run (time box). Run `DOCKDOCK_SUPPORT_DIR=$(mktemp -d) build/DockDock.app/Contents/MacOS/DockDock --soak-report 10`
  and look at "second-half growth". No leak was looked for by reading the code either: unverified.

## 3. CI

`.github/workflows/ci.yml` (macos-latest, read-only token, nothing published): build, check arm64 + `codesign --verify` + `plutil -lint`, run `Tools/selftest.sh` with `CI=true`.
With `CI=true` or `--selftest-ci` the app prints the skip list, skips the timing group, and reports display-dependent checks as `skip` if they fail. See `docs/research/ci-notes.md`
(also the README badge line proposal). Not run on GitHub yet.

## 4. Build hygiene

Fixed: all compiler warnings (Sendable conversions in `ReadmeArt`, the `token` capture in `Updater`, the deprecated activation option in `WindowShot`; the Weather one was already gone). `swiftc` prints warnings in `build.sh` output; there are now none.
`build.sh`: `set -eu -o pipefail`, fails if the binary is not arm64-only, validates the plist, runs `codesign --verify --deep --strict`; signs with the local certificate only when `~/.dockdock-signing` exists, else ad hoc (unchanged).
`Resources/Info.plist`: added CFBundleInfoDictionaryVersion, CFBundleSupportedPlatforms, LSApplicationCategoryType, NSHumanReadableCopyright, NSSupportsAutomaticTermination false,
NSSupportsSuddenTermination false (the app must restore the macOS Dock on quit), removable and network volume usage strings. Already present: LSMinimumSystemVersion 14.0, LSUIElement,
Calendars, Reminders, AppleEvents, Desktop/Documents/Downloads strings.
No keys added for Contacts, Bluetooth (the widget runs `system_profiler`, no CoreBluetooth) or Location (the Wi-Fi widget calls CoreWLAN but never asks for Location; without it macOS hides the SSID, so the widget shows "Wi-Fi"). Add `NSLocationWhenInUseUsageDescription` only if a prompt for the SSID is ever added.
Gatekeeper and the first-run steps for a stranger: `docs/research/distribution.md`.

Open: three Sendable capture warnings in `Sources/MenuProbe.swift` (another agent's new file, left alone). `CFBundleShortVersionString` in Info.plist is still 2.3 (the release agent sets it); the cask's `postflight_steps` block in `Tools/release.sh` should be checked against real Homebrew syntax before the first release.
