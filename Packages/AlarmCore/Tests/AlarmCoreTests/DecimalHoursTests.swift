import Foundation
import Testing

@testable import AlarmCore

/// Every hours field takes a decimal. Neb, 2026-12-15: "I can't do
/// decimals in hours for alarms. That's a failure."
@Suite struct DecimalHoursTests {
    let us = Locale(identifier: "en_US")
    let german = Locale(identifier: "de_DE")

    @Test func aTypedDecimalKeepsOneMarkInTheRegionsStyle() {
        #expect(DecimalAmount.clean("1.5", locale: us) == "1.5")
        #expect(DecimalAmount.clean("1,5", locale: us) == "1.5")
        #expect(DecimalAmount.clean("1,5", locale: german) == "1,5")
        #expect(DecimalAmount.clean("1.5", locale: german) == "1,5")
        #expect(DecimalAmount.clean("1.5.2", locale: us) == "1.52")
        #expect(DecimalAmount.clean(".", locale: us) == "0.")
        #expect(DecimalAmount.clean("1.", locale: us) == "1.")
        #expect(DecimalAmount.clean("1.555", locale: us) == "1.55")
        #expect(DecimalAmount.clean("1.5 hours", locale: us) == "1.5")
        #expect(DecimalAmount.clean("30 min", locale: us) == "30")
        #expect(DecimalAmount.clean(String(repeating: "9", count: 30), locale: us) == "999999")
        #expect(DecimalAmount.clean("", locale: us) == "")
    }

    @Test func theTextReadsAsANumber() {
        #expect(DecimalAmount.value("1.5", locale: us) == 1.5)
        #expect(DecimalAmount.value("1,5", locale: german) == 1.5)
        #expect(DecimalAmount.value("1.", locale: us) == 1)
        #expect(DecimalAmount.value("0.", locale: us) == 0)
        #expect(DecimalAmount.value("", locale: us) == 0)
        #expect(DecimalAmount.value("12", locale: us) == 12)
    }

    @Test func aNumberShowsWithTheRegionsMarkAndNoTrailingZeros() {
        #expect(DecimalAmount.text(1.5, locale: us) == "1.5")
        #expect(DecimalAmount.text(1.5, locale: german) == "1,5")
        #expect(DecimalAmount.text(2, locale: us) == "2")
        #expect(DecimalAmount.text(0, locale: us) == "")
        #expect(DecimalAmount.text(1234, locale: us) == "1234")
    }

    @Test func aDecimalSpanIsWholeMinutes() {
        #expect(TimeSpan(1.5, .hours).minutes == 90)
        #expect(TimeSpan(0.25, .hours).minutes == 15)
        #expect(TimeSpan(0.5, .days).minutes == 720)
        #expect(TimeSpan(1.33, .hours).minutes == 80)
        #expect(TimeSpan(2.5, .minutes).minutes == 3)
        #expect(TimeSpan(1e300, .days).minutes == .max)
        #expect(TimeSpan(1.5, .hours).words(locale: us) == "1.5 hours")
        #expect(TimeSpan(1.5, .hours).words(locale: german) == "1,5 hours")
        #expect(TimeSpan(1, .hours).words(locale: us) == "1 hour")
        #expect(TimeSpan(0, .minutes).words(locale: us) == "0 minutes")
    }

    @Test func aDecimalLeadStaysInsideWhatAberaTechTakes() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        var event = NewEvent(
            title: "Flight", startsAt: now.addingTimeInterval(86_400), durationMinutes: 60, location: nil,
            type: AlertType.alarm, leadMinutes: TimeSpan(1.5, .hours).minutes)
        #expect(event.leadMinutes == 90)
        #expect(event.problems(now: now).isEmpty)
        event.leadMinutes = TimeSpan(24.5, .hours).minutes
        #expect(event.problems(now: now) == ["The alert must be 0 to 1440 minutes before the start."])
    }

    @Test func aDecimalDelayIsWholeMinutes() {
        let span = TimeSpan(1.5, .hours)
        #expect(RoutineDelay.problem(adding: span.minutes, to: 0) == nil)
        #expect(RoutineDelay.total(adding: span.minutes, to: 30) == 120)
        #expect(RoutineDelay.problem(adding: TimeSpan(0.01, .hours).minutes, to: 0) == nil)
        #expect(RoutineDelay.problem(adding: TimeSpan(0.001, .hours).minutes, to: 0) == "Type at least 1 minute.")
    }

    @Test func aDecimalTimerIsWholeSeconds() {
        #expect(TimerLength(1.5, .hours).seconds == 5400)
        #expect(TimerLength(2.5, .minutes).seconds == 150)
        #expect(TimerLength(0.5, .seconds).seconds == 1)
        #expect(TimerLength(1.5, .hours).problems.isEmpty)
        #expect(TimerLength(168.5, .hours).problems == ["A timer runs at most 7 days."])
        #expect(TimerLength(1e300, .hours).seconds == .max)
    }

    @Test func everyOneAndAHalfHoursIsSentAsMinutes() {
        #expect(TypedInterval(1.5, .hours) == TypedInterval(every: 90, unit: .minutes, problem: nil))
        #expect(TypedInterval(2, .hours) == TypedInterval(every: 2, unit: .hours, problem: nil))
        #expect(TypedInterval(16.5, .hours) == TypedInterval(every: 990, unit: .minutes, problem: nil))
        #expect(TypedInterval(97, .minutes) == TypedInterval(every: 97, unit: .minutes, problem: nil))
        #expect(TypedInterval(2.5, .minutes) == TypedInterval(every: 3, unit: .minutes, problem: nil))
        #expect(TypedInterval(3, .days) == TypedInterval(every: 3, unit: .days, problem: nil))
    }

    @Test func aPartHourPastWhatMinutesHoldIsAProblem() {
        let typed = TypedInterval(20.5, .hours)
        #expect(typed.problem?.hasPrefix("Part of an hour repeats in minutes, at most 999") == true)
    }

    @Test func partOfADayIsAProblem() {
        for unit in [RoutineUnit.days, .weeks, .months, .years] {
            #expect(
                TypedInterval(1.5, unit).problem
                    == "Days, weeks, months, and years repeat in whole numbers. Use hours for part of a day.")
        }
    }

    @Test func aSavedHalfHourIntervalOpensInHours() {
        #expect(TypedInterval.shown(every: 90, unit: .minutes) == (1.5, .hours))
        #expect(TypedInterval.shown(every: 97, unit: .minutes) == (97, .minutes))
        #expect(TypedInterval.shown(every: 30, unit: .minutes) == (30, .minutes))
        #expect(TypedInterval.shown(every: 120, unit: .minutes) == (120, .minutes))
        #expect(TypedInterval.shown(every: 3, unit: .hours) == (3, .hours))
    }

    @Test func theLeadFieldOpensWhenTheAlertBecomesAnAlarm() {
        let alarm = AlertType.alarm
        let once = AlertType.notification
        #expect(LeadPrompt.opens(wasOn: true, wasType: once, isOn: true, isType: alarm))
        #expect(LeadPrompt.opens(wasOn: false, wasType: alarm, isOn: true, isType: alarm))
        #expect(!LeadPrompt.opens(wasOn: true, wasType: alarm, isOn: true, isType: alarm))
        #expect(!LeadPrompt.opens(wasOn: true, wasType: alarm, isOn: true, isType: once))
        #expect(!LeadPrompt.opens(wasOn: true, wasType: alarm, isOn: false, isType: alarm))
    }
}
