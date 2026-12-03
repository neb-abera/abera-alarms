import Foundation
import Testing

@testable import AlarmCore

/// An alarm moved under another a set time after it or one of its steps,
/// and the alarm a step is offered as when it is separated. Neb asked on
/// 2026-12-02: a step set by an offset needs a time of its own as an alarm,
/// and an alarm made a step needs its offset from the alarm or a step.
@Suite struct RoutinePlacementTests {
    let wakeID = UUID(uuidString: "00000000-0000-4000-8000-0000000000D1")!
    let childID = UUID(uuidString: "00000000-0000-4000-8000-0000000000D2")!
    let beauty = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000D3")!, label: "Beauty care", offsetMinutes: 10)
    let floss = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000D4")!, label: "Floss", offsetMinutes: 20)

    var wake: Routine {
        Routine(
            id: wakeID, label: "Wake up", hour: 6, minute: 0, days: [1, 2, 3, 4, 5, 6, 7], snoozeMinutes: 7,
            steps: [beauty, floss])
    }

    func child(steps: [RoutineStep] = []) -> Routine {
        Routine(id: childID, label: "Pills", hour: 8, minute: 0, days: [6, 7], steps: steps)
    }

    func every(_ every: Int, _ unit: RoutineUnit, id: UUID? = nil, hour: Int = 9, steps: [RoutineStep] = []) -> Routine
    {
        Routine(
            id: id ?? childID, label: "Serum", hour: hour, minute: 15, days: [], steps: steps, repeatMode: .interval,
            every: every, unit: unit, startsOn: "2026-11-27")
    }

    func times(_ steps: [RoutineStep]) -> [Int] { RoutineStep.cumulativeMinutes(steps) }

    @Test func aStepASetTimeAfterTheAlarmGoesInOrderAndTheOthersKeepTheirTimes() throws {
        let draft = try RoutineChaining.subordinate(child(), under: wake, .after(anchor: nil, minutes: 5)).get()
        #expect(draft.steps.map(\.label) == ["Pills", "Beauty care", "Floss"])
        #expect(times(draft.steps) == [5, 10, 30])
        #expect(draft.steps[0].id == childID)
    }

    @Test func aStepASetTimeAfterAnotherStepCountsFromThatStep() throws {
        let draft = try RoutineChaining.subordinate(child(), under: wake, .after(anchor: beauty.id, minutes: 15)).get()
        #expect(draft.steps.map(\.label) == ["Beauty care", "Pills", "Floss"])
        #expect(times(draft.steps) == [10, 25, 30])
    }

    @Test func zeroMinutesAfterAStepRingsWithItAndComesAfterIt() throws {
        let draft = try RoutineChaining.subordinate(child(), under: wake, .after(anchor: floss.id, minutes: 0)).get()
        #expect(draft.steps.map(\.label) == ["Beauty care", "Floss", "Pills"])
        #expect(times(draft.steps) == [10, 30, 30])
    }

    @Test func theAlarmsOwnStepsComeWithIt() throws {
        let rinse = RoutineStep(label: "Rinse", offsetMinutes: 12)
        let draft = try RoutineChaining.subordinate(
            child(steps: [rinse]), under: wake, .after(anchor: nil, minutes: 2)
        ).get()
        #expect(draft.steps.map(\.label) == ["Pills", "Beauty care", "Rinse", "Floss"])
        #expect(times(draft.steps) == [2, 10, 14, 30])
    }

    @Test func aStepThatIsNotTheAlarmsIsRefused() {
        #expect(
            RoutineChaining.subordinate(child(), under: wake, .after(anchor: UUID(), minutes: 5))
                == .failure(.noSuchStep))
    }

    @Test func aStepPastADayIsRefused() {
        #expect(
            RoutineChaining.subordinate(child(), under: wake, .after(anchor: floss.id, minutes: 1440))
                == .failure(.tooLate))
        #expect(
            RoutineChaining.subordinate(child(), under: wake, .after(anchor: nil, minutes: -1)) == .failure(.tooLate))
        #expect(
            RoutineChaining.subordinate(child(), under: child(), .after(anchor: nil, minutes: 5))
                == .failure(.sameAlarm))
    }

    @Test func anIntervalAlarmHasNoOwnTimeToKeepAndGoesUnderByAnOffset() throws {
        let serum = every(97, .minutes)
        #expect(RoutineChaining.ownTimeMinutes(of: serum, under: wake) == nil)
        #expect(RoutineChaining.subordinate(serum, under: wake, .ownTime) == .failure(.interval))
        let draft = try RoutineChaining.subordinate(serum, under: wake, .after(anchor: nil, minutes: 3)).get()
        #expect(times(draft.steps) == [3, 10, 30])
        #expect(draft.steps[0].everyDays == 1)
        // An alarm on days of the week goes under an interval alarm the same way.
        let under = try RoutineChaining.subordinate(
            child(), under: every(2, .hours, id: wakeID), .after(anchor: nil, minutes: 9)
        ).get()
        #expect(under.steps.map(\.offsetMinutes) == [9])
        #expect(under.repeatMode == .interval)
    }

    @Test func ownTimeIsTheMinutesFromTheAlarmToTheOther() {
        #expect(RoutineChaining.ownTimeMinutes(of: child(), under: wake) == 120)
    }

    @Test func anAlarmEveryTwoDaysStaysEveryTwoDaysAsAStepAndComesBackTheSame() throws {
        let serum = every(2, .days)
        let draft = try RoutineChaining.subordinate(serum, under: wake, .after(anchor: nil, minutes: 195)).get()
        let step = try #require(draft.steps.first { $0.id == childID })
        #expect(step.everyDays == 2 && step.startsOn == "2026-11-27")
        var parent = wake
        parent.steps = draft.steps
        let alarm = try #require(RoutineChaining.proposedAlarm(for: childID, from: parent))
        #expect(alarm.repeatMode == .interval && alarm.every == 2 && alarm.unit == .days)
        #expect(alarm.startsOn == "2026-11-27")
        #expect(alarm.hour == 9 && alarm.minute == 15)
        #expect(alarm.days.isEmpty && alarm.problems.isEmpty)
    }

    @Test func aPlainStepIsOfferedAtItsTimeOnTheAlarmsDays() throws {
        let alarm = try #require(RoutineChaining.proposedAlarm(for: floss.id, from: wake))
        #expect(alarm.label == "Floss" && alarm.hour == 6 && alarm.minute == 30)
        #expect(alarm.days == [1, 2, 3, 4, 5, 6, 7] && alarm.repeatMode == .weekdays)
        #expect(alarm.snoozeMinutes == 7 && alarm.steps.isEmpty && alarm.problems.isEmpty)
        #expect(RoutineChaining.proposedAlarm(for: UUID(), from: wake) == nil)
    }

    @Test func aStepEveryFewDaysPastMidnightStartsADayOn() throws {
        var night = wake
        night.hour = 23
        night.minute = 30
        night.steps = [
            RoutineStep(id: childID, label: "Tretinoin", offsetMinutes: 45, everyDays: 3, startsOn: "2026-11-30")
        ]
        let alarm = try #require(RoutineChaining.proposedAlarm(for: childID, from: night))
        #expect(alarm.hour == 0 && alarm.minute == 15)
        #expect(alarm.repeatMode == .interval && alarm.every == 3 && alarm.unit == .days)
        #expect(alarm.startsOn == "2026-12-01")
    }

    @Test func aStepOfAnIntervalAlarmKeepsTheIntervalFromItsOwnTime() throws {
        let step = RoutineStep(id: childID, label: "Stand", offsetMinutes: 50)
        let parent = every(97, .minutes, id: wakeID, steps: [step])
        #expect(RoutineChaining.separate(childID, from: parent) == nil)
        let alarm = try #require(RoutineChaining.proposedAlarm(for: childID, from: parent))
        #expect(alarm.repeatMode == .interval && alarm.every == 97 && alarm.unit == .minutes)
        #expect(alarm.hour == 10 && alarm.minute == 5 && alarm.startsOn == "2026-11-27")
        #expect(alarm.problems.isEmpty)
        let late = every(1, .days, id: wakeID, hour: 23, steps: [step])
        let next = try #require(RoutineChaining.proposedAlarm(for: childID, from: late))
        #expect(next.hour == 0 && next.minute == 5 && next.startsOn == "2026-11-28")
    }

    @Test func aStepNoOneAlarmMatchesIsStillOfferedAtItsTime() throws {
        // Every 2 weeks from Sunday and Wednesday, after midnight: separate has no one alarm.
        var night = wake
        night.hour = 23
        night.minute = 0
        night.days = [3, 7]
        night.every = 2
        night.startsOn = "2026-11-23"
        night.steps = [RoutineStep(id: childID, label: "Pills", offsetMinutes: 90)]
        #expect(RoutineChaining.separate(childID, from: night) == nil)
        let alarm = try #require(RoutineChaining.proposedAlarm(for: childID, from: night))
        #expect(alarm.hour == 0 && alarm.minute == 30 && alarm.days == [1, 4])
        #expect(alarm.problems.isEmpty)
    }
}
