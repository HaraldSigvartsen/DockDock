# Distribution: what a stranger sees the first time, and what to tell them

DockDock is not notarized (no Apple Developer ID). This page is the source for the README install section and the
release notes. Facts below were checked on macOS 26 with a `build.sh` build; the Gatekeeper dialogs themselves can only be
seen by downloading a quarantined copy, so the wording of those is from Apple's documented behaviour and should be looked at once on a clean Mac.

## What the build is

| Property | Value | How to check |
|---|---|---|
| Architecture | arm64 only (cask says `depends_on arch: :arm64`) | `lipo -archs DockDock.app/Contents/MacOS/DockDock` prints `arm64`; `build.sh` fails if not |
| Minimum macOS | 14.0 (`LSMinimumSystemVersion`, `-target arm64-apple-macos14.0`, cask `depends_on macos: :sonoma`) | `defaults read .../Info LSMinimumSystemVersion` |
| Signature | the local "DockDock Local Signing" certificate when `~/.dockdock-signing` exists, otherwise ad hoc (`-`) | `codesign -dvv DockDock.app` (Authority line) |
| Bundle integrity | `codesign --verify --deep --strict DockDock.app` exits 0 ("valid on disk", "satisfies its Designated Requirement"); `build.sh` runs it | same command |
| Gatekeeper assessment | `spctl -a -vv DockDock.app` prints `rejected` (with `origin=DockDock Local Signing`, or no origin when ad hoc) | same command |
| Notarization | none; no Developer ID, no stapled ticket | `spctl -a -vv` never says `accepted` / `source=Notarized Developer ID` |
| Hardened runtime | off (flags `0x0`); not needed without notarization | `codesign -dvv` flags line |

`rejected` is the expected result and does not mean the bundle is damaged: it means "not signed by an identified developer
and not notarized". The same app run from the folder it was built in (never downloaded) opens without any prompt,
because Gatekeeper only checks files that carry the `com.apple.quarantine` attribute.

## What happens on first launch, by install route

Gatekeeper acts only on files with the quarantine attribute, which browsers, AirDrop, Messages and Mail attachments add.
`curl`, `git`, Homebrew and files copied from another Mac's disk don't add it.

| Route | Quarantined? | What the user sees |
|---|---|---|
| Download the zip from GitHub Releases in Safari/Chrome, unzip, drag to Applications | yes | Double-click: "DockDock cannot be opened because Apple cannot check it for malicious software" (macOS 14), or on macOS 15 and later "Apple could not verify "DockDock" is free of malware…" with only **Done** and **Move to Bin**. No Open button. |
| `brew install --cask haraldsigvartsen/dockdock/dockdock` | no: the cask's postflight runs `xattr -dr com.apple.quarantine` | Opens normally. This is the route to recommend first. |
| Built from source (`./build.sh`) | no | Opens normally. |

## Steps for a stranger who downloaded the zip

Put these in the README and in each release's notes, in this order (the first works on every macOS version this app supports):

1. Unzip and move **DockDock.app** to **Applications**.
2. Open it once. macOS refuses. Click **Done** (do not move it to the Bin).
3. Open **System Settings → Privacy & Security**, scroll to the **Security** section. It says "DockDock was blocked to protect your Mac". Click **Open Anyway**, enter your password or use Touch ID, then **Open Anyway** again in the dialog. This only appears for about an hour after the failed attempt; if it is gone, repeat step 2.
4. DockDock starts. macOS does not ask again for this copy.

Alternatives:

- Right-click (or Control-click) DockDock.app, choose **Open**, then **Open** in the dialog. This works on macOS 14 and earlier. **On macOS 15 Sequoia and later Apple removed this shortcut for unnotarized apps**; the dialog has no Open button. Use step 3 instead.
- Terminal, one line, any macOS version: `xattr -dr com.apple.quarantine /Applications/DockDock.app` and open it. This removes the quarantine flag; the app is then treated like one built locally.
- Homebrew: `brew install --cask haraldsigvartsen/dockdock/dockdock`. No prompt at all.

After an in-app update ("Check for Updates…") nothing needs repeating: the updater downloads with `URLSession`, which does not set the quarantine attribute (to be confirmed once on a real update; if the first update asks again, repeat step 3).

## Permissions after launch

Every permission is optional and asked for only when its feature is used (see README "Permissions"). Prompts a user can meet:
Accessibility (badges, window clearance, window layout, hotkeys that read windows), Screen Recording (window previews),
Calendars and Reminders (the matching widgets), Automation (Finder, System Events, Music, Spotify), and folder access for
Desktop, Documents, Downloads, removable and network volumes (folder stacks). Each has a usage string in Info.plist.
Screen Recording and Accessibility have no Info.plist key; macOS shows its own prompt.

macOS ties a granted permission to the app's code signature. The release is signed with a stable local certificate; a user who
builds it themselves with the ad hoc fallback (no `Tools/setup-signing.sh`) is asked again after every rebuild.

## What would remove all of this

Developer ID signing, the hardened runtime and notarization (`notarytool`), which needs a paid Apple Developer account. Until then,
the above is the whole story, and the Homebrew route is the one without friction.
