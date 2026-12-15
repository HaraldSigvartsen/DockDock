# Widget spacing and per-widget options (15 Dec 2026)

Feedback (Norwegian, with a screenshot of a bottom dock): the widgets "ligger for tett". Now Playing and Next Meeting sat a few
points apart, with little room to the bar's end, and looked cramped next to app icons.

## Before: why they looked cramped

Every item was laid out with the same `g.spacing` (6 pt by default) and `g.pad` (7 pt at 50 pt icons), whatever it was. A 150 pt wide
card with big rounded corners and a 50 pt round icon were separated by the same 6 pt, so the card's flat edge and its fill read as
touching its neighbour. The cards had only their own small padding inside (about 0.13 to 0.16 of the icon size), and their corner
radius (0.24 of the height) was unrelated to the bar's.

## After (at 50 pt icons, spacing 6 pt)

| | Compact (the old look) | Normal (new default) | Roomy |
| --- | --- | --- | --- |
| Room added on each side of a widget | 0 | 5 pt | 8 pt |
| Gap icon to card | 6 pt | 11 pt | 14 pt |
| Gap card to card | 6 pt | 16 pt | 22 pt |
| Card to the bar's end | 7 pt | 12 pt | 15 pt |
| Extra padding inside a wide card | 0 | 3 pt | 5 pt |

The room is `max(spacing × 0.75, icon × 0.08)` for Normal and `max(spacing × 1.25, icon × 0.14)` for Roomy, in whole points, so it
follows the spacing slider and the icon size (28 to 96 pt) and still counts when the spacing is 0. The card's corner radius is the
bar's radius minus the bar's padding (concentric), kept between 0.2 and 0.32 of the card height.

Decisions:

* **The margin lives inside the item's slot** (`DockEntry.margin`, already included in `baseWidth`). Everything that places or hit-tests
  items (the wave, hover, keyboard focus, menu anchors, labels, drop targets, the editor) already uses `baseWidth`, so none of that maths
  changed, and the hover and no-jump checks stay as they were. The view only adds the padding that makes the slot's width real.
* **Widgets get it, icons do not.** The Trash magnifies like an icon and keeps an icon's slot. Square widgets get it too: they are cards
  once they have a background.
* **One place draws a card.** `View.tile(width:height:enabled:)` is now a modifier that reads the widget's Size, Style, inner padding
  and corner radius from the environment, so all 60-odd widgets follow the options without being edited.
* **A setting, not a constant.** `DockConfig.widgetSpacing` (Compact, Normal, Roomy), per dock, Codable with a default so old configs load as
  Normal. Settings ▸ Layout ▸ Advanced ▸ Room around widgets; listed in `SettingsCatalog`.

## Per-widget options

Right-click a widget ▸ **Customise…** opens a popover (native `NSPopover` through SwiftUI) with large buttons that apply as you click:

| Option | Stored as (in the item's `config`) | Notes |
| --- | --- | --- |
| Size: Small, Wide, Large | `wsize` = `small` or `large` (Wide is unset) | Only widgets wider than 1.15 icons. Small is 0.7× the width (at least one icon), Large 1.4× (at most 4 icons). The slot, the bar and the fit maths use the new width. |
| Style: Glass card, Flat, Bare | `wlook` | Unset follows the theme's tile backgrounds. Bare draws no background. |
| Accent colour | `tint` (existing key) | Nine swatches or Match theme; the visual editor's tint is the same value. |
| Show name on hover | `wtitle` = `1` or `0` | Unset keeps the widget's default (only widgets that show no text of their own show a name). |
| 24-hour time | `hours` = `12` (existing key) | Only Ring, Pixel, Overlap and Binary clocks. |
| Reset | removes the four keys above | An untouched widget stays byte-for-byte as before in config.json. |

Left out on purpose: °C/°F (Weather has no unit option today; a unit switch needs the forecast code and is not trivial), per-widget refresh
rates, and a free-form width.

## Checks

`Sources/SelfTestWidgetSpacing.swift` (about 30 checks): old configs load as Normal and bad values fall back; Normal gives at least 10 pt between an
icon and a card at 50 pt and at least 1.5× the spacing at every size; Compact adds nothing; Compact < Normal < Roomy in whole points and
growing with the icon size; only widgets get margins (bottom, left, right); the Trash keeps its slot; Size tiers are ordered and bounded,
square widgets have no Size, unknown values are ignored, options round-trip through JSON and clearing them leaves `config` nil; and over
81 bars (3 edges × 3 spacings × 3 sizes × 3 icon sizes) the slot under the pointer is the hovered one, the bar's centre stays put while the
pointer sweeps along it, it stays inside its panel, and widgets never magnify. The existing geometry checks (hover, no-jump, centred, pixel
snapping) run over bars that now include margins and pass unchanged.

## How it looks (snapshots)

`--snapshot out.png "" --edge bottom|left|right --widgets --wspacing compact|normal|roomy` (new fixture flags, throwaway support dir) draws a
dock with apps around Now Playing and Next Meeting. Viewed for all three edges and all three settings: gaps and padding match the table;
vertical docks keep the cards centred across the bar. Drawn with `ImageRenderer` (`OffscreenRender.active`), so blur, shadows and the
popover are not in the picture.

## Not verified by eye (look at these)

* The **Customise… popover** itself (layout, switch and button look, that it stays open while clicking, that it opens beside the widget on all
  four edges). `ImageRenderer` cannot draw it and no input is synthesised, so it was only built and exercised through the model.
* Changing **Size** live in a real dock: the bar should grow or shrink around its centre without a jump.
* The cards' **real glass** look (material, shadows) in a real window, and that the new inner padding does not squeeze Now Playing's
  controls or Next Meeting's Join button at Small size and at 28 pt icons (text scales down, but this was not looked at live).
* **Back Up / Restore Settings** panels and the confirmation alert in the menu bar menu.

## Follow-ups

Hide a running app from the dock (gap #3 in [../research/dock-gaps.md](../research/dock-gaps.md)), running-indicator size and colour, per-app badge
switch, a Customise entry in jiggle mode's item editor, °C/°F for Weather.
