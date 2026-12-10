import SwiftUI

/// The app's UI is English. Dates, times and numbers use British English so text matches the UI
/// while keeping a 24-hour clock and day-month order (e.g. "Sun 6 Dec", "14:00").
let appLocale = Locale(identifier: "en_GB")

/// Calendar with Monday as the first weekday and ISO week numbers.
let appCalendar: Calendar = {
    var c = Calendar(identifier: .iso8601)
    c.locale = appLocale
    // Follows the system when the Mac changes time zone (travel, automatic zone), not just the one at launch.
    c.timeZone = .autoupdatingCurrent
    return c
}()

extension View {
    /// Apply at every root view (dock, settings, popovers hosted in AppKit) so `Text(date, format:)` is English.
    func appLocaleEnvironment() -> some View {
        environment(\.locale, appLocale).environment(\.calendar, appCalendar)
    }
}
