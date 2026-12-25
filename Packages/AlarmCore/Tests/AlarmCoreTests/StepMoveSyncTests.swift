import Foundation
import Testing

@testable import AlarmCore

/// A step moved to another alarm is two saves: the alarm it lands in, then
/// the alarm it leaves (AppModel.placeStep, in that order). The step is
/// never in neither alarm, a save the phone could not send waits on the
/// phone and goes out later, even after the app restarts, and the phone's
/// alarms follow the step at every point.
@Suite struct StepMoveSyncTests {
    let clock = Fixtures.TestClock(Fixtures.now)
    let lotion = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000F1")!, label: "body lotion", offsetMinutes: 5)
    let wakeID = UUID(uuidString: "00000000-0000-4000-8000-0000000000E1")!
    let nightID = UUID(uuidString: "00000000-0000-4000-8000-0000000000E2")!

    var wake: Routine {
        Routine(
            id: wakeID, label: "wake up", hour: 6, minute: 50, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(label: "Sunscreen moisturizer", offsetMinutes: 5)])
    }
    var night: Routine {
        Routine(
            id: nightID, label: "night routine", hour: 21, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(label: "Wash face", offsetMinutes: 1), lotion])
    }

    /// The two saves a move makes, target first.
    func moves() throws -> (target: RoutineChange, source: RoutineChange) {
        let plan = try StepMoves.place(lotion.id, .move, from: night, to: wake, after: nil, gap: 5).get()
        var target = wake.draft
        target.steps = plan.target
        var source = night.draft
        source.steps = plan.source
        return (.update(id: wakeID, draft: target), .update(id: nightID, draft: source))
    }

    /// The routines holding the step, by id.
    func holders(_ routines: [Routine]?) -> Set<UUID> {
        Set((routines ?? []).filter { $0.steps.contains { $0.id == lotion.id } }.map(\.id))
    }

    /// The routines whose step alarms on the phone ring the step.
    func ringing(_ alarms: MemoryAlarms) async -> Set<UUID> {
        let keys = await alarms.alarms.values.map(\.key)
        return Set(
            keys.compactMap { key -> UUID? in
                guard let parts = RoutineCycle.parseStepKey(key), parts.stepID == lotion.id else { return nil }
                return parts.routineID
            })
    }

    @Test func offlineBetweenTheTwoSavesTheStepIsInTheNewAlarmAndTheSecondGoesOutLater() async throws {
        let rig = Fixtures.rig([], routines: [wake, night], clock: clock)
        _ = await rig.sync.sync()
        #expect(await ringing(rig.alarms) == [nightID])
        let (target, source) = try moves()

        #expect(await rig.sync.changeRoutine(target).error == nil)
        await rig.server.setOffline(true)
        let waiting = await rig.sync.changeRoutine(source)
        #expect(waiting.error == .offline)
        // On the phone it has moved: in wake up only, and ringing there only.
        #expect(holders(waiting.state?.routines) == [wakeID])
        #expect(await ringing(rig.alarms) == [wakeID])
        // abera.tech has it in both until the second save arrives, never in neither.
        #expect(holders(await rig.server.state.routines) == [wakeID, nightID])

        await rig.server.setOffline(false)
        let online = await rig.sync.sync()
        #expect(online.error == nil)
        #expect(holders(await rig.server.state.routines) == [wakeID])
        #expect(await ringing(rig.alarms) == [wakeID])
        #expect(await rig.sync.routineChanges().isEmpty)
    }

    @Test func theSecondSaveGoesOutWhenTheAppOpensAgain() async throws {
        let rig = Fixtures.rig([], routines: [wake, night], clock: clock)
        _ = await rig.sync.sync()
        let (target, source) = try moves()
        await rig.server.setOffline(true)
        _ = await rig.sync.changeRoutine(target)
        _ = await rig.sync.changeRoutine(source)
        #expect(await rig.sync.routineChanges().count == 2)

        // The app is closed. A new start reads what the phone kept.
        let reopened = AlarmSync(
            credentials: rig.credentials, transport: rig.server, alarms: rig.alarms, documents: rig.documents,
            now: { clock.now })
        await rig.server.setOffline(false)
        let report = await reopened.sync()
        #expect(report.error == nil)
        #expect(holders(await rig.server.state.routines) == [wakeID])
        #expect(await ringing(rig.alarms) == [wakeID])
        #expect(await reopened.routineChanges().isEmpty)
    }
}
