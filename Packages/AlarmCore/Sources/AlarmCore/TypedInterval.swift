import Foundation

/// An interval typed with a decimal, as abera.tech stores it: a whole N
/// from 1 to 999 and a unit. Every 1.5 hours is sent as every 90 minutes.
/// Days, weeks, months, and years keep the time on the clock, so they take
/// whole numbers only.
public struct TypedInterval: Equatable, Sendable {
    public var every: Int
    public var unit: RoutineUnit
    /// Why the typed interval cannot be saved, or nil.
    public var problem: String?

    public init(_ amount: Double, _ unit: RoutineUnit) {
        let rounded = amount.rounded()
        if amount == rounded || unit == .minutes {
            self.init(every: DecimalAmount.whole(rounded, times: 1), unit: unit, problem: nil)
            return
        }
        guard unit == .hours else {
            self.init(
                every: DecimalAmount.whole(amount, times: 1), unit: unit,
                problem: "Days, weeks, months, and years repeat in whole numbers. Use hours for part of a day.")
            return
        }
        let minutes = DecimalAmount.whole(amount, times: 60)
        if minutes % 60 == 0 {
            self.init(every: minutes / 60, unit: .hours, problem: nil)
        } else if minutes > RoutineUnit.maxEvery {
            let most = DecimalAmount.text(Double(RoutineUnit.maxEvery) / 60, locale: .current)
            self.init(
                every: minutes, unit: .minutes,
                problem:
                    "Part of an hour repeats in minutes, at most \(RoutineUnit.maxEvery): \(most) hours. Type whole hours past that."
            )
        } else {
            self.init(every: minutes, unit: .minutes, problem: nil)
        }
    }

    init(every: Int, unit: RoutineUnit, problem: String?) {
        self.every = every
        self.unit = unit
        self.problem = problem
    }

    /// What the editor shows for a saved interval: every 90 minutes opens
    /// as 1.5 hours, as it was typed. Any other stays as saved.
    public static func shown(every: Int, unit: RoutineUnit) -> (amount: Double, unit: RoutineUnit) {
        if unit == .minutes, every > 60, every % 60 != 0, every % 30 == 0 {
            return (Double(every) / 60, .hours)
        }
        return (Double(every), unit)
    }
}

/// When the event editor puts the cursor in "Before the start". Neb asked
/// on 2026-12-15: making an event an alarm should offer its lead time at
/// once, so one tap sets the type and the next keys type the number.
public enum LeadPrompt {
    /// True when the change makes the alert ring until stopped.
    public static func opens(wasOn: Bool, wasType: String, isOn: Bool, isType: String) -> Bool {
        isOn && isType == AlertType.alarm && !(wasOn && wasType == AlertType.alarm)
    }
}
