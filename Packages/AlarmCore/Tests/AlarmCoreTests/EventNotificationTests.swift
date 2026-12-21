import Foundation
import Testing

@testable import AlarmCore

/// An event's several reminders, from abera.tech's JSON to Done, Skip,
/// Delay, and a new set of leads.
@Suite struct EventNotificationTests {
    func heldKeys(_ rig: Fixtures.Rig) async -> Set<String> {
        Set(await rig.alarms.alarms.values.map(\.key))
    }

    /// Event "e" at 40 minutes from now, with reminders 30 and 10 minutes before.
    func event() -> PlannedAlert {
        var alert = Fixtures.alert("e", inMinutes: 10, lead: 30)
        alert.notifications = [30, 10].map { lead in
            EventNotification(
                key: EventNotification.key(event: "e", lead: lead), leadMinutes: lead,
                alertAt: alert.startsAt.addingTimeInterval(-Double(lead) * 60))
        }
        return alert
    }

    func note(_ state: AlertsState?, _ key: String) -> EventNotification? {
        state?.alerts.first { $0.key == "e" }?.notifications.first { $0.key == key }
    }

    // MARK: Decoding

    @Test func aReminderSentWithOnlyItsKeyGetsTheDefaults() throws {
        let note = try JSONDecoder().decode(EventNotification.self, from: Data(#"{"key":"e#leave"}"#.utf8))
        #expect(note.id == "e#leave")
        #expect(note.kind == .before)
        #expect(note.leadMinutes == nil)
        #expect(note.alertAt == .distantPast)
        #expect(!note.acknowledged)
        #expect(!note.skipped)
        #expect(note.delayedTo == nil)
        #expect(note.pending)
    }

    @Test func aReminderSentWholeKeepsEveryField() throws {
        let json =
            #"{"key":"e#30","kind":"leaveBy","leadMinutes":30,"alertAt":0,"#
            + #""acknowledged":true,"skipped":true,"delayedTo":60}"#
        let note = try JSONDecoder().decode(EventNotification.self, from: Data(json.utf8))
        #expect(note.kind == .leaveBy)
        #expect(note.leadMinutes == 30)
        #expect(note.acknowledged)
        #expect(note.skipped)
        #expect(note.ringsAt == Date(timeIntervalSinceReferenceDate: 60))
    }

    @Test func eachModeHasItsName() {
        #expect(EventMode.inPerson.name == "In person")
        #expect(EventMode.virtual.name == "Virtual")
    }

    @Test func notingAStoredReminderChangesOnlyThatOne() {
        let alert = event().noting("e#10") { $0.skipped = true }
        #expect(alert.notifications.map(\.skipped) == [false, true])
    }

    @Test func aReminderPastFourWeeksIsRefused() {
        #expect(EventEdit.leadProblems([40_321]) == ["A reminder is 0 minutes to 4 weeks before the start."])
        #expect(EventEdit.leadProblems([40_320, 0]).isEmpty)
    }

    // MARK: Done, Skip, and Delay on one reminder

    @Test func doneAndSkipReachOneReminderAndLeaveTheOther() async {
        let rig = Fixtures.rig([event()])
        _ = await rig.sync.sync()
        let done = await rig.sync.perform { client throws(APIError) in try await client.acknowledge(key: "e#30") }
        #expect(note(done.state, "e#30")?.acknowledged == true)
        #expect(note(done.state, "e#10")?.acknowledged == false)
        let skipped = await rig.sync.perform { client throws(APIError) in try await client.skip(key: "e#10") }
        #expect(note(skipped.state, "e#10")?.skipped == true)
        let back = await rig.sync.perform { client throws(APIError) in try await client.unskip(key: "e#10") }
        #expect(note(back.state, "e#10")?.skipped == false)
    }

    @Test func aDelayMovesOneReminderByItsMinutesOrToItsTime() async {
        let rig = Fixtures.rig([event()])
        _ = await rig.sync.sync()
        let ten = event().notifications[1]
        let delayed = await rig.sync.perform { client throws(APIError) in
            try await client.delayNotification(key: "e#10", minutes: 5)
        }
        #expect(delayed.error == nil)
        #expect(note(delayed.state, "e#10")?.delayedTo == ten.alertAt.addingTimeInterval(5 * 60))
        #expect(note(delayed.state, "e#30")?.delayedTo == nil)
        let until = Fixtures.now.addingTimeInterval(3600)
        let moved = await rig.sync.perform { client throws(APIError) in
            try await client.delayNotification(key: "e#10", minutes: 1, until: until)
        }
        #expect(note(moved.state, "e#10")?.ringsAt == until)
    }

    @Test func aDelayOfNoMinutesOrOnNoReminderIsRefused() async {
        let rig = Fixtures.rig([event()])
        _ = await rig.sync.sync()
        let zero = await rig.sync.perform { client throws(APIError) in
            try await client.delayNotification(key: "e#10", minutes: 0)
        }
        #expect(zero.error != nil)
        let missing = await rig.sync.perform { client throws(APIError) in
            try await client.delayNotification(key: "e#45", minutes: 5)
        }
        #expect(missing.error != nil)
        #expect(note(missing.state, "e#10")?.delayedTo == nil)
    }

    // MARK: A new set of leads

    @Test func newLeadsReplaceTheRemindersAndMoveTheEarliestAlert() async {
        let original = event()
        let rig = Fixtures.rig([original])
        _ = await rig.sync.sync()
        let edit = EventEdit(
            key: "e", scope: .occurrence, title: original.title, startsAt: original.startsAt, durationMinutes: nil,
            location: nil, leadMinutes: nil, leads: [60, 15, 0])
        let report = await rig.sync.perform { client throws(APIError) in try await client.updateEvent(edit) }
        #expect(report.error == nil)
        let saved = report.state?.alerts.first { $0.key == "e" }
        #expect(saved?.remindersSet == true)
        #expect(saved?.notifications.map { $0.leadMinutes } == [60, 15, 0])
        #expect(saved?.alertAt == original.startsAt.addingTimeInterval(-3600))
    }

    @Test func aMovedStartMovesEveryReminderWithIt() async {
        let original = event()
        let rig = Fixtures.rig([original])
        _ = await rig.sync.sync()
        let later = original.startsAt.addingTimeInterval(1800)
        let edit = EventEdit(
            key: "e", scope: .occurrence, title: original.title, startsAt: later, durationMinutes: nil, location: nil,
            leadMinutes: nil)
        let report = await rig.sync.perform { client throws(APIError) in try await client.updateEvent(edit) }
        #expect(note(report.state, "e#30")?.alertAt == later.addingTimeInterval(-1800))
        #expect(note(report.state, "e#10")?.alertAt == later.addingTimeInterval(-600))
    }
}

/// How a change to an alarm or a step reads, and what is wrong with one.
@Suite struct RoutineExceptionTextTests {
    let step = UUID(uuidString: "5A1E0000-0000-4000-8000-000000000001")!

    @Test func aChangeSaysWhatItDoes() {
        #expect(
            RoutineException(from: "2026-12-21", to: "2026-12-21", hour: nil, minute: nil, off: true).behaviorText
                == "Off")
        #expect(
            RoutineException(from: "2026-12-21", to: "2026-12-21", hour: 5, minute: 30).behaviorText
                == "Rings at 05:30")
        #expect(
            RoutineException(
                from: "2026-12-21", to: "2026-12-21", hour: nil, minute: nil, stepID: step, offsetMinutes: 7
            ).behaviorText == "Rings 7 min after the step before")
    }

    @Test func aChangeWithNoSpanOrEndTimeLastsItsDates() {
        let change = RoutineException(from: "2026-12-21", to: "2026-12-23", hour: 5, minute: 30)
        #expect(change.lastsText == change.rangeText)
    }

    @Test func aStepOffsetPastTheLimitAndASpanOfNoneAreRefused() {
        let late = RoutineException(
            from: "2026-12-21", to: "2026-12-21", hour: nil, minute: nil, stepID: step,
            offsetMinutes: RoutineException.maxOffsetMinutes + 1)
        #expect(late.problems.contains { $0.hasPrefix("A step rings 0 to ") })
        let none = RoutineException(
            from: "2026-12-21", to: "2026-12-21", hour: 5, minute: 30, span: .init(count: 0, unit: .days))
        #expect(none.problems.contains("Choose 1 to \(RoutineException.maxSpanCount)."))
    }

    @Test func aStepChangeIsFoundByTheRingItCovers() {
        let change = RoutineException(
            from: "2026-12-21", to: "2026-12-21", hour: nil, minute: nil, stepID: step, offsetMinutes: 9)
        let routine = Routine(
            id: UUID(), label: "Wake up", hour: 7, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(id: step, label: "Wash face", offsetMinutes: 5)], exceptions: [change])
        #expect(routine.stepChange(step, forStamp: "2026-12-21T07:30") == change)
        #expect(routine.stepChange(step, forStamp: "2026-12-22T07:30") == nil)
        #expect(routine.stepChange(step, forStamp: "not a stamp") == nil)
    }
}
