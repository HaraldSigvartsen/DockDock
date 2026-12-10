# Inbox

Drop ideas, bugs and wishes here, one line each, in any language, whenever you have time. The autopilot reads this
file on every run, turns each line into a ROADMAP item (or a fix), and moves it to "Handled" with what happened.

## New
<!-- one line per item; the newest on top -->
- (taken by settings-redesign agent, do not duplicate) Widget gallery density (from the main session's own look at the renders): at the default 900pt width it shows only 2 big columns, so 77 widgets take a lot of scrolling. Make cards shorter (preview + name + hover-only Add, blurb moves to the detail pane and a tooltip), 3-4 columns at 900pt, bigger window default if needed. Also check the whole render doesn't look grey-washed (agent saw it offscreen; may be an offscreen-only artifact: if so leave it).

## Handled
- Bug (from the readme agent): a dock of widgets on the right edge rendered half off-screen when the demo had 8 profiles; find out why (profile strip height vs. screen height?) and fix with a self-test.
  - Fixed: the profile strip was a single horizontal row even on side docks, wider than the panel. It now stacks in a column there, capped to the panel (self-test in SelfTestProfileStrip.swift). Not checked by eye: look at a right-edge dock with 8 profiles.
