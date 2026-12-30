import Foundation
import Testing

@testable import AlarmCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Skip on one step for one ring, with Undo (Neb's pick 1A, 2026-12-22).
/// A skipped step does not ring, the circle stays Done, and the weekend
/// history counts Skipped apart from Done and missed.
@Suite struct StepSkipTests {
    static let zone = TimeZone(identifier: "America/New_York")!
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    let routineID = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    let tretinoin = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!, label: "Tretinoin cream, on dry skin",
        offsetMinutes: 24)
    let eyeCream = RoutineStep(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!, label: "Under eye cream", offsetMinutes: 5)
    let stamp = "2026-12-21T21:30"

    var night: Routine {
        Routine(
            id: routineID, label: "night routine", hour: 21, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [tretinoin, eyeCream])
    }

    static func at(_ hour: Int, _ minute: Int, day: Int = 21) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func key(_ step: RoutineStep) -> String {
        RoutineCycle.stepKey(routineID: routineID, stamp: stamp, stepID: step.id)
    }

    func skip(_ step: RoutineStep) -> CompletionDraft {
        CompletionDraft(
            routineId: routineID, stepId: step.id, cycle: stamp, completedAt: Self.at(21, 40), status: .skipped)
    }

    struct Rig {
        let server: FakeAlertsServer
        let alarms: MemoryAlarms
        let sync: AlarmSync
    }

    func rig(now: Date) -> Rig {
        let server = FakeAlertsServer(
            state: AlertsState(
                configured: true, timeZone: Self.zone.identifier, routines: [night], stopAfterMinutes: 30),
            token: Fixtures.token, now: { now })
        let alarms = MemoryAlarms()
        let sync = AlarmSync(
            credentials: MemoryCredentials(Fixtures.pairing), transport: server, alarms: alarms,
            documents: MemoryDocuments(), now: { now }, calendar: Self.calendar)
        return Rig(server: server, alarms: alarms, sync: sync)
    }

    /// The row shows a check-off or Done at once. abera.tech's answer then
    /// changes nothing on the screen, so the Agenda draws once for one tap.
    @Test(arguments: 0..<50) func theAnswerToACheckOffChangesNothingShown(_ index: Int) async throws {
        let rig = rig(now: Self.at(21, 20))
        let before = try #require(await rig.sync.sync().state).onScreen
        let tapped = AppClock.second(of: Self.at(21, 40).addingTimeInterval(Double(index) * 1.0137))
        let draft = CompletionDraft(routineId: routineID, stepId: tretinoin.id, cycle: stamp, completedAt: tapped)
        let mark = OutcomeDraft(routineId: routineID, cycle: stamp, status: .done, at: tapped)

        var shown = CompletionChange.applied([.complete(draft)], to: before)
        #expect(await rig.sync.completeStep(draft, photo: nil).state?.onScreen == shown)
        shown = CompletionChange.applied([.outcome(mark)], to: shown)
        #expect(await rig.sync.setOutcome(mark).state?.onScreen == shown)
    }

    /// A check-off with a photo keeps abera.tech's id, which reads the photo.
    @Test func aCheckOffWithAPhotoKeepsItsId() {
        let completion = { (hasPhoto: Bool) in
            RoutineCompletion(
                routineId: routineID, stepId: tretinoin.id, cycle: stamp, completedAt: Self.at(21, 40), id: UUID(),
                hasPhoto: hasPhoto)
        }
        let state = AlertsState(configured: true, routineCompletions: [completion(true), completion(false)])
        #expect(state.onScreen.routineCompletions.map { $0.id != nil } == [true, false])
    }

    @Test func aSkippedStepDoesNotRingAndUndoSetsItAgain() async throws {
        let rig = rig(now: Self.at(21, 20))
        _ = await rig.sync.sync()
        #expect(await rig.alarms.alarms[AlarmID.of(key: key(tretinoin))] != nil)

        let report = await rig.sync.completeStep(skip(tretinoin), photo: nil)
        #expect(report.error == nil)
        #expect(await rig.alarms.alarms[AlarmID.of(key: key(tretinoin))] == nil)
        // The step after it still rings.
        #expect(await rig.alarms.alarms[AlarmID.of(key: key(eyeCream))] != nil)
        #expect(await rig.server.completions.first?.status == .skipped)
        let listed = try #require(report.state?.routineCompletions.first)
        #expect(listed.skipped && listed.stepKey == key(tretinoin))

        _ = await rig.sync.undoStep(routineId: routineID, stepId: tretinoin.id, cycle: stamp)
        #expect(await rig.server.completions.isEmpty)
        #expect(await rig.alarms.alarms[AlarmID.of(key: key(tretinoin))]?.fireAt == Self.at(21, 54))
    }

    @Test func aSkipShowsAtOnceOfflineAndIsSentLater() async throws {
        let rig = rig(now: Self.at(21, 20))
        _ = await rig.sync.sync()
        await rig.server.setOffline(true)
        let offline = await rig.sync.completeStep(skip(tretinoin), photo: nil)
        #expect(offline.error == .offline)
        #expect(offline.state?.routineCompletions.first?.skipped == true)
        #expect(await rig.alarms.alarms[AlarmID.of(key: key(tretinoin))] == nil)
        await rig.server.setOffline(false)
        _ = await rig.sync.sync()
        #expect(await rig.server.completions.first?.status == .skipped)
    }

    @Test func aSkipCarriesNoPhoto() async throws {
        let rig = rig(now: Self.at(21, 20))
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 1, count: 20)
        let report = await rig.sync.completeStep(skip(tretinoin), photo: jpeg)
        #expect(report.error == nil)
        #expect(await rig.server.completions.first?.photo == nil)
        #expect(report.state?.routineCompletions.first?.hasPhoto == false)
    }

    @Test func doneAfterSkipReplacesIt() async throws {
        let rig = rig(now: Self.at(21, 20))
        _ = await rig.sync.completeStep(skip(tretinoin), photo: nil)
        var done = skip(tretinoin)
        done.status = .done
        _ = await rig.sync.completeStep(done, photo: nil)
        #expect(await rig.server.completions.map(\.status) == [.done])
    }

    @Test func theBodySaysSkippedAndAnOlderCopyReadsAsDone() throws {
        let body = CompletionBody(note: nil, photo: nil, completedAt: Self.at(21, 40), status: "skipped")
        let json = try #require(String(data: try ServerDates.encoder().encode(body), encoding: .utf8))
        #expect(json.contains(#""status":"skipped""#))

        let old = try ServerDates.decoder().decode(
            RoutineCompletion.self,
            from: Data(
                #"{"routineId":"00000000-0000-4000-8000-0000000000a1","stepId":"00000000-0000-4000-8000-0000000000b1","cycle":"2026-12-21T21:30","completedAt":"2026-12-22T02:40:00Z"}"#
                    .utf8))
        #expect(old.status == .done)
        let waiting = try JSONDecoder().decode(
            CompletionDraft.self,
            from: Data(
                #"{"routineId":"00000000-0000-4000-8000-0000000000A1","stepId":"00000000-0000-4000-8000-0000000000B1","cycle":"c","removePhoto":false,"completedAt":0}"#
                    .utf8))
        #expect(waiting.status == .done)
        let round = try JSONDecoder().decode(CompletionDraft.self, from: try JSONEncoder().encode(skip(tretinoin)))
        #expect(round.status == .skipped)
    }

    @Test func theStatusReadsSkippedBeforeDone() {
        let skipped = RoutineCompletion(
            routineId: routineID, stepId: tretinoin.id, cycle: stamp, completedAt: Self.at(21, 40), status: .skipped)
        #expect(StepStatus.of(ringAt: Self.at(21, 54), completion: skipped, now: Self.at(21, 40)) == .skipped)
        #expect(StepStatus.of(ringAt: Self.at(21, 54), completion: nil, now: Self.at(21, 40)) == .coming)
        var done = skipped
        done.status = .done
        #expect(StepStatus.of(ringAt: Self.at(21, 54), completion: done, now: Self.at(21, 40)) == .done)
    }

    @Test func historyCountsSkippedApartFromDoneAndMissed() {
        func step(_ label: String, _ status: RoutineCompletion.Status?) -> RoutineHistory.Step {
            RoutineHistory.Step(
                stepId: UUID(), label: label, at: Self.at(21, 54),
                completion: status.map {
                    RoutineHistory.Completion(id: UUID(), completedAt: Self.at(22, 0), status: $0)
                })
        }
        let history = RoutineHistory(cycles: [
            RoutineHistory.Cycle(
                routineId: routineID, label: "night routine", cycle: "a", at: Self.at(21, 30),
                steps: [step("Tretinoin", .skipped), step("Eye", .done)]),
            RoutineHistory.Cycle(
                routineId: routineID, label: "night routine", cycle: "b", at: Self.at(21, 30, day: 20),
                steps: [step("Tretinoin", nil), step("Eye", .done)]),
        ])
        let now = Self.at(23, 0)
        #expect(history.cycles[0].doneText(now: now) == "1 of 2 done, 1 skipped")
        #expect(history.cycles[1].doneText(now: now) == "1 of 2 done")
        let tretinoinTally = history.tally(now: now).first { $0.label == "Tretinoin" }
        #expect(tretinoinTally?.done == 0 && tretinoinTally?.skipped == 1 && tretinoinTally?.missed == 1)
        #expect(tretinoinTally?.of == 2)
    }
}

/// 5A: a skipped ring's steps fold under its Skipped line.
@Suite struct SkippedRingFoldTests {
    @Test func aSkippedRingsStepsStartFoldedAndATapOpensThem() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 6, minute: 55))!
        let wake = Routine(
            id: UUID(), label: "wake up", hour: 6, minute: 50, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(label: "Wash face", offsetMinutes: 5)])
        let cycle = try #require(RoutineCycle.around(wake, now: now, calendar: calendar).current)
        #expect(AlarmList.isOpen(wake, cycle: cycle, now: now, calendar: calendar, choices: [:]))
        #expect(!AlarmList.isOpen(wake, cycle: cycle, now: now, calendar: calendar, choices: [:], skipped: true))
        #expect(
            AlarmList.isOpen(
                wake, cycle: cycle, now: now, calendar: calendar, choices: [cycle.key: true], skipped: true))
    }
}
