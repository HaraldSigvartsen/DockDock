# App widgets: data sources and permissions (15 Dec 2026)

The widgets in `Sources/Widgets/AppWidgets*.swift` (research and ranking: [../research/app-widgets.md](../research/app-widgets.md)). The rules from
[../AUTOPILOT.md](../AUTOPILOT.md) apply: **no network call of any kind, no new permission**, nothing runs while a dock is hidden, nothing moves under
Reduce Motion, no synthesised input. Nothing here was tried against real Outlook, Teams or Slack: the pictures show sample data,
and the logic (badge parsing, totals, ordering, hours maths) is covered by `Sources/SelfTestAppWidgets.swift`.

Legend: **Badge** = the Dock badge BadgeMonitor already reads through Accessibility (needs Accessibility and Settings → "Show badges", exactly like the dock's own
badges; without them the tile still opens the app and says what is missing). Info.plist already has every usage string these need; none was added.

| Widget | Data source | Permission | Runs when | Motion | Degrades to |
| --- | --- | --- | --- | --- | --- |
| App Badge (`appBadge`) | Badge of one app, `RunningApps` for the running state | Accessibility (optional) | publishes only when the badge changes (BadgeMonitor's own 1.5 s poll, already running) | one rim flash and a pop on the badge when the count changes; none under Reduce Motion | icon, dimmed when the app is closed, a small lock when Accessibility is off |
| Unread Hub (`unreadHub`) | Badges of up to six apps, summed | Accessibility (optional) | same | digits roll and pop when the total changes, rim flash | "Allow Accessibility" in the tile |
| App Grid (`appGrid`) | Badges of four apps, running state | Accessibility (optional) | same | rim flash when the total changes | icons and running dots only |
| Workday (`workday`) | The clock and the working hours in the widget's config (default 08:00-16:00, Monday to Friday) | none | once a minute while the dock shows (`VisibleTimeline`) | ring sweeps, digits roll | - |

Notes
- The app choice is saved per widget in the dock's `config.json` (`app` / `apps`, paths). Gallery previews use Mail, Messages, FaceTime and Reminders so a picture never shows the apps on this Mac.
- A badge can be a dot ("!", "•") instead of a number; that reads as "something is waiting" and adds to a hub as attention, not as a count.
- Slack and Teams only show a badge while they run; closed apps read as "closed", not as zero.
