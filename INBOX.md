# Inbox

Drop ideas, bugs and wishes here, one line each, in any language, whenever you have time. The autopilot reads this
file on every run, turns each line into a ROADMAP item (or a fix), and moves it to "Handled" with what happened.

## New
<!-- one line per item; the newest on top -->

## Handled
- Bug (from the readme agent): a dock of widgets on the right edge rendered half off-screen when the demo had 8 profiles; find out why (profile strip height vs. screen height?) and fix with a self-test.
  - Fixed: the profile strip was a single horizontal row even on side docks, wider than the panel. It now stacks in a column there, capped to the panel (self-test in SelfTestProfileStrip.swift). Not checked by eye: look at a right-edge dock with 8 profiles.
- Widget gallery density: shorter cards, hover-only Add, blurb in the detail pane and tooltip; 3 columns at 900 pt, 4 at the default 1000 pt (self-tested). The grey wash in the old renders was an ImageRenderer artifact, now fixed in the snapshot tools.
  - Done by the settings-redesign pass together with the Settings redesign (less text, edge picker, Advanced folds, widget strip on Content). Not checked live: hover Add, drag from the strip.
