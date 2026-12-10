# Settings and widget gallery: second-pass QA

Scope: Settings window (all pages), theme editor, onboarding card, About, the widget gallery and the Content page's
"Add to Dock" strip. Method: read every control's binding, add source-scan self-tests, capture real windows with
`--snapshot-settings` / `--snapshot-gallery` (new helper flags `--docks N` and `--long-names`, see `SnapshotFixture.swift`).

Caveat: the Mac was locked while capturing, so windows were drawn inactive (grey switches and sidebar). Layout, spacing,
truncation and contrast were checked on those pictures; the active-window look needs a glance on an unlocked screen.

## Fixed

Wiring
- Every setting in `SettingsCatalog` is read by something outside Models/Settings/tests (self-test; hover effect, app menu and
  screen read through helpers). No dead setting found; the scan now guards against new ones. Symbols named in code must exist
  (the Add App button's `app.badge.plus` did not, so it drew nothing).
- Restore the macOS Dock: was always live and, with nothing saved, reset the user's own Dock prefs to defaults. Now shown only
  while DockDock has hidden the Dock or still holds saved values (`SystemDock.canRestore`).
- Shortcut recorder accepted bare ⌘ combinations and macOS-owned ones (⌘Q, ⌃Space, ⌃←) as global hot keys. `ShortcutRules.swift`
  refuses them with a short reason. Shortcut rows dim and disable when Global shortcuts is off. Key caps are spoken as words.
- Icon size could end above Magnified size (the dock ignores the lower value, the slider showed it). Now kept ≥ size + 8.
- Open at login: raw `localizedDescription` replaced by one sentence; "needs approval" state shown with an Open Login Items button.
- Accessibility trust is observed (`com.apple.accessibility.api`), so the Get set up row updates without polling. The card can
  be collapsed again once everything is on.
- Layout live preview paused when the window is inactive or Reduce Motion is on (was 30 fps).

Layout and look
- Dock picker (Content, Layout, Theme) wraps with many Docks and long names (names used to squeeze to "A…", "off" wrapped).
- Docks map name tags capped so neighbours do not overlap.
- Settings window can be made taller (900 pt wide, min 520 high); sidebar version from `Updater.currentVersion` (Info.plist).
- Accent contrast: tint falls back to system accent when the theme accent is under 3:1 on the window; text on accent chips is
  black where white fails. VoiceOver labels on icon-only buttons, pickers, toggles and sliders (value spoken).
- About: Release notes and Source code links.

Widgets (user's main complaint)
- Content strip is a 3-column grid at about twice the previous preview size, with search, Suggested first, two rows then
  Show all, hover Add, Added check, toast with Undo, keyboard focus (Tab, Return/Space). Last tab remembered.
- Gallery cards and strip tiles drag. Real Docks now accept a dragged widget (they used to take the drop and do nothing).
  Gallery reopens on the last list. Empty search state checked at min and large size, light and dark.

Copy
- British spelling in Settings (Colour); "Dock", "Docks", "Profile" capitalised in UI sentences; scan keeps it so.

## Open

- Get set up rows for Open at login and Hide the macOS Dock duplicate the Startup toggles while incomplete. Kept: the
  onboarding self-test asserts four rows. Suggest dropping the two rows later.
- Dynamic Type is not supported (fixed point sizes throughout).
- Norwegian-length labels only reasoned about for built-in English strings; user-provided names stressed with `--long-names`.
- Import from macOS Dock lives under About › Data; a better home is Content.
- The gallery has no Suggested list (its self-test pins the section count).
- Strip tab chips wrap to two lines when Files & Content does not fit.
- `gallery idle` wakeup check is close to its limit (open 5.7/s vs closed 2.3/s on one run, fine on rerun); not touched.
- Theme editor already uses Card/Row; only labels and spelling changed.

## Hand-test checklist (needs real mouse, not done by tooling)

1. Content: drag a widget tile onto the replica dock, then onto the real Dock; it appears in both. Undo in the toast removes it.
2. Content: Tab to a tile, press Return; focus ring visible; toast appears about 4 s.
3. Gallery: drag a card to the real Dock; double-click adds; close and reopen, it opens on the same list.
4. Layout: change Icon size past Magnified size; both sliders agree. Hover the preview; stops moving when window is behind others.
5. General: Replace the macOS Dock on, Restore appears; Restore brings the Dock back. With it off and nothing saved, no button.
6. Shortcuts: record ⌘Q (refused, "Add ⌃ or ⌥ too"), ⌃Space (refused, used by macOS), ⌃⌥D (accepted), Escape/Delete clears.
7. Open at login: turn on with the app unsigned; read the message; Open Login Items opens System Settings.
8. Docks: add 8 docks, long names; Docks map and picker wrap; delete the selected dock, pages follow the first.
9. Turn on VoiceOver: sidebar, pickers, toggles, sliders read with names and values.
10. Reduce Transparency and Increase Contrast on: sidebar and chips remain readable.
