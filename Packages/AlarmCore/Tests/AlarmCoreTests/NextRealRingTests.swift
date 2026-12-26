import Foundation
import Testing

@testable import AlarmCore

/// "Off for the next ring" takes the ring he would hear next, changes
/// counted, and a change already on that ring gives way. Neb chose this
/// on 2026-12-25 ("1: the next real ring"), after Save stayed off on a
/// Friday evening because the next ring, Saturday, already held a change.
/// Every test passes the clock in, so none depends on the hour or weekday.
@Suite struct NextRealRingTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }

    /// December 2026: the 25th is a Friday.
    func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func date(_ day: Int) -> CivilDate { CivilDate(year: 2026, month: 12, day: day)! }
    func iso(_ day: Int) -> String { date(day).iso }

    /// His night routine at 21:30 every night.
    let night = RoutineSchedule(hour: 21, minute: 30, days: [1, 2, 3, 4, 5, 6, 7], snoozeMinutes: 9)
    /// Commute at 07:00 Monday to Friday.
    let commute = RoutineSchedule(hour: 7, minute: 0, days: [1, 2, 3, 4, 5], snoozeMinutes: 9)

    func rings(at day: Int, _ hour: Int, _ minute: Int, days: [Int]? = nil) -> RoutineException {
        RoutineException(from: iso(day), to: iso(day), hour: hour, minute: minute, days: days)
    }

    func time(_ hour: Int, _ minute: Int) -> String { String(format: "%02d:%02d", hour, minute) }

    /// Builds the change the sheet saves for "the next `count` rings" and
    /// lays it over `exceptions`.
    func plan(
        _ schedule: RoutineSchedule, _ exceptions: [RoutineException], count: Int, now: Date, off: Bool = true,
        hour: Int? = nil, minute: Int? = nil
    ) throws -> (change: RoutineException, saved: [RoutineException], replaced: [RoutineException.Replacement]) {
        let rings = schedule.nextRings(
            count, from: CivilDate(now, in: calendar.timeZone), after: now, exceptions: exceptions, calendar: calendar)
        #expect(rings.count == count)
        let days = try #require(RoutineException.ringDays(rings, schedule: schedule, off: off, calendar: calendar))
        let change = RoutineException(
            from: days.from.iso, to: days.to.iso, hour: off ? nil : hour, minute: off ? nil : minute, off: off,
            days: days.days, span: .init(count: count, unit: .rings))
        let (saved, replaced) = RoutineException.replacing(change, in: exceptions, schedule: schedule)
        #expect(
            RoutineException.problems(saved, for: schedule).isEmpty,
            "\(RoutineException.problems(saved, for: schedule))")
        return (change, saved, replaced)
    }

    // MARK: The next ring as it will sound

    @Test func afterTodaysRingTheNextRingIsTheChangedOneTomorrow() {
        let saturday = rings(at: 26, 22, 30)
        let next = night.nextRings(1, from: date(25), after: at(25, 22, 0), exceptions: [saturday], calendar: calendar)
        #expect(next == [at(26, 22, 30)])
    }

    @Test func beforeTodaysRingTheNextRingIsToday() {
        let next = night.nextRings(1, from: date(25), after: at(25, 21, 0), exceptions: [], calendar: calendar)
        #expect(next == [at(25, 21, 30)])
    }

    @Test func aRingAChangeAddsCountsAndADayItTurnsOffDoesNot() {
        // Commute adds Saturday at 08:00 and is off Monday.
        let added = rings(at: 26, 8, 0, days: [6])
        let monday = RoutineException.off(from: iso(28), to: iso(28))
        let next = commute.nextRings(
            2, from: date(25), after: at(25, 16, 0), exceptions: [added, monday], calendar: calendar)
        #expect(next == [at(26, 8, 0), at(29, 7, 0)])
    }

    @Test func aLaterStartCountsFromThatDay() {
        let next = night.nextRings(1, from: date(27), after: at(25, 22, 0), exceptions: [], calendar: calendar)
        #expect(next == [at(27, 21, 30)])
    }

    // MARK: Off for the next ring

    /// The page Neb chose from: Friday at 22:00, Saturday changed to 22:30.
    @Test func offForTheNextRingReplacesSaturdaysChange() throws {
        let saturday = rings(at: 26, 22, 30)
        let (change, saved, replaced) = try plan(night, [saturday], count: 1, now: at(25, 22, 0))
        #expect(change.from == iso(26) && change.to == iso(26))
        #expect(saved == [change])
        #expect(replaced.count == 1)
        #expect(
            replaced[0].text(for: change, time: time) == "Sat 26 Dec is changed to 22:30. Save replaces it with Off.")
        // Saturday rings nothing. Sunday rings at the normal time.
        #expect(night.nextFire(after: at(25, 22, 0), exceptions: saved, calendar: calendar) == at(27, 21, 30))
    }

    @Test func offBeforeTodaysRingTakesTodaysRingAndReplacesNothing() throws {
        let saturday = rings(at: 26, 22, 30)
        let (change, saved, replaced) = try plan(night, [saturday], count: 1, now: at(25, 21, 0))
        #expect(change.from == iso(25) && change.to == iso(25))
        #expect(replaced.isEmpty)
        #expect(Set(saved) == [saturday, change])
    }

    @Test func todaysOwnRingChangedAndNotYetRungIsTheOneTurnedOff() throws {
        let tonight = rings(at: 25, 23, 0)
        let (change, saved, replaced) = try plan(night, [tonight], count: 1, now: at(25, 22, 0))
        #expect(change.from == iso(25))
        #expect(saved == [change])
        #expect(replaced.map(\.old) == [tonight])
        #expect(night.nextFire(after: at(25, 22, 0), exceptions: saved, calendar: calendar) == at(26, 21, 30))
    }

    @Test func offForTheNextTwoRingsTakesSaturdayAndSunday() throws {
        let saturday = rings(at: 26, 22, 30)
        let (change, saved, replaced) = try plan(night, [saturday], count: 2, now: at(25, 22, 0))
        #expect(change.from == iso(26) && change.to == iso(27))
        #expect(saved == [change])
        #expect(replaced.map(\.old) == [saturday])
        #expect(night.nextFire(after: at(25, 22, 0), exceptions: saved, calendar: calendar) == at(28, 21, 30))
    }

    /// A ring inside a longer change: only that ring's day gives way.
    @Test func aChangedRingInsideALongerChangeKeepsTheRestOfIt() throws {
        let early = RoutineException(from: iso(24), to: iso(27), hour: 20, minute: 0)
        let (change, saved, replaced) = try plan(night, [early], count: 1, now: at(25, 22, 0))
        #expect(change.from == iso(26) && change.to == iso(26))
        #expect(replaced.count == 1)
        #expect(
            replaced[0].text(for: change, time: time)
                == "Thu 24 Dec to Sun 27 Dec is changed to 20:00. Save replaces Sat 26 Dec and keeps the rest.")
        let kept = saved.filter { $0.id != change.id }.map { "\($0.from) \($0.to) \($0.timeText)" }
        #expect(kept == ["2026-12-24 2026-12-25 20:00", "2026-12-27 2026-12-27 20:00"])
        #expect(night.nextFire(after: at(25, 22, 0), exceptions: saved, calendar: calendar) == at(27, 20, 0))
    }

    @Test func aChangeCountedInRingsKeepsItsPiecesAsDates() throws {
        var early = RoutineException(from: iso(26), to: iso(28), hour: 20, minute: 0)
        early.span = .init(count: 3, unit: .rings)
        let (_, saved, _) = try plan(night, [early], count: 1, now: at(25, 22, 0))
        let kept = try #require(saved.first { $0.from == iso(27) })
        #expect(kept.to == iso(28) && kept.span == nil)
    }

    // MARK: Rings at for the next ring

    @Test func ringsAtOnAnAddedSaturdayKeepsItARingDay() throws {
        // Commute rings weekdays and a change adds Saturday at 08:00.
        let added = rings(at: 26, 8, 0, days: [6])
        let (change, saved, replaced) = try plan(
            commute, [added], count: 1, now: at(25, 16, 0), off: false, hour: 9, minute: 0)
        #expect(change.from == iso(26) && change.days == [6])
        #expect(replaced.map(\.old) == [added])
        #expect(
            replaced[0].text(for: change, time: time) == "Sat 26 Dec is changed to 08:00. Save replaces it with 09:00.")
        #expect(commute.nextFire(after: at(25, 16, 0), exceptions: saved, calendar: calendar) == at(26, 9, 0))
    }

    @Test func offOnTheAddedSaturdayLeavesMondayToRing() throws {
        let added = rings(at: 26, 8, 0, days: [6])
        let (_, saved, _) = try plan(commute, [added], count: 1, now: at(25, 16, 0))
        #expect(commute.nextFire(after: at(25, 16, 0), exceptions: saved, calendar: calendar) == at(28, 7, 0))
    }

    @Test func ringsAtOnPlainScheduleDaysNamesNoWeekdays() throws {
        let (change, _, replaced) = try plan(
            night, [], count: 3, now: at(25, 22, 0), off: false, hour: 20, minute: 0)
        #expect(change.days == nil)
        #expect(change.from == iso(26) && change.to == iso(28))
        #expect(replaced.isEmpty)
    }

    @Test func ringsAtThatWouldAddAWeekdayTwiceIsRefused() throws {
        // From Friday evening the next 9 rings run Sat 26 Dec to Wed 6 Jan.
        let added = rings(at: 26, 8, 0, days: [6])
        let now = at(25, 16, 0)
        let next = commute.nextRings(9, from: date(25), after: now, exceptions: [added], calendar: calendar)
        let days = try #require(RoutineException.ringDays(next, schedule: commute, off: false, calendar: calendar))
        let change = RoutineException(from: days.from.iso, to: days.to.iso, hour: 6, minute: 0, days: days.days)
        #expect(RoutineException.ringsProblem(next, change: change, schedule: commute, calendar: calendar) != nil)
        // Five rings stop before the next Saturday and fit.
        let five = Array(next.prefix(5))
        let fit = try #require(RoutineException.ringDays(five, schedule: commute, off: false, calendar: calendar))
        let short = RoutineException(from: fit.from.iso, to: fit.to.iso, hour: 6, minute: 0, days: fit.days)
        #expect(RoutineException.ringsProblem(five, change: short, schedule: commute, calendar: calendar) == nil)
    }

    // MARK: A change that reaches no ring to come

    @Test func aDayWhoseRingHasRungChangesNothingAndSaysSo() {
        // Friday 14:38: today's 07:00 Commute has rung.
        let now = at(25, 14, 38)
        let today = RoutineException(from: iso(25), to: iso(25), hour: 6, minute: 0)
        #expect(today.ringsProblem(after: now, schedule: commute, exceptions: [today], calendar: calendar) != nil)
        let off = RoutineException.off(from: iso(25), to: iso(25))
        #expect(off.ringsProblem(after: now, schedule: commute, exceptions: [off], calendar: calendar) != nil)
        // Before 07:00 the same day reaches its ring.
        #expect(
            today.ringsProblem(after: at(25, 6, 30), schedule: commute, exceptions: [today], calendar: calendar) == nil)
        // A span that reaches Monday's ring is fine.
        let through = RoutineException(from: iso(25), to: iso(28), hour: 6, minute: 0)
        #expect(through.ringsProblem(after: now, schedule: commute, exceptions: [through], calendar: calendar) == nil)
        // A day the alarm skips is the other problem, not this one.
        let saturday = RoutineException(from: iso(26), to: iso(26), hour: 6, minute: 0)
        #expect(
            saturday.ringsProblem(after: now, schedule: commute, exceptions: [saturday], calendar: calendar) == nil)
    }

    // MARK: Until and Dates start from the next real ring

    /// An Until and a Dates change built from the defaults, as the sheet
    /// builds them before he picks anything.
    func defaults(_ schedule: RoutineSchedule, now: Date, exceptions: [RoutineException] = []) throws -> (
        until: RoutineException, dates: RoutineException
    ) {
        let d = try #require(schedule.changeDefaults(after: now, exceptions: exceptions, calendar: calendar))
        let until = RoutineException.off(from: d.from.iso, to: d.to.iso)
        var withTime = until
        withTime.untilTime = String(format: "%02d:%02d", d.untilHour, d.untilMinute)
        let dates = RoutineException.off(from: d.dates.iso, to: d.dates.iso)
        return (withTime, dates)
    }

    func savable(_ change: RoutineException, _ schedule: RoutineSchedule, now: Date) -> Bool {
        RoutineException.problems([change], for: schedule).isEmpty
            && change.ringsProblem(after: now, schedule: schedule, exceptions: [change], calendar: calendar) == nil
    }

    /// The ring planned on `day` the change turns off, by the rule ring(planned:) applies.
    func turnsOff(_ change: RoutineException, _ schedule: RoutineSchedule, day: Int) -> Bool {
        let planned = schedule.instant(of: date(day), in: calendar.timeZone)!
        return schedule.ring(planned: planned, exceptions: [change], calendar: calendar) == nil
    }

    @Test func beforeTodaysRingUntilAndDatesTakeTodaysRing() throws {
        let (until, dates) = try defaults(night, now: at(25, 20, 0))
        #expect(until.from == iso(25) && until.to == iso(26) && until.untilTime == "21:30")
        #expect(turnsOff(until, night, day: 25) && !turnsOff(until, night, day: 26))
        #expect(dates.from == iso(25) && dates.to == iso(25))
        #expect(savable(until, night, now: at(25, 20, 0)) && savable(dates, night, now: at(25, 20, 0)))
    }

    @Test func afterTodaysRingUntilAndDatesTakeTomorrowsRing() throws {
        let (until, dates) = try defaults(night, now: at(25, 23, 0))
        #expect(until.from == iso(26) && until.to == iso(27) && until.untilTime == "21:30")
        #expect(turnsOff(until, night, day: 26) && !turnsOff(until, night, day: 27))
        #expect(dates.from == iso(26))
        #expect(savable(until, night, now: at(25, 23, 0)) && savable(dates, night, now: at(25, 23, 0)))
    }

    @Test func onADayTheAlarmSkipsTheyTakeTheNextWeekday() throws {
        // Commute rings weekdays at 07:00. Saturday 26 Dec at 12:00.
        let (until, dates) = try defaults(commute, now: at(26, 12, 0))
        #expect(until.from == iso(28) && until.to == iso(29) && until.untilTime == "07:00")
        #expect(turnsOff(until, commute, day: 28) && !turnsOff(until, commute, day: 29))
        #expect(dates.from == iso(28) && dates.to == iso(28))
        #expect(savable(until, commute, now: at(26, 12, 0)) && savable(dates, commute, now: at(26, 12, 0)))
    }

    /// The old default, today until the alarm's own time, covered only a ring
    /// that had rung once evening came, and the sheet refused it.
    @Test func theOldDefaultWasRefusedInTheEvening() {
        var old = RoutineException.off(from: iso(25), to: iso(25))
        old.untilTime = "21:30"
        #expect(!savable(old, night, now: at(25, 23, 0)))
    }

    /// With no rings counted, as in Until or Dates, nothing is refused for
    /// rings: the sheet refused every Rings at change there (2026-12-25).
    @Test func noRingsCountedRefusesNothing() {
        let change = RoutineException(from: iso(26), to: iso(27), hour: 4, minute: 30)
        #expect(RoutineException.ringsProblem([], change: change, schedule: night, calendar: calendar) == nil)
    }

    // MARK: Replacing in general

    @Test func aChangeThatDoesNotMeetTheNewOneStays() throws {
        let later = rings(at: 30, 20, 0)
        let (change, saved, replaced) = try plan(night, [later], count: 1, now: at(25, 22, 0))
        #expect(replaced.isEmpty)
        #expect(Set(saved) == [later, change])
    }

    @Test func anOffDayChangeIsNamedWithIsOff() throws {
        let saturdayOff = RoutineException.off(from: iso(26), to: iso(26))
        let new = RoutineException(from: iso(26), to: iso(26), hour: 20, minute: 0)
        let (saved, replaced) = RoutineException.replacing(new, in: [saturdayOff], schedule: night)
        #expect(saved == [new])
        #expect(replaced[0].text(for: new, time: time) == "Sat 26 Dec is off. Save replaces it with 20:00.")
    }

    @Test func aStepChangeAndAWholeAlarmChangeDoNotReplaceEachOther() {
        let step = UUID()
        let stepOff = RoutineException.step(step, from: iso(26), to: iso(26), offsetMinutes: nil)
        let new = RoutineException.off(from: iso(26), to: iso(26))
        let (saved, replaced) = RoutineException.replacing(new, in: [stepOff], schedule: night)
        #expect(replaced.isEmpty)
        #expect(Set(saved) == [stepOff, new])
    }

    @Test func editingAChangeDoesNotReplaceItself() {
        let saturday = rings(at: 26, 22, 30)
        var edited = saturday
        edited.hour = 23
        let (saved, replaced) = RoutineException.replacing(edited, in: [saturday], schedule: night)
        #expect(replaced.isEmpty)
        #expect(saved == [edited])
    }
}
