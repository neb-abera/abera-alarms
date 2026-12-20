import Foundation
import Synchronization
import Testing

@testable import AlarmCore

/// Gym in DelayRingUITests: every day at 07:30, one step at the ring. It
/// rings, and Delay 2 min goes in 8 seconds into the ring.
@Suite struct DelayWhileRingingTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    let routineID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
    let stretch = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000051")!, label: "Stretch", offsetMinutes: 0)
    let stamp = "2026-12-19T07:30"

    func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        Self.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute, second: second))!
    }

    /// The delay stops both ringing alarms and holds the ring and its step
    /// 2 minutes on. A later sync, and the Stop intents iOS may run for the
    /// alarms the delay stopped, leave them held.
    @Test func aDelayWhileItRingsHoldsTheMovedRingAndItsStep() async throws {
        let gym = Routine(
            id: routineID, label: "Gym", hour: 7, minute: 30, days: [1, 2, 3, 4, 5, 6, 7], steps: [stretch],
            updatedAt: at(6, 0))
        let clock = Mutex(at(7, 29))
        let now: @Sendable () -> Date = { clock.withLock { $0 } }
        let server = FakeAlertsServer(
            state: AlertsState(configured: true, routines: [gym], stopAfterMinutes: 180), token: Fixtures.token,
            now: now)
        let alarms = MemoryAlarms()
        let sync = AlarmSync(
            credentials: MemoryCredentials(Fixtures.pairing), transport: server, alarms: alarms,
            documents: MemoryDocuments(), now: now, calendar: Self.calendar)
        _ = await sync.sync()
        let ring = AlarmID.of(key: RoutineCycle.parentKey(routineID: routineID, stamp: stamp))
        let step = RoutineCycle.stepKey(routineID: routineID, stamp: stamp, stepID: stretch.id)
        let ringing = await alarms.alarms.filter { $0.value.fireAt == at(7, 30) }.map(\.key)
        #expect(Set(ringing) == [routineID, AlarmID.of(key: step)])

        clock.withLock { $0 = at(7, 30, 8) }
        for id in ringing { await alarms.startRinging(id) }
        _ = await sync.setDelay(RoutineDelay(routineId: routineID, cycle: stamp, minutes: 2, at: at(7, 30, 8)))
        #expect(Set(await alarms.stops) == Set(ringing))
        #expect(try await alarms.ringingIDs().isEmpty)
        #expect(await alarms.alarms[routineID] == nil)
        #expect(await alarms.alarms[ring]?.fireAt == at(7, 32))
        #expect(await alarms.alarms[AlarmID.of(key: step)]?.fireAt == at(7, 32))

        clock.withLock { $0 = at(7, 30, 20) }
        _ = await sync.sync()
        _ = await sync.acknowledgeRoutine(id: routineID)
        _ = await sync.acknowledge(key: step)
        #expect(await alarms.alarms[ring]?.fireAt == at(7, 32))

        // 07:32: the moved ring and its step ring. iOS wakes the app, which
        // syncs. The sync leaves both ringing until Stop.
        clock.withLock { $0 = at(7, 32, 5) }
        await alarms.startRinging(ring)
        await alarms.startRinging(AlarmID.of(key: step))
        let stopsBefore = await alarms.stops.count
        _ = await sync.sync()
        #expect(await alarms.stops.count == stopsBefore)
        #expect(Set(try await alarms.ringingIDs()) == [ring, AlarmID.of(key: step)])
    }
}
