import Foundation
import Testing

@testable import AlarmCore

/// What a delayed ring says about the time it was planned for. On
/// Saturday 19 December 2026 Neb's 07:30 wake up rang. abera.tech saved
/// his 30 minute delay at 07:30:08, and the moved ring was stopped at
/// 08:00:02. The screen read "Delayed 30 min" and "Rang today at 08:00",
/// and he took it for one alarm ringing twice for no reason.
@Suite struct DelayWordsTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }

    let routineID = UUID(uuidString: "00000000-0000-4000-8000-0000000000F1")!
    let wash = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000F2")!, label: "Wash face and brush teeth",
        offsetMinutes: 5)

    var wake: Routine {
        Routine(
            id: routineID, label: "wake up", hour: 7, minute: 30, days: [1, 2, 3, 4, 5, 6, 7], steps: [wash])
    }

    /// A local time on Saturday 19 December 2026.
    func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute, second: second))!
    }

    let saturday = "2026-12-19T07:30"

    func state(savedAt: Date) -> AlertsState {
        AlertsState(
            configured: true, routines: [wake], stopAfterMinutes: 180,
            routineDelays: [RoutineDelay(routineId: routineID, cycle: saturday, minutes: 30, at: savedAt)])
    }

    func cycle(_ state: AlertsState, now: Date) throws -> (Routine, RoutineCycle) {
        let routine = try #require(state.routines.first)
        let cycle = try #require(
            RoutineCycle.upcoming(routine, now: now, ahead: 86_400, calendar: calendar)
                .first { $0.stamp == saturday })
        return (routine, cycle)
    }

    /// His morning: the delay came 8 seconds into the 07:30 ring.
    @Test func aDelayDuringTheRingSaysTheRingRang() throws {
        let state = state(savedAt: at(7, 30, 8))
        let (routine, ring) = try cycle(state, now: at(7, 31))
        #expect(ring.at == at(8, 0))
        #expect(ring.planned(in: routine) == at(7, 30))
        #expect(ring.rangBeforeDelay(in: routine, state: state) == true)
        #expect(
            ring.delayText(in: routine, state: state, now: at(7, 31), calendar: calendar)
                == "Rang at 07:30. Delayed 30 min to 08:00.")
        #expect(
            RingClock.text(for: routine, in: state, at: at(7, 31), calendar: calendar)
                == "Rang at 07:30, rings again in 00:29:00, today, Sat 19 Dec at 08:00")
        // At 08:00, the screen he photographed.
        #expect(
            RingClock.text(for: routine, in: state, at: at(8, 0, 30), calendar: calendar)
                == "Rang today, Sat 19 Dec at 07:30 and again at 08:00, 1 step to go")
    }

    /// A delay saved before the ring cancels the planned ring, and says so.
    @Test func aDelayAheadOfTheRingSaysThePlannedTimeDoesNotRing() throws {
        let state = state(savedAt: at(7, 10))
        let (routine, ring) = try cycle(state, now: at(7, 11))
        #expect(ring.rangBeforeDelay(in: routine, state: state) == false)
        #expect(
            ring.delayText(in: routine, state: state, now: at(7, 11), calendar: calendar)
                == "Delayed 30 min from 07:30. 07:30 will not ring.")
        #expect(
            ring.delayText(in: routine, state: state, now: at(7, 45), calendar: calendar)
                == "Delayed 30 min from 07:30. 07:30 did not ring.")
        #expect(
            RingClock.text(for: routine, in: state, at: at(7, 11), calendar: calendar)
                == "Rings in 00:49:00, today, Sat 19 Dec at 08:00, delayed from 07:30")
        #expect(
            RingClock.text(for: routine, in: state, at: at(8, 0, 30), calendar: calendar)
                == "Rang today, Sat 19 Dec at 08:00, delayed from 07:30, 1 step to go")
    }

    /// A ring with no delay reads as before.
    @Test func aRingWithNoDelayHasNoDelayLine() throws {
        let state = AlertsState(configured: true, routines: [wake], stopAfterMinutes: 180)
        let routine = try #require(state.routines.first)
        let ring = try #require(RoutineCycle.around(routine, now: at(7, 0), calendar: calendar).next)
        #expect(ring.delayText(in: routine, state: state, now: at(7, 0), calendar: calendar) == nil)
        #expect(
            RingClock.text(for: routine, in: state, at: at(7, 0), calendar: calendar)
                == "Rings in 00:30:00, today, Sat 19 Dec at 07:30")
    }
}
