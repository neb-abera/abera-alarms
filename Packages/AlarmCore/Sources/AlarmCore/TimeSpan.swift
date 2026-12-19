import Foundation

/// A length typed as a number and a unit, such as an event's length or how
/// long before the start it rings. Stored and sent in minutes.
public struct TimeSpan: Equatable, Hashable, Sendable {
    public enum Unit: String, CaseIterable, Sendable {
        case minutes, hours, days

        public var minutes: Int {
            switch self {
            case .minutes: 1
            case .hours: 60
            case .days: 1440
            }
        }

        /// "minute" or "minutes", for the amount shown.
        public func name(_ amount: Double) -> String {
            let plural = rawValue
            return amount == 1 ? String(plural.dropLast()) : plural
        }
    }

    /// As typed, with any decimal: 1.5 hours.
    public var amount: Double
    public var unit: Unit

    public init(_ amount: Int, _ unit: Unit) {
        self.init(Double(amount), unit)
    }

    public init(_ amount: Double, _ unit: Unit) {
        self.amount = amount
        self.unit = unit
    }

    /// The largest unit that holds the minutes whole: 45 is 45 minutes, 120
    /// is 2 hours. A half hour past the first hour reads in hours: 90 is 1.5
    /// hours, as it was typed.
    public init(minutes: Int) {
        if let unit = Unit.allCases.reversed().first(where: { minutes != 0 && minutes % $0.minutes == 0 }),
            unit != .minutes
        {
            self.init(minutes / unit.minutes, unit)
        } else if minutes > 60, minutes % 30 == 0 {
            self.init(Double(minutes) / 60, .hours)
        } else {
            self.init(minutes, .minutes)
        }
    }

    /// Whole minutes, as abera.tech stores them: 1.5 hours is 90.
    public var minutes: Int { DecimalAmount.whole(amount, times: unit.minutes) }

    /// "1.5 hours", "1 hour", "45 minutes", in the region's decimal mark.
    public func words(locale: Locale = .current) -> String {
        let number = DecimalAmount.text(amount, locale: locale)
        return "\(number.isEmpty ? "0" : number) \(unit.name(amount))"
    }

    /// The amount as typed: digits only, so a paste of "30 min" keeps 30.
    /// An empty field is 0.
    public static func amount(typed text: String) -> Int {
        Int(text.filter(\.isWholeNumber).prefix(9)) ?? 0
    }
}

extension NewEvent {
    /// A new event's start: the next whole or half hour after now.
    public static func defaultStart(after now: Date = Date()) -> Date {
        let seconds = now.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: ((seconds / 1800).rounded(.down) + 1) * 1800)
    }

    /// A new event's length: 30 minutes.
    public static let defaultLength = TimeSpan(30, .minutes)
}
