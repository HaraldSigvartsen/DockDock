# DockDock – backlog

Requested 6 Dec 2026. First round landed 6 Dec 2026 (DockDock 2.0, build 5) – status per item below.

**Needs a hands-on check on the real Mac:** dragging in Edit Dock, the Dock Map and jiggle mode, Esc/click-outside ending jiggle mode, live window previews, and the new widgets' real actions (Mic Mute, switching sound devices, Show Desktop, ejecting, switching keyboard layout, the speed test, Join on a real Teams invite)
(needs Screen Recording for thumbnails), Bluetooth batteries and the crypto ticker (only tested with sample data).

## 1. Window preview on hover — ✅ landed (settings: on/off, delay)
- Hovering over a running app for more than 1 second shows a preview of its open windows (thumbnails) above the icon.
- Click a thumbnail to bring that window to the front; maybe close/minimise buttons on each.
- The delay (default 1 s) and on/off are settings.
- Thumbnails need ScreenCaptureKit and Screen Recording permission; window list and focusing via Accessibility (already granted for badges).

## 2. Many more widgets — ✅ 18 more landed: month calendar, time zones, sun times, to-do, quote of the day, crypto, Shortcuts, uptime, Bluetooth batteries; then (from One Switch, MeetingBar, the Windows taskbar, KDE/iStat panels) Mic Mute, Sound Devices, Show Desktop, Eject, Keyboard Layout, Calculator, Snippets, QR Code, Internet Speed, plus a Join button on Next Meeting for Teams/Zoom/Meet links
- 37 add-on widgets + 17 built-in today, with a new Controls category (Volume, Dark Mode, Keep Awake, Quick Actions moved there). Still open: CPU temperature, Spotify/Music queue, screen recorder, a global shortcut for Mic Mute.

## 3. Much more control over looks and behaviour (per dock) — ✅ mostly landed (hover effect wave/zoom/lift/none, wave width, speed, indicator style, bounce, show animation, per-icon tint and label, icon shape Original/Rounded/Circle, icon shadow None/Soft/Strong/Glow, reflection, per-icon saturation and brightness)
- Hover effect: wave (today), single-icon zoom, lift, none; wave width, maximum size, animation speed/springiness.
- Icon colours: per-dock tint (exists as icon mode) plus per-icon colour, saturation, brightness, corner style, shadow, reflection.
- Spacing, padding, corner radius, background blur/opacity, border, indicator style for running apps.
- Animation options: bounce on launch, hide/show transition style and speed.

## 4. Visual edit mode in Settings — ✅ landed as the Edit Dock page; open: drag edges to resize
- A live, editable copy of a real dock inside Settings that reflects the dock's current state (items, theme, size, running apps, badges).
- Edit creatively: drag items to reorder, drop widgets in from a gallery, click an item to change its colour/size/label, drag the edges to resize, change theme on the fly. Changes apply to the real dock immediately.

## 5. Edit mode for all docks at once — ✅ Dock Map on the Docks page, and on-screen jiggle mode (⌃⌥⌘E, menu bar, right-click, Settings → Docks)
- A screen map showing every display and every dock on it; drag docks between edges and displays, resize them, toggle them, add new ones.
- Optionally an on-screen edit mode (like "jiggle mode") on the real docks themselves.

## 6. Dock sizes and orientation — ✅ landed (size presets, left/right vertical docks)
- Distinct size presets per dock (small / medium / large / custom) in addition to the icon-size slider.
- Vertical docks on the left or right screen edge (magnification, labels, popovers, profile strip and floating mode must all work vertically).

## 7. More
- Anything else in the same spirit that makes the docks more configurable.
