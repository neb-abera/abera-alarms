import Foundation
import Testing

@testable import AlarmCore

/// A routine's exceptions on the phone: the ring moves on the dates of a
/// range and comes back after it, steps move with it, the stamp stays the
/// normal one, an off range rings nothing, and AlarmKit holds the routine
/// ring by ring while a range is still to come. Neb asked on 2026-12-15 for
/// an earlier wake-up for a day or a couple of weeks that returns to normal.
@Suite struct RoutineExceptionTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }

    let routineID = UUID(uuidString: "0D8C6F1E-3F6E-4A53-9D53-8F1B2A7C4D10")!
    let meds = RoutineStep(
        id: UUID(uuidString: "5A1E0000-0000-4000-8000-000000000001")!, label: "Take medication", offsetMinutes: 5)
    let beauty = RoutineStep(
        id: UUID(uuidString: "5A1E0000-0000-4000-8000-000000000002")!, label: "Beauty care", offsetMinutes: 10)
    let early = UUID(uuidString: "E1E10000-0000-4000-8000-000000000001")!

    func wake(_ exceptions: [RoutineException] = []) -> Routine {
        Routine(
            id: routineID, label: "Wake up", hour: 6, minute: 45, days: [1, 2, 3, 4, 5, 6, 7], steps: [meds, beauty],
            exceptions: exceptions)
    }

    func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func range(_ from: Int, _ to: Int, _ hour: Int, _ minute: Int) -> RoutineException {
        RoutineException(
            id: early, from: String(format: "2026-12-%02d", from), to: String(format: "2026-12-%02d", to), hour: hour,
            minute: minute)
    }

    func off(_ from: Int, _ to: Int) -> RoutineException {
        .off(from: String(format: "2026-12-%02d", from), to: String(format: "2026-12-%02d", to))
    }

    // MARK: The model

    @Test func anOlderServerSendsNoneAndARangeDecodesWhole() throws {
        let old = #"{"id":"0d8c6f1e-3f6e-4a53-9d53-8f1b2a7c4d10","hour":6,"minute":45,"days":[1]}"#
        #expect(try JSONDecoder().decode(Routine.self, from: Data(old.utf8)).exceptions.isEmpty)
        let new = #"""
            {"id":"0d8c6f1e-3f6e-4a53-9d53-8f1b2a7c4d10","hour":6,"minute":45,"days":[1],"exceptions":[
              {"id":"e1e10000-0000-4000-8000-000000000001","from":"2026-12-16","to":"2026-12-17","hour":5,"minute":30,"off":false},
              {"id":"e1e10000-0000-4000-8000-000000000002","from":"2026-12-24","to":"2026-12-24","hour":null,"minute":null,"off":true}]}
            """#
        let routine = try JSONDecoder().decode(Routine.self, from: Data(new.utf8))
        #expect(routine.exceptions.map(\.timeText) == ["05:30", "Off"])
        #expect(routine.exceptions[1].off)
    }

    @Test func aDraftWithNoExceptionsSendsNoKeySoAberaTechKeepsItsOwn() throws {
        let body = try JSONEncoder().encode(RoutineDraft(hour: 6, minute: 45, days: [1]).body)
        let sent = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["exceptions"] == nil)
        let withOne = try JSONEncoder().encode(wake([range(16, 17, 5, 30)]).draft.body)
        let list = try #require(
            (JSONSerialization.jsonObject(with: withOne) as? [String: Any])?["exceptions"] as? [Any])
        #expect(list.count == 1)
        // Deleting the last one sends an empty list, which clears them.
        let none = try JSONEncoder().encode(wake().draft.body)
        let empty = try #require((JSONSerialization.jsonObject(with: none) as? [String: Any])?["exceptions"] as? [Any])
        #expect(empty.isEmpty)
    }

    @Test func theScreenSaysTheRangeAndTheTime() {
        #expect(range(16, 18, 5, 30).rangeText == "Wed 16 Dec to Fri 18 Dec")
        #expect(range(16, 16, 5, 30).rangeText == "Wed 16 Dec")
        #expect(off(24, 24).timeText == "Off")
    }

    @Test func theChecksAberaTechMakesAreMadeBeforeSending() {
        let schedule = wake().schedule
        #expect(RoutineException.problems([range(16, 17, 5, 30)], for: schedule).isEmpty)
        #expect(!RoutineException.problems([range(17, 16, 5, 30)], for: schedule).isEmpty)
        let overlap = RoutineException.problems([range(16, 20, 5, 30), off(20, 21)], for: schedule)
        #expect(overlap.contains { $0.contains("same day") })
        #expect(RoutineException.problems([range(16, 19, 5, 30), off(20, 21)], for: schedule).isEmpty)
        var once = schedule
        once.days = []
        #expect(!RoutineException.problems([range(16, 16, 5, 30)], for: once).isEmpty)
        var hourly = schedule
        hourly.repeatMode = .interval
        hourly.unit = .hours
        hourly.every = 3
        hourly.days = []
        hourly.startsOn = "2026-12-01"
        #expect(!RoutineException.problems([range(16, 16, 5, 30)], for: hourly).isEmpty)
        #expect(RoutineException.problems([off(16, 16)], for: hourly).isEmpty)
        let year = RoutineException(from: "2026-12-16", to: "2027-12-17", hour: 5, minute: 0)
        #expect(!year.problems.isEmpty)
        #expect(RoutineException(from: "2026-12-16", to: "2027-12-16", hour: 5, minute: 0).problems.isEmpty)
    }

    @Test func savingReplacesTheRangeWithTheSameIdAndKeepsThemSorted() {
        let later = off(24, 24)
        let saved = RoutineException.saving(range(16, 17, 5, 0), in: [later, range(16, 16, 5, 30)])
        #expect(saved.map(\.from) == ["2026-12-16", "2026-12-24"])
        #expect(saved[0].minute == 0)
    }

    // MARK: Rings

    @Test func theRingMovesOnTheRangesDatesAndComesBackTheDayAfter() {
        let routine = wake([range(16, 17, 5, 30)])
        #expect(routine.nextFire(after: at(15, 12, 0), calendar: calendar) == at(16, 5, 30))
        #expect(routine.nextFire(after: at(16, 5, 30), calendar: calendar) == at(17, 5, 30))
        #expect(routine.nextFire(after: at(17, 5, 30), calendar: calendar) == at(18, 6, 45))
    }

    @Test func offRingsNothingOnItsDatesAndALongOffRangeIsWalkedPast() {
        let routine = wake([off(16, 31)])
        #expect(
            routine.nextFire(after: at(15, 12, 0), calendar: calendar)
                == calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 6, minute: 45)))
    }

    @Test func aRangeLaterThanTheNormalTimeIsFoundAfterTheNormalTimeHasPassed() {
        let routine = wake([range(16, 16, 9, 0)])
        #expect(routine.nextFire(after: at(16, 7, 0), calendar: calendar) == at(16, 9, 0))
    }

    @Test func theCycleKeepsTheNormalStampAndItsStepsMoveWithTheRing() throws {
        let routine = wake([range(16, 16, 5, 30)])
        let cycle = try #require(RoutineCycle.ringing(routine, at: at(16, 6, 45), calendar: calendar))
        #expect(cycle.stamp == "2026-12-16T06:45")
        #expect(cycle.at == at(16, 5, 30))
        #expect(cycle.steps.map(\.at) == [at(16, 5, 35), at(16, 5, 45)])
        #expect(
            cycle.steps[0].key
                == "routine:0d8c6f1e-3f6e-4a53-9d53-8f1b2a7c4d10:2026-12-16T06:45:step:5a1e0000-0000-4000-8000-000000000001"
        )
        #expect(RoutineCycle.ringing(wake([off(16, 16)]), at: at(16, 6, 45), calendar: calendar) == nil)
    }

    @Test func aDelayCountsFromTheRangesTime() throws {
        var routine = wake([range(16, 16, 5, 30)])
        routine.delays = ["2026-12-16T06:45": 20]
        let cycle = try #require(RoutineCycle.ringing(routine, at: at(16, 6, 45), calendar: calendar))
        #expect(cycle.at == at(16, 5, 50))
    }

    @Test func theCycleUnderWayAndTheNextOneFollowTheMovedRing() {
        let earlier = wake([range(16, 16, 5, 30)])
        // 06:00 on the 16th: the 05:30 ring has rung, the planned 06:45 is gone.
        let morning = RoutineCycle.around(earlier, now: at(16, 6, 0), calendar: calendar)
        #expect(morning.current?.stamp == "2026-12-16T06:45")
        #expect(morning.current?.at == at(16, 5, 30))
        #expect(morning.next?.at == at(17, 6, 45))
        // 05:00: yesterday's ring is under way, and 05:30 is next.
        let dawn = RoutineCycle.around(earlier, now: at(16, 5, 0), calendar: calendar)
        #expect(dawn.current?.stamp == "2026-12-15T06:45")
        #expect(dawn.next?.at == at(16, 5, 30))
        // A later time: at 07:00 the 09:00 ring is still to come.
        let later = RoutineCycle.around(wake([range(16, 16, 9, 0)]), now: at(16, 7, 0), calendar: calendar)
        #expect(later.current?.stamp == "2026-12-15T06:45")
        #expect(later.next?.at == at(16, 9, 0))
        // Off: the 16th has no cycle.
        let skipped = RoutineCycle.around(wake([off(16, 16)]), now: at(16, 12, 0), calendar: calendar)
        #expect(skipped.current?.stamp == "2026-12-15T06:45")
        #expect(skipped.next?.stamp == "2026-12-17T06:45")
    }

    @Test func upcomingLeavesOutOffDatesAndHoldsMovedRings() {
        let routine = wake([range(16, 16, 5, 30), off(17, 17)])
        let cycles = RoutineCycle.upcoming(routine, now: at(15, 12, 0), ahead: 4 * 86_400, calendar: calendar)
        #expect(cycles.map(\.stamp).contains("2026-12-16T06:45"))
        #expect(!cycles.map(\.stamp).contains("2026-12-17T06:45"))
        #expect(cycles.first { $0.stamp == "2026-12-16T06:45" }?.at == at(16, 5, 30))
    }

    // MARK: What AlarmKit holds

    @Test func aRangeStillToComeHoldsTheRoutineRingByRingUnderTheNormalKeys() {
        let state = AlertsState(configured: true, routines: [wake([range(17, 17, 5, 30), off(18, 18)])])
        let held = Reconciler.desired(from: state, now: at(15, 12, 0), acknowledgedHere: [], calendar: calendar)
        let rings = held.filter { $0.title == "Wake up" }
        #expect(rings.allSatisfy { $0.routine == nil })
        let moved = rings.first { $0.key.hasSuffix("2026-12-17T06:45") }
        #expect(moved?.fireAt == at(17, 5, 30))
        #expect(!rings.contains { $0.key.hasSuffix("2026-12-18T06:45") })
        #expect(rings.contains { $0.key.hasSuffix("2026-12-19T06:45") && $0.fireAt == at(19, 6, 45) })
        let medication = held.first { $0.key.hasSuffix("2026-12-17T06:45:step:\(meds.id.uuidString.lowercased())") }
        #expect(medication?.fireAt == at(17, 5, 35))
    }

    @Test func aRangeThatEndedGivesTheRepeatingAlarmBack() {
        let state = AlertsState(configured: true, routines: [wake([range(10, 12, 5, 30)])])
        let held = Reconciler.desired(from: state, now: at(15, 12, 0), acknowledgedHere: [], calendar: calendar)
        let ring = held.first { $0.title == "Wake up" }
        #expect(ring?.routine != nil)
        #expect(ring?.fireAt == at(16, 6, 45))
    }

    @Test func theCountdownBesideTheAlarmCountsToTheMovedRing() {
        let routine = wake([range(16, 16, 5, 30)])
        let state = AlertsState(configured: true, routines: [routine])
        #expect(Reconciler.nextRing(of: routine, in: state, now: at(15, 12, 0), calendar: calendar) == at(16, 5, 30))
        #expect(RingClock.text(for: routine, at: at(16, 5, 0), calendar: calendar) == "Rings in 00:30:00")
    }

    // MARK: A change made on the phone

    @Test func aChangeMadeOfflineShowsAtOnceAndAnUpdateWithoutTheListKeepsIt() {
        let state = AlertsState(configured: true, routines: [wake()])
        var draft = wake().draft
        draft.exceptions = [range(16, 16, 5, 30)]
        let shown = RoutineChange.overlay(state, [.update(id: routineID, draft: draft)])
        #expect(shown.routines[0].exceptions == [range(16, 16, 5, 30)])
        var older = wake().draft
        older.exceptions = nil
        let kept = RoutineChange.overlay(shown, [.update(id: routineID, draft: older)])
        #expect(kept.routines[0].exceptions == [range(16, 16, 5, 30)])
    }

    @Test func aDraftQueuedByAnOlderBuildDecodesWithNoList() throws {
        let queued = #"{"label":"Wake up","hour":6,"minute":45,"days":[1]}"#
        #expect(try JSONDecoder().decode(RoutineDraft.self, from: Data(queued.utf8)).exceptions == nil)
    }

    // MARK: Days an exception adds

    func weekdays(_ exceptions: [RoutineException] = []) -> Routine {
        var routine = wake(exceptions)
        routine.days = [1, 2, 3, 4, 5]
        return routine
    }

    /// Saturday 19 December at 08:00.
    var saturday: RoutineException {
        RoutineException(id: early, from: "2026-12-19", to: "2026-12-19", hour: 8, minute: 0, days: [6])
    }

    @Test func anExceptionWithWeekdaysAddsARingOnADayTheAlarmSkips() throws {
        let routine = weekdays([saturday])
        #expect(routine.nextFire(after: at(18, 12, 0), calendar: calendar) == at(19, 8, 0))
        #expect(routine.nextFire(after: at(19, 8, 0), calendar: calendar) == at(21, 6, 45))
        let around = RoutineCycle.around(routine, now: at(18, 12, 0), calendar: calendar)
        #expect(around.next?.stamp == "2026-12-19T06:45")
        #expect(around.next?.at == at(19, 8, 0))
        #expect(around.next?.steps.map(\.at) == [at(19, 8, 5), at(19, 8, 15)])
    }

    @Test func anAddedDayIsHeldAsAOneTimeAlarmAndShowsOnTheDay() {
        let state = AlertsState(configured: true, routines: [weekdays([saturday])])
        let held = Reconciler.desired(from: state, now: at(15, 12, 0), acknowledgedHere: [], calendar: calendar)
        #expect(held.contains { $0.key.hasSuffix("2026-12-19T06:45") && $0.fireAt == at(19, 8, 0) })
        let plan = DayTimeline.plan(
            state: state, day: CivilDate(year: 2026, month: 12, day: 19)!, now: at(15, 12, 0), calendar: calendar)
        #expect(plan.items.first?.at == at(19, 8, 0))
    }

    @Test func weekdaysLimitAnExceptionAndTheOtherDaysKeepTheirTime() {
        let routine = weekdays([
            RoutineException(from: "2026-12-14", to: "2026-12-25", hour: 5, minute: 30, days: [1, 2, 3])
        ])
        #expect(routine.nextFire(after: at(15, 12, 0), calendar: calendar) == at(16, 5, 30))
        #expect(routine.nextFire(after: at(16, 12, 0), calendar: calendar) == at(17, 6, 45))
    }

    @Test func twoExceptionsOnTheSameDatesWithDifferentWeekdaysDoNotClash() {
        let schedule = weekdays().schedule
        let week = RoutineException(from: "2026-12-14", to: "2026-12-25", hour: 5, minute: 30, days: [1, 2, 3, 4, 5])
        #expect(RoutineException.problems([week, saturday], for: schedule).isEmpty)
        let all = RoutineException(from: "2026-12-14", to: "2026-12-25", hour: 5, minute: 30)
        #expect(!RoutineException.problems([all, saturday], for: schedule).isEmpty)
        #expect(!RoutineException(from: "2026-12-19", to: "2026-12-19", hour: 8, minute: 0, days: []).problems.isEmpty)
        #expect(saturday.rangeText == "Sat 19 Dec")
        #expect(
            RoutineException(from: "2026-12-14", to: "2026-12-25", hour: 5, minute: 30, days: [1, 2, 3]).rangeText
                == "Mon 14 Dec to Fri 25 Dec, Mon Tue Wed only")
    }

    /// On 2026-12-17 an Off change for Fri 18 Dec with Friday turned off
    /// saved, read "Off on 0 days", and the editor listed "Fri 18 Dec, Off".
    @Test func aChangeThatCoversNoDayCannotBeSavedAndNamesItsWeekdays() {
        let schedule = wake().schedule
        let noFriday = RoutineException.off(from: "2026-12-18", to: "2026-12-18", days: [1, 2, 3, 4, 6, 7])
        #expect(noFriday.dayCount(for: schedule) == 0)
        #expect(
            RoutineException.problems([noFriday], for: schedule)
                == ["No day in Fri 18 Dec, Mon Tue Wed Thu Sat Sun only is changed. Choose other dates or weekdays."])
        #expect(noFriday.rangeText == "Fri 18 Dec, Mon Tue Wed Thu Sat Sun only")
        // The same day with Friday kept changes one day and saves.
        let friday = RoutineException.off(from: "2026-12-18", to: "2026-12-18", days: [5])
        #expect(friday.dayCount(for: schedule) == 1)
        #expect(RoutineException.problems([friday], for: schedule).isEmpty)
        #expect(friday.rangeText == "Fri 18 Dec")
        // A change with no weekdays on a day the alarm skips changes nothing.
        let saturdayOff = off(19, 19)
        #expect(saturdayOff.dayCount(for: weekdays().schedule) == 0)
        #expect(!RoutineException.problems([saturdayOff], for: weekdays().schedule).isEmpty)
        // A ring added on a skipped day counts.
        #expect(saturday.dayCount(for: weekdays().schedule) == 1)
    }

    @Test func weekdaysTravelWithTheRangeAndAreLeftOutWhenNone() throws {
        let body = try JSONEncoder().encode(saturday)
        let sent = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["days"] as? [Int] == [6])
        let plain = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(off(16, 16))) as? [String: Any])
        #expect(plain["days"] == nil)
    }
}

/// Changes to one step, changes that last for the next N rings, days, or
/// weeks, and changes that end at a time. Neb asked on 2026-12-17 to mark
/// an alarm or one of its sub-alarms with a change that returns on its own.
@Suite struct StepAndSpanExceptionTests {
    var calendar: Calendar { RoutineExceptionTests.calendar }
    let base = RoutineExceptionTests()

    func cycle(_ routine: Routine, _ day: Int) -> RoutineCycle {
        RoutineCycle.make(routine, at: base.at(day, 6, 45), calendar: calendar)
    }

    @Test func aStepChangeMovesThatStepAloneAndTheRingStays() {
        let change = RoutineException.step(base.meds.id, from: "2026-12-17", to: "2026-12-18", offsetMinutes: 20)
        let routine = base.wake([change])
        let changed = cycle(routine, 17)
        #expect(changed.at == base.at(17, 6, 45))
        #expect(changed.steps.map(\.at) == [base.at(17, 7, 5), base.at(17, 7, 15)])
        // The day after the range rings as saved.
        #expect(cycle(routine, 19).steps.map(\.at) == [base.at(19, 6, 50), base.at(19, 7, 0)])
    }

    @Test func aStepChangeCanTurnTheStepOffAndTheKeyOfTheOtherStepStays() {
        let change = RoutineException.step(base.meds.id, from: "2026-12-17", to: "2026-12-17", offsetMinutes: nil)
        #expect(change.off)
        let routine = base.wake([change])
        let changed = cycle(routine, 17)
        #expect(changed.steps.map(\.step.id) == [base.beauty.id])
        #expect(
            changed.steps.first?.key
                == RoutineCycle.stepKey(routineID: routine.id, stamp: changed.stamp, stepID: base.beauty.id))
        #expect(cycle(routine, 18).steps.count == 2)
    }

    @Test func aStepChangeLeavesTheNextRingOfTheAlarmAlone() {
        let change = RoutineException.step(base.meds.id, from: "2026-12-17", to: "2026-12-20", offsetMinutes: nil)
        let routine = base.wake([change])
        #expect(routine.nextFire(after: base.at(17, 0, 0), calendar: calendar) == base.at(17, 6, 45))
    }

    @Test func aChangeUntilATimeCoversTheRingsBeforeIt() {
        var change = base.range(17, 18, 5, 30)
        change.untilTime = "06:00"
        let routine = base.wake([change])
        #expect(cycle(routine, 17).at == base.at(17, 5, 30))
        // 06:45 on the last date is after 06:00, so it rings at its own time.
        #expect(cycle(routine, 18).at == base.at(18, 6, 45))
        change.untilTime = "07:00"
        #expect(cycle(base.wake([change]), 18).at == base.at(18, 5, 30))
        #expect(change.lastsText == "Until Fri 18 Dec 07:00, from Thu 17 Dec")
    }

    @Test func theNextNRingsDaysAndWeeksWorkOutTheirLastDate() throws {
        let first = try #require(CivilDate(iso: "2026-12-17"))
        let daily = base.wake()
        #expect(daily.lastDate(of: .init(count: 3, unit: .rings), from: first, calendar: calendar)?.iso == "2026-12-19")
        #expect(daily.lastDate(of: .init(count: 3, unit: .days), from: first, calendar: calendar)?.iso == "2026-12-19")
        #expect(daily.lastDate(of: .init(count: 2, unit: .weeks), from: first, calendar: calendar)?.iso == "2026-12-30")
        // Weekdays only: three rings from Thursday reach Monday.
        var weekdays = daily
        weekdays.days = [1, 2, 3, 4, 5]
        #expect(
            weekdays.lastDate(of: .init(count: 3, unit: .rings), from: first, calendar: calendar)?.iso == "2026-12-21")
        // Today's 06:45 has rung by noon: the next ring is tomorrow's.
        #expect(
            daily.lastDate(
                of: .init(count: 1, unit: .rings), from: first, after: base.at(17, 12, 0), calendar: calendar)?
                .iso == "2026-12-18")
        var change = base.range(17, 21, 5, 30)
        change.span = .init(count: 3, unit: .rings)
        #expect(change.lastsText == "For the next 3 rings, through Mon 21 Dec")
    }

    @Test func aStepChangeAndAWholeChangeOnTheSameDaysDoNotClash() {
        let whole = base.range(17, 18, 5, 30)
        let step = RoutineException.step(base.meds.id, from: "2026-12-17", to: "2026-12-18", offsetMinutes: 0)
        let routine = base.wake([whole, step])
        #expect(routine.exceptionProblems.isEmpty)
        let changed = cycle(routine, 17)
        #expect(changed.at == base.at(17, 5, 30))
        #expect(changed.steps.map(\.at) == [base.at(17, 5, 30), base.at(17, 5, 40)])
        let twice = RoutineException.step(base.meds.id, from: "2026-12-18", to: "2026-12-19", offsetMinutes: 1)
        #expect(!base.wake([step, twice]).exceptionProblems.isEmpty)
    }

    @Test func anAddedDayEndingBeforeTheAlarmsTimeAddsNoRingThatDay() {
        // Weekdays Monday to Friday; a change adds Saturday 19 Dec at 08:00,
        // until 06:00 that day: before the 06:45 it would ring, so no ring.
        var routine = base.wake()
        routine.days = [1, 2, 3, 4, 5]
        var change = RoutineException(from: "2026-12-19", to: "2026-12-19", hour: 8, minute: 0, days: [6])
        change.untilTime = "06:00"
        routine.exceptions = [change]
        #expect(
            routine.schedule.addedRings(
                routine.exceptions, from: base.at(18, 0, 0), through: base.at(20, 0, 0), calendar: calendar
            ).isEmpty)
        change.untilTime = "07:00"
        routine.exceptions = [change]
        #expect(
            routine.schedule.addedRings(
                routine.exceptions, from: base.at(18, 0, 0), through: base.at(20, 0, 0), calendar: calendar
            ).count == 1)
    }

    @Test func aChangeToAStepTheAlarmLostIsAProblem() {
        let change = RoutineException.step(UUID(), from: "2026-12-17", to: "2026-12-17", offsetMinutes: nil)
        #expect(base.wake([change]).exceptionProblems.contains("A change names a step the alarm no longer has."))
    }

    @Test func aStepChangeKeepsItsFieldsThroughJSONAndAnOldChangeStillReads() throws {
        let change = RoutineException.step(
            base.meds.id, from: "2026-12-17", to: "2026-12-19", offsetMinutes: 15, untilTime: "07:00",
            span: .init(count: 3, unit: .days))
        let data = try JSONEncoder().encode(change)
        #expect(try JSONDecoder().decode(RoutineException.self, from: data) == change)
        let old =
            #"{"id":"E1E10000-0000-4000-8000-000000000001","from":"2026-12-17","to":"2026-12-17","hour":5,"minute":30}"#
        let read = try JSONDecoder().decode(RoutineException.self, from: Data(old.utf8))
        #expect(read.isWhole && !read.off && read.hour == 5)
        let offStep =
            #"{"id":"E1E10000-0000-4000-8000-000000000001","from":"2026-12-17","to":"2026-12-17","stepId":"5A1E0000-0000-4000-8000-000000000001"}"#
        #expect(try JSONDecoder().decode(RoutineException.self, from: Data(offStep.utf8)).off)
    }
}
