import Foundation

public enum ClockText {
    /// Hours and minutes, 12- or 24-hour as the locale prefers.
    public static func time(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.locale = locale
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
