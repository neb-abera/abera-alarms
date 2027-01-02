import Foundation
import Testing

@testable import AlarmCore

/// Every alarm offers Done, Skip, and Delay, on the Agenda and on the
/// Alarms tab alike. On Friday 1 January 2027 at 20:00 Neb's "water grass"
/// (24 hours off) and "take out trash and recycle bins" (73 hours off)
/// offered none of them on the Alarms tab, where a ring had to be within
/// 12 hours, and all of them on the Agenda.
@Suite struct RingActionsTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }
    static let everyDay = [1, 2, 3, 4, 5, 6, 7]

    /// A local time in January 2027. The 1st is a Friday.
    func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(
            from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute, second: second))!
    }

    func alarm(
        _ n: Int, _ label: String, _ hour: Int, _ minute: Int, days: [Int] = everyDay, steps: Int = 0
    ) -> Routine {
        Routine(
            id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!, label: label, hour: hour,
            minute: minute, days: days,
            steps: (0..<steps).map { RoutineStep(label: "Step \($0)", offsetMinutes: 5) },
            updatedAt: calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
    }

    var night: Routine { alarm(1, "night routine", 21, 30, steps: 8) }
    var wake: Routine { alarm(2, "wake up", 9, 0, steps: 6) }
    var grass: Routine { alarm(3, "water grass", 20, 0) }
    var trash: Routine { alarm(4, "take out trash and recycle bins", 21, 0, days: [1]) }
    var his: [Routine] { [night, wake, grass, trash] }

    func key(_ routine: Routine, _ stamp: String) -> String {
        RoutineCycle.parentKey(routineID: routine.id, stamp: stamp)
    }

    func skip(_ routine: Routine, _ stamp: String, at: Date) -> RoutineOutcome {
        RoutineOutcome(routineId: routine.id, cycle: stamp, status: .skipped, at: at)
    }

    func stop(_ routine: Routine, _ stamp: String, at: Date) -> RoutineStop {
        RoutineStop(key: key(routine, stamp), at: at, via: "phone")
    }

    /// The ring the Alarms tab lists.
    func listed(_ routine: Routine, _ state: AlertsState, _ now: Date) -> RoutineCycle? {
        RoutineCycle.shown(
            routine, in: state, now: now, window: TimeInterval(state.stopAfterMinutes * 60), calendar: calendar)
    }

    /// Neb's phone at 20:00:26: both routines skipped for Friday, and water grass stopped.
    var friday: (state: AlertsState, now: Date) {
        let now = at(1, 20, 0, 26)
        let state = AlertsState(
            configured: true, routines: his,
            routineOutcomes: [skip(night, "2027-01-01T21:30", at: now), skip(wake, "2027-01-01T09:00", at: now)],
            routineStops: [stop(grass, "2027-01-01T20:00", at: now)])
        return (state, now)
    }

    // MARK: Every alarm

    @Test func everyAlarmOnHisPhoneOffersTheActionsForItsNextRing() throws {
        let (state, now) = friday
        let rings = [at(2, 21, 30), at(2, 9, 0), at(2, 20, 0), at(4, 21, 0)]
        for (routine, ring) in zip(his, rings) {
            let actions = RingActions.of(listed(routine, state, now), routine: routine, in: state, now: now)
            #expect(actions.ring?.at == ring, "\(routine.label)")
            #expect(actions.opens == nil, "\(routine.label)")
        }
    }

    /// The same ring offers the same on both tabs, with steps and without,
    /// however far off it is.
    @Test(arguments: [1, 13, 25, 73], [0, 3])
    func bothTabsOfferTheSame(hoursAhead: Int, steps: Int) throws {
        let now = at(1, 20, 0, 26)
        let ring = calendar.date(byAdding: .hour, value: hoursAhead, to: at(1, 20, 0))!
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: ring)
        // Weekly, so the ring `hoursAhead` off is the next one.
        let weekday = parts.weekday == 1 ? 7 : parts.weekday! - 1
        let routine = alarm(9, "Gym", parts.hour!, parts.minute!, days: [weekday], steps: steps)
        let state = AlertsState(configured: true, routines: [routine])

        let alarms = RingActions.of(listed(routine, state, now), routine: routine, in: state, now: now)
        let plans = DayTimeline.days(
            state: state, from: CivilDate(now, in: calendar.timeZone), count: 8, now: now, calendar: calendar)
        let agenda = try #require(
            plans.flatMap(\.items).compactMap { item -> RoutineCycle? in
                if case .ring(_, let cycle, _) = item.kind, cycle.at > now { return cycle }
                return nil
            }.first)

        #expect(alarms.ring?.at == ring)
        #expect(alarms.opens == nil)
        #expect(alarms == RingActions.of(agenda, routine: routine, in: state, now: now))
    }

    @Test func anAlarmThatIsOffOrAMarkedRingOffersNothing() throws {
        let (state, now) = friday
        var off = grass
        off.enabled = false
        #expect(RingActions.of(listed(off, state, now), routine: off, in: state, now: now).ring == nil)
        #expect(RingActions.of(nil, routine: grass, in: state, now: now).ring == nil)
        let skipped = try #require(RoutineCycle.around(night, now: now, calendar: calendar).next)
        #expect(RingActions.of(skipped, routine: night, in: state, now: now).ring == nil)
    }

    /// abera.tech takes a mark or a delay up to 8 days ahead, so a ring
    /// further off names the date it opens.
    @Test func aRingPastEightDaysNamesWhenItOpens() throws {
        let (state, now) = friday
        var skipped = state
        skipped.routineOutcomes.append(skip(trash, "2027-01-04T21:00", at: now))
        let cycle = listed(trash, skipped, now)
        #expect(cycle?.at == at(11, 21, 0))
        let actions = RingActions.of(cycle, routine: trash, in: skipped, now: now)
        #expect(actions.ring?.at == at(11, 21, 0))
        #expect(actions.opens == at(3, 21, 0))
        #expect(RingActions.of(cycle, routine: trash, in: skipped, now: at(3, 21, 0)).opens == nil)
    }

    /// The 8 days count to the planned time. A ring already delayed by days can be moved again.
    @Test func aDelayedRingCountsFromItsPlannedTime() {
        let now = at(1, 20, 0, 26)
        var delayed = trash
        delayed.delays = ["2027-01-04T21:00": 7 * 1440 - 60]
        let state = AlertsState(configured: true, routines: [delayed])
        let cycle = RoutineCycle.coming(delayed, in: state, now: at(8, 0, 0), calendar: calendar).open
        #expect(cycle?.at == at(11, 20, 0))
        #expect(RingActions.of(cycle, routine: delayed, in: state, now: now).opens == nil)
    }

    // MARK: Marks

    @Test func eachRingSkippedInARowKeepsItsUndo() {
        let (state, now) = friday
        var twice = state
        twice.routineOutcomes.append(skip(wake, "2027-01-02T09:00", at: now))
        twice.routineOutcomes.append(skip(wake, "2027-01-03T09:00", at: now))
        #expect(
            RingActions.marks(wake, in: twice, now: now, calendar: calendar).map(\.cycle.at)
                == [at(2, 9, 0), at(3, 9, 0)])
        #expect(listed(wake, twice, now)?.at == at(4, 9, 0))
        // None ahead: the ring that passed keeps its mark for 12 hours.
        #expect(RingActions.marks(wake, in: state, now: now, calendar: calendar).map(\.cycle.at) == [at(1, 9, 0)])
        #expect(RingActions.marks(wake, in: state, now: at(1, 21, 0), calendar: calendar).isEmpty)
        #expect(RingActions.marks(grass, in: state, now: now, calendar: calendar).isEmpty)
    }

    // MARK: A ring that is ringing

    /// Water grass had no steps, so it left its ring the second it rang,
    /// and its buttons went with it. An alarm with steps kept both.
    @Test func anAlarmWithNoStepsKeepsItsRingUntilItIsStopped() throws {
        let now = at(1, 20, 0, 26)
        var state = AlertsState(configured: true, routines: [grass, wake])
        let ringing = try #require(AlarmList.underWay(grass, in: state, now: now, calendar: calendar))
        #expect(ringing.at == at(1, 20, 0))
        #expect(listed(grass, state, now)?.at == at(1, 20, 0))
        #expect(RingActions.of(ringing, routine: grass, in: state, now: now).ring == ringing)
        #expect(AlarmList.current([grass, wake], in: state, now: now, calendar: calendar).contains(ringing.key))
        #expect(
            RingClock.text(for: grass, in: state, at: now, calendar: calendar) == "Rang today, Fri 1 Jan at 20:00")

        state.routineStops = [stop(grass, "2027-01-01T20:00", at: now)]
        #expect(AlarmList.underWay(grass, in: state, now: now, calendar: calendar) == nil)
        #expect(listed(grass, state, now)?.at == at(2, 20, 0))
        #expect(
            RingClock.text(for: grass, in: state, at: now, calendar: calendar)
                == "Rings in 23:59:34, tomorrow, Sat 2 Jan at 20:00")
    }

    @Test func aRingNobodyStoppedMovesOnWhenItsWindowEnds() {
        let state = AlertsState(configured: true, routines: [grass], stopAfterMinutes: 30)
        #expect(listed(grass, state, at(1, 20, 29))?.at == at(1, 20, 0))
        #expect(listed(grass, state, at(1, 20, 30))?.at == at(2, 20, 0))
    }

    /// A delay after Stop rings again, so the earlier Stop does not answer the moved ring.
    @Test func aStopBeforeADelayDoesNotAnswerTheMovedRing() {
        var delayed = grass
        delayed.delays = ["2027-01-01T20:00": 15]
        let state = AlertsState(
            configured: true, routines: [delayed],
            routineStops: [stop(grass, "2027-01-01T20:00", at: at(1, 20, 0, 10))])
        #expect(AlarmList.underWay(delayed, in: state, now: at(1, 20, 15, 5), calendar: calendar) != nil)
    }

    /// A ring delayed while it rang is the next to sound, so it has the buttons.
    @Test func aRingDelayedWhileItRangKeepsTheButtons() throws {
        var delayed = wake
        delayed.delays = ["2027-01-02T09:00": 30]
        let state = AlertsState(configured: true, routines: [delayed, grass])
        let now = at(2, 9, 1)
        let cycle = try #require(listed(delayed, state, now))
        #expect(cycle.at == at(2, 9, 30))
        #expect(AlarmList.current([delayed, grass], in: state, now: now, calendar: calendar) == [cycle.key])
    }

    /// An alarm moved to a time that has passed today never rang then.
    @Test func anAlarmEditedAfterItsTimeDidNotRing() {
        var edited = grass
        edited.updatedAt = at(1, 20, 5)
        let state = AlertsState(configured: true, routines: [edited])
        #expect(AlarmList.underWay(edited, in: state, now: at(1, 20, 6), calendar: calendar) == nil)
        #expect(listed(edited, state, at(1, 20, 6))?.at == at(2, 20, 0))
    }

    // MARK: What the phone holds

    /// Skipping Monday's weekly ring on the Friday before left the phone
    /// with no alarm for it at all, until a sync within 7 days of the next one.
    @Test func thePhoneHoldsTheRingAfterASkippedWeeklyOne() {
        let (state, now) = friday
        var skipped = state
        skipped.routineOutcomes.append(skip(trash, "2027-01-04T21:00", at: now))
        let held = Reconciler.routines(from: skipped, now: now, calendar: calendar).filter { $0.title == trash.label }
        #expect(held.map(\.fireAt) == [at(11, 21, 0)])
        #expect(held.map(\.key) == [key(trash, "2027-01-11T21:00")])
        #expect(Reconciler.nextRing(of: trash, in: skipped, now: now, calendar: calendar) == at(11, 21, 0))
        #expect(
            RingClock.text(for: trash, in: skipped, at: now, calendar: calendar)
                == "Rings in 10 days 00:59:34, Mon 11 Jan at 21:00")
    }

    /// Done or Skip on a ringing alarm stops it, with no connection too.
    @Test(arguments: [RoutineOutcome.Status.done, .skipped])
    func aMarkStopsARingingAlarm(status: RoutineOutcome.Status) async throws {
        let now = at(1, 20, 0, 26)
        let clock = Fixtures.TestClock(at(1, 19, 0))
        let alarms = MemoryAlarms()
        let server = FakeAlertsServer(
            state: AlertsState(configured: true, routines: [grass]), token: Fixtures.token, now: { clock.now })
        let sync = AlarmSync(
            credentials: MemoryCredentials(Fixtures.pairing), transport: server, alarms: alarms,
            documents: MemoryDocuments(), now: { clock.now }, calendar: calendar)
        _ = await sync.sync()
        clock.advance(minutes: now.timeIntervalSince(clock.now) / 60)
        await alarms.startRinging(grass.id)
        await server.setOffline(true)

        _ = await sync.setOutcome(
            OutcomeDraft(routineId: grass.id, cycle: "2027-01-01T20:00", status: status, at: now))

        #expect(try await alarms.ringingIDs().isEmpty)
        // Tomorrow's ring stays set.
        #expect(try await alarms.scheduledIDs() == [grass.id])
    }
}
