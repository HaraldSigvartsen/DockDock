# Autopilot: how DockDock gets built without anyone watching

Harald drops ideas in [INBOX.md](../INBOX.md) when there's time. Scheduled runs and agents do the rest. This file
is the rulebook every agent and every scheduled run follows. Read it fully before touching anything.

## The loop (one run = one item)

1. `cd ~/Developer/DockDock && git pull --ff-only`. If the tree is dirty, stop and say so; never discard changes.
2. Triage INBOX.md "New": turn each line into a ROADMAP.md item (or fix it straight away if it's a bug under 30
   minutes), then move the line to "Handled" with the outcome.
3. Take the first unchecked item in ROADMAP.md "Now". Make a worktree: `git worktree add ../DockDock-wt/<slug> -b auto/<slug> origin/main`.
4. Build in the worktree (`./build.sh`), implement, add checks to that feature's `Sources/SelfTest<Name>.swift`
   (or a new one called from `SelfTest.swift`; keep edits to the shared SelfTest.swift to one added line).
5. Gate (all must pass): `./build.sh` builds; `Tools/selftest.sh` ends with `selftest: PASS`
   (it runs the logic and timing passes in throwaway support dirs and serialises the timing pass across agents); nothing in the diff weakens a test or a threshold; CHANGELOG.md has a line under "Unreleased".
6. Merge: rebase on `origin/main` (CHANGELOG.md and ROADMAP.md conflicts: keep both sides' lines), rerun the gate, fast-forward `main`, `git push origin main`. Tick the item in ROADMAP.md.
   If the gate fails twice, leave the branch pushed as `auto/<slug>`, write why in ROADMAP.md under the item, move on.
7. Remove the worktree when merged. One item per run; stop after it.

## Hard rules

- **Never** run `Tools/release.sh`, create tags or GitHub releases. Releases are cut by Harald's main session.
- **Never** touch `~/Applications/DockDock.app`, quit or launch the installed DockDock, or change macOS settings,
  TCC/Accessibility, the signing keychain or the user's `~/Library/Application Support/DockDock`. Self-tests use
  `DOCKDOCK_SUPPORT_DIR` pointing at an empty temp dir. Never synthesise mouse or keyboard events on the real session.
- **Never** push anything except `main` and `auto/*` branches. No force pushes. No history rewrites.
- **Never** add network calls other than the update check and the widget lookups listed in docs/audit/widgets.md (Weather and Sun Times, Crypto Ticker). No telemetry, nothing that sends user data off the Mac.
- **Never** lower a test, skip one, or raise a budget to get green. Fix the code or park the item.
- Keep macOS-first: copy the original Dock's behaviour, add our tweak on top, with an off switch (see docs/VISION.md §4).
- Permissions are optional: a feature that needs Accessibility must degrade quietly without it.
- Idle must stay idle: no timers or frame loops that run while nothing moves.
- Swift 5 mode, macOS 14+, no third-party dependencies. Match the surrounding code's style and comment tone.
- One setting, one home: new settings go on exactly one Settings page.
- Commits end with `Co-Authored-By: Claude <noreply@anthropic.com>`; messages explain the why in plain words.

## What counts as done

The feature works in the self-test, the README row/CHANGELOG line exists, and where it's visible (menus, previews,
animations) the agent says plainly that it couldn't be verified by eye, so Harald knows what to look at.

## Looking at Settings and the widget gallery

`ImageRenderer` cannot draw AppKit controls (switches, pickers, sliders, text fields): it paints a grey, washed-out page
with red "prohibited" glyphs over every control. Do not judge design from such a render. The snapshot tools therefore
put the view in a real window, bring it on screen and capture that window with `screencapture -l` (no mouse or
keyboard events are synthesised; the window is on screen for about three seconds):

```
D=$(mktemp -d)
DOCKDOCK_SUPPORT_DIR=$D build/DockDock.app/Contents/MacOS/DockDock --snapshot-settings out.png <docks|content|layout|theme|general|shortcuts|about> [dock index] [--dark] [--size 900x2200]
DOCKDOCK_SUPPORT_DIR=$D build/DockDock.app/Contents/MacOS/DockDock --snapshot-gallery out.png [all|added|new|<category>] [--dark] [--select <kind>] [--query <text>] [--size 1000x680]
```

`--size` with a tall height shows a whole page without scrolling. Look at the PNG with the Read tool. If the Mac's
screen is locked (the front app is `loginwindow`), the app can't become active: buttons and text are still right, but
switches, the sidebar and the title buttons are drawn as for an inactive window (grey). Re-run with the screen unlocked
for the final look. If `screencapture` itself is refused, the tool falls back to drawing the window's own contents.
`--snapshot-settings … themeeditor` is unchanged (it draws a borderless window with `cacheDisplay`).
