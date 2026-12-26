import Foundation

/// A calendar day as abera.tech sends it, yyyy-MM-dd, and as the screens
/// show it: "Sun 31 Dec 2028". Every date carries its year. Build 56 showed
/// "Sun, Dec 31" for a forecast due in 2028 (15 Dec 2026).
public enum DayText {
    public static let wire: DateFormatter = formatter("yyyy-MM-dd")
    static let shown: DateFormatter = formatter("EEE d MMM yyyy")
    /// "Tue 15 Dec 2026 21:14", in the zone given (the phone's by default).
    public static func stamp(_ date: Date, zone: TimeZone = .current) -> String {
        let formatter = formatter("EEE d MMM yyyy HH:mm")
        formatter.timeZone = zone
        return formatter.string(from: date)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    /// "Sun 31 Dec 2028" from "2028-12-31". A string that is not a date shows as sent.
    public static func display(_ wireDate: String) -> String {
        guard let date = wire.date(from: wireDate) else { return wireDate }
        return shown.string(from: date)
    }

    /// The day is before today, in the calendar's zone. Today is not past.
    public static func isPast(_ wireDate: String, today: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let date = wire.date(from: wireDate) else { return false }
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let now = calendar.dateComponents([.year, .month, .day], from: today)
        return (day.year!, day.month!, day.day!) < (now.year!, now.month!, now.day!)
    }
}

extension RequestItem {
    /// Open, and its due date has passed.
    public func overdue(today: Date = .now, calendar: Calendar = .current) -> Bool {
        guard status.isOpen, let due else { return false }
        return DayText.isPast(due, today: today, calendar: calendar)
    }
}
