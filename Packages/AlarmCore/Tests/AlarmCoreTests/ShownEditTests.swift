import Foundation
import Testing

@testable import AlarmCore

/// Each edit the screen shows on the tap is the change abera.tech makes,
/// so the row does not jump when the answer comes back.
@Suite struct ShownEditTests {
    func daily(_ day: Int) -> PlannedAlert {
        var alert = Fixtures.alert("standup|day\(day)", inMinutes: Double(60 + day * 1440))
        alert.recurring = true
        alert.endsAt = alert.startsAt.addingTimeInterval(30 * 60)
        return alert
    }

    func edit(_ alert: PlannedAlert, scope: EditScope, lead: Int? = 15) -> EventEdit {
        EventEdit(
            key: alert.key, scope: scope, title: "Standup moved", startsAt: alert.startsAt.addingTimeInterval(1800),
            durationMinutes: 45, location: "Room 2", leadMinutes: lead)
    }

    /// The state abera.tech answers with, from the fake server's own routes.
    func served(
        _ alerts: [PlannedAlert], _ action: @escaping @Sendable (AlertsClient) async throws(APIError) -> AlertsState
    )
        async -> AlertsState?
    {
        await Fixtures.rig(alerts).sync.perform(action).state
    }

    @Test(arguments: [EditScope.occurrence, .series])
    func anEventEditShowsWhatAberaTechAnswers(scope: EditScope) async {
        let alerts = [daily(0), daily(1), Fixtures.alert("brief", inMinutes: 30)]
        let change = edit(alerts[0], scope: scope)
        let shown = ShownEdit.edited(Fixtures.state(alerts), change, type: nil)
        let answer = await served(alerts) { client throws(APIError) in try await client.updateEvent(change) }
        #expect(shown.alerts == answer?.alerts)
        #expect(shown.alerts[0].title == "Standup moved")
        #expect(shown.alerts[1].title == (scope == .series ? "Standup moved" : alerts[1].title))
        #expect(shown.alerts[2] == alerts[2])
    }

    /// A type set in the editor goes on every event in the series, as the type menu sets it.
    @Test func aNewTypeGoesOnTheWholeSeries() {
        let alerts = [daily(0), daily(1), Fixtures.alert("brief", inMinutes: 30)]
        let shown = ShownEdit.edited(
            Fixtures.state(alerts), edit(alerts[0], scope: .occurrence, lead: nil), type: AlertType.none)
        #expect(shown.alerts.map(\.type) == [AlertType.none, AlertType.none, AlertType.alarm])
        #expect(shown.alerts[0].typeFrom == "set")
        // No lead sent keeps the one the event had.
        #expect(shown.alerts[0].leadMinutes == alerts[0].leadMinutes)
    }

    @Test func anEditOfAnEventNoLongerListedChangesNothing() {
        let state = Fixtures.state([daily(0)])
        var gone = daily(5)
        gone.key = "other|day5"
        #expect(ShownEdit.edited(state, edit(gone, scope: .series), type: AlertType.none) == state)
    }

    @Test func aNewEventShowsUntilAberaTechNamesIt() {
        let id = UUID()
        let start = Fixtures.now.addingTimeInterval(3600)
        let event = NewEvent(
            title: "Dentist", startsAt: start, durationMinutes: 45, location: "Main St", type: AlertType.alarm,
            leadMinutes: 20)
        let shown = ShownEdit.created(Fixtures.state([]), event, id: id)
        let added = try? #require(shown.alerts.first)
        #expect(added?.key == "pending-\(id.uuidString)")
        #expect(added?.isPending == true)
        #expect(added?.alertAt == start.addingTimeInterval(-20 * 60))
        #expect(added?.durationMinutes == 45)
        #expect(added?.type == AlertType.alarm)
        #expect(!Fixtures.alert("brief", inMinutes: 30).isPending)

        let silent = NewEvent(
            title: "Lunch", startsAt: start, durationMinutes: 30, location: nil, type: AlertType.none, leadMinutes: nil)
        #expect(ShownEdit.created(Fixtures.state([]), silent, id: id).alerts.first?.alertAt == start)
    }

    @Test(arguments: [EditScope.occurrence, .series])
    func aDeleteShowsWhatAberaTechAnswers(scope: EditScope) async {
        let alerts = [daily(0), daily(1), Fixtures.alert("brief", inMinutes: 30)]
        let shown = ShownEdit.deleted(Fixtures.state(alerts), key: alerts[0].key, scope: scope)
        let key = alerts[0].key
        let answer = await served(alerts) { client throws(APIError) in
            try await client.deleteEvent(key: key, scope: scope)
        }
        #expect(shown.alerts == answer?.alerts)
        #expect(shown.alerts.count == (scope == .series ? 1 : 2))
    }

    @Test func aMuteShowsWhatAberaTechAnswers() async {
        let alerts = [Fixtures.alert("soon", inMinutes: 30), Fixtures.alert("later", inMinutes: 120)]
        let until = Fixtures.now.addingTimeInterval(3600)
        let shown = ShownEdit.muted(Fixtures.state(alerts), until: until)
        #expect(shown.mutedUntil == until)
        #expect(shown.alerts.map(\.muted) == [true, false])
        let unmuted = ShownEdit.muted(shown, until: nil)
        #expect(unmuted.mutedUntil == nil)
        #expect(unmuted.alerts.map(\.muted) == [false, false])
    }

    @Test func aMuteEndsInAnHourOrAtTheNextSixInTheMorning() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 21)))
        #expect(ShownEdit.muteEnd(.hour, now: evening, calendar: calendar) == evening.addingTimeInterval(3600))
        let morning = ShownEdit.muteEnd(.morning, now: evening, calendar: calendar)
        #expect(morning == calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 6)))
        let early = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 2)))
        #expect(
            ShownEdit.muteEnd(.morning, now: early, calendar: calendar)
                == calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 6)))
    }

    @Test func aCountdownSavedShowsAtOnceInTargetOrder() {
        let soon = Countdown(
            id: UUID(), label: "Soon", targetAt: Fixtures.now.addingTimeInterval(86_400), timeZone: "UTC")
        let late = Countdown(
            id: UUID(), label: "Late", targetAt: Fixtures.now.addingTimeInterval(10 * 86_400), timeZone: "UTC")
        var state = Fixtures.state([])
        state.countdowns = [soon, late]

        let newId = UUID()
        let draft = CountdownDraft(
            label: "  ", targetAt: Fixtures.now.addingTimeInterval(5 * 86_400), timeZone: "Asia/Amman", alarm: true,
            repeats: .weekly, repeatEvery: 2)
        let added = ShownEdit.savedCountdown(state, id: nil, draft, newId: newId)
        #expect(added.countdowns.map(\.id) == [soon.id, newId, late.id])
        #expect(added.countdowns[1].label == CountdownDraft.defaultLabel)
        #expect(added.countdowns[1].onCalendar == false)
        #expect(added.countdowns[1].alarm)
        #expect(added.countdowns[1].repeats == .weekly)
        #expect(added.countdowns[1].repeatEvery == 2)

        var moved = draft
        moved.label = "Soon, later"
        moved.targetAt = Fixtures.now.addingTimeInterval(20 * 86_400)
        let changed = ShownEdit.savedCountdown(state, id: soon.id, moved, newId: newId)
        #expect(changed.countdowns.map(\.id) == [late.id, soon.id])
        #expect(changed.countdowns[1].label == "Soon, later")
        #expect(changed.countdowns[1].timeZone == "Asia/Amman")

        #expect(ShownEdit.savedCountdown(state, id: UUID(), moved, newId: newId) == state)
        #expect(ShownEdit.deletedCountdown(state, id: soon.id).countdowns == [late])
    }
}

/// The fake server can hold changes while it answers reads, for the UI
/// tests that check a tap shows before abera.tech answers.
@Suite struct HeldChangeTests {
    /// Order, not time: a loaded runner has taken 3.9 s for one read.
    @Test func aHeldServerAnswersAReadWhileAChangeWaits() async throws {
        let rig = Fixtures.rig([Fixtures.alert("standup", inMinutes: 30)])
        await rig.server.holdChanges(for: .seconds(600))
        let client = AlertsClient(pairing: Fixtures.pairing, transport: rig.server)
        let change = Task { try await client.skip(key: "standup") }
        let read = try await client.status()
        #expect(read.alerts.first?.skipped == false)
        #expect(await rig.server.state.alerts.first?.skipped == false)
        change.cancel()
        // A cancelled hold ends at once, and the change then lands.
        _ = try await change.value
        #expect(await rig.server.state.alerts.first?.skipped == true)
    }
}
