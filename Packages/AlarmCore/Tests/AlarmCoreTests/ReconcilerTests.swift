import Foundation
import Testing

@testable import AlarmCore

@Suite struct ReconcilerTests {
    let now = Fixtures.now

    func keys(_ alarms: [DesiredAlarm]) -> [String] { alarms.map(\.key) }

    @Test func ringsOnlyWhatIsStillAnAlarm() {
        let state = Fixtures.state([
            Fixtures.alert("alarm", inMinutes: 30),
            Fixtures.alert("notification", inMinutes: 30, type: AlertType.notification),
            Fixtures.alert("none", inMinutes: 30, type: AlertType.none),
            Fixtures.alert("skipped", inMinutes: 30, skipped: true),
            Fixtures.alert("muted", inMinutes: 30, muted: true),
            Fixtures.alert("acknowledged", inMinutes: 30, acknowledged: true),
            Fixtures.alert("acknowledged-here", inMinutes: 30),
            Fixtures.alert("past", inMinutes: -1),
            Fixtures.alert("now", inMinutes: 0),
        ])
        let desired = Reconciler.desired(from: state, now: now, acknowledgedHere: ["acknowledged-here"])
        #expect(keys(desired) == ["alarm"])
    }

    @Test func honoursTheMuteEvenWhenTheListIsStale() {
        let state = Fixtures.state(
            [Fixtures.alert("inside", inMinutes: 30), Fixtures.alert("after", inMinutes: 90)],
            mutedUntil: now.addingTimeInterval(3600))
        #expect(keys(Reconciler.desired(from: state, now: now, acknowledgedHere: [])) == ["after"])
    }

    @Test func ringsNothingForAnUnconfiguredServer() {
        var state = Fixtures.state([Fixtures.alert("a", inMinutes: 30)])
        state.configured = false
        #expect(Reconciler.desired(from: state, now: now, acknowledgedHere: []).isEmpty)
    }

    @Test func ordersByTimeThenKeyAndDropsDuplicates() {
        let state = Fixtures.state([
            Fixtures.alert("b", inMinutes: 20), Fixtures.alert("a", inMinutes: 20),
            Fixtures.alert("c", inMinutes: 10), Fixtures.alert("a", inMinutes: 20),
        ])
        #expect(keys(Reconciler.desired(from: state, now: now, acknowledgedHere: [])) == ["c", "a", "b"])
    }

    @Test func alarmIDsAreStableAndDistinct() {
        let first = AlarmID.of(key: "uid|2026-09-21T15:00:00Z")
        #expect(first == AlarmID.of(key: "uid|2026-09-21T15:00:00Z"))
        #expect(first != AlarmID.of(key: "uid|2026-09-22T15:00:00Z"))
        let text = first.uuidString
        #expect(text[text.index(text.startIndex, offsetBy: 14)] == "8")
        #expect("89AB".contains(text[text.index(text.startIndex, offsetBy: 19)]))
    }

    func alarm(_ key: String, inMinutes minutes: Double) -> DesiredAlarm {
        let alert = Fixtures.alert(key, inMinutes: minutes)
        return DesiredAlarm(
            id: AlarmID.of(key: key), key: key, title: alert.title, location: nil,
            fireAt: alert.alertAt, startsAt: alert.startsAt)
    }

    @Test func schedulesWhatIsMissing() {
        let a = alarm("a", inMinutes: 10)
        let changes = Reconciler.changes(desired: [a], ledger: [:], system: [])
        #expect(changes == AlarmChanges(cancel: [], schedule: [a]))
    }

    @Test func leavesWhatAlreadyMatches() {
        let a = alarm("a", inMinutes: 10)
        #expect(Reconciler.changes(desired: [a], ledger: [a.id: a], system: [a.id]).isEmpty)
    }

    @Test func movesAnAlarmWhoseTimeChanged() {
        let before = alarm("a", inMinutes: 10)
        var after = before
        after.fireAt = before.fireAt.addingTimeInterval(300)
        let changes = Reconciler.changes(desired: [after], ledger: [before.id: before], system: [before.id])
        #expect(changes == AlarmChanges(cancel: [before.id], schedule: [after]))
    }

    @Test func retitlesAnAlarmWhoseEventWasRenamed() {
        let before = alarm("a", inMinutes: 10)
        var after = before
        after.title = "Renamed"
        let changes = Reconciler.changes(desired: [after], ledger: [before.id: before], system: [before.id])
        #expect(changes == AlarmChanges(cancel: [before.id], schedule: [after]))
    }

    @Test func cancelsWhatIsNoLongerWantedWhoeverMadeIt() {
        let stranger = UUID()
        let old = alarm("old", inMinutes: 10)
        let changes = Reconciler.changes(desired: [], ledger: [old.id: old], system: [old.id, stranger])
        #expect(Set(changes.cancel) == [old.id, stranger])
        #expect(changes.schedule.isEmpty)
    }

    @Test func schedulesAgainWhatTheSystemDropped() {
        let a = alarm("a", inMinutes: 10)
        let changes = Reconciler.changes(desired: [a], ledger: [a.id: a], system: [])
        #expect(changes == AlarmChanges(cancel: [], schedule: [a]))
    }

    /// For any server list and any phone, applying the changes leaves the
    /// phone holding exactly the wanted alarms, and a second pass changes
    /// nothing.
    @Test func applyingTheChangesConverges() {
        var generator = SeededGenerator(seed: 0x5EED)
        for _ in 0..<500 {
            let alerts = (0..<Int.random(in: 0...12, using: &generator)).map { index in
                Fixtures.alert(
                    "k\(Int.random(in: 0...8, using: &generator))",
                    inMinutes: Double(Int.random(in: -30...600, using: &generator)),
                    type: [AlertType.alarm, AlertType.notification, AlertType.none][index % 3],
                    skipped: Bool.random(using: &generator) && Bool.random(using: &generator),
                    muted: Bool.random(using: &generator) && Bool.random(using: &generator),
                    acknowledged: Bool.random(using: &generator) && Bool.random(using: &generator))
            }
            let state = Fixtures.state(alerts)
            let desired = Reconciler.desired(from: state, now: now, acknowledgedHere: [])

            var ledger: [UUID: DesiredAlarm] = [:]
            var system = Set<UUID>()
            for index in 0..<Int.random(in: 0...6, using: &generator) {
                let stale = alarm("k\(index)", inMinutes: Double(Int.random(in: 1...600, using: &generator)))
                if Bool.random(using: &generator) { ledger[stale.id] = stale }
                if Bool.random(using: &generator) { system.insert(stale.id) }
            }
            if Bool.random(using: &generator) { system.insert(UUID()) }

            let changes = Reconciler.changes(desired: desired, ledger: ledger, system: system)
            for id in changes.cancel {
                system.remove(id)
                ledger[id] = nil
            }
            for alarm in changes.schedule {
                system.insert(alarm.id)
                ledger[alarm.id] = alarm
            }

            #expect(system == Set(desired.map(\.id)))
            #expect(Reconciler.changes(desired: desired, ledger: ledger, system: system).isEmpty)
        }
    }
}

/// Each reminder of an event is its own alarm, and so is the time to leave.
/// Neb asked on 2026-12-17 for several reminders on one event.
@Suite struct ReminderAlarmTests {
    let now = Fixtures.now

    func event(_ notes: [EventNotification], leaveBy: Bool? = nil) -> PlannedAlert {
        var alert = Fixtures.alert("dentist", inMinutes: 120)
        alert.notifications = notes
        alert.leaveByChoice = leaveBy
        return alert
    }

    func note(_ lead: Int, acknowledged: Bool = false, skipped: Bool = false, delayed: Int? = nil) -> EventNotification
    {
        let start = now.addingTimeInterval(120 * 60)
        return EventNotification(
            key: EventNotification.key(event: "dentist", lead: lead), leadMinutes: lead,
            alertAt: start.addingTimeInterval(-Double(lead) * 60), acknowledged: acknowledged, skipped: skipped,
            delayedTo: delayed.map { start.addingTimeInterval(-Double(lead - $0) * 60) })
    }

    @Test func eachPendingReminderIsAnAlarmUnderItsOwnKey() {
        let state = Fixtures.state([event([note(60), note(15), note(30, acknowledged: true), note(5, skipped: true)])])
        let desired = Reconciler.desired(from: state, now: now, acknowledgedHere: ["dentist#15"])
        #expect(desired.map(\.key) == ["dentist#60"])
        #expect(desired.first?.fireAt == now.addingTimeInterval(60 * 60))
        #expect(desired.first?.id == AlarmID.of(key: "dentist#60"))
    }

    @Test func aDelayedReminderRingsAtItsNewTime() {
        let state = Fixtures.state([event([note(15, delayed: 10)])])
        let desired = Reconciler.desired(from: state, now: now, acknowledgedHere: [])
        #expect(desired.first?.fireAt == now.addingTimeInterval(115 * 60))
    }

    @Test func anOlderServerKeepsTheOneAlarmUnderTheEventsKey() {
        let state = Fixtures.state([Fixtures.alert("old", inMinutes: 30)])
        #expect(Reconciler.desired(from: state, now: now, acknowledgedHere: []).map(\.key) == ["old"])
    }

    @Test func anEventInPersonRingsGetReadyAndLeaveFromTheTripAndTheArrivalBuffer() {
        // The event starts at 130 min. Arrive 15 early, a 25 min trip: leave at 90, get ready at 60.
        var alert = event([note(15)])
        alert.location = "2 Oak Ave"
        let state = Fixtures.state([alert])
        let desired = Reconciler.desired(from: state, now: now, acknowledgedHere: [], trips: ["dentist": 25 * 60])
        #expect(desired.map(\.key) == ["dentist#ready", "dentist#leave", "dentist#15"])
        #expect(desired.map(\.fireAt) == [60, 90, 105].map { now.addingTimeInterval(Double($0) * 60) })
        #expect(desired.first?.title == "Get ready for Event dentist")
        // With no trip known the times count from the arrival buffer alone.
        let unknown = Reconciler.desired(from: state, now: now, acknowledgedHere: [])
        #expect(unknown.map(\.fireAt) == [85, 105, 115].map { now.addingTimeInterval(Double($0) * 60) })
        // Turned off on the event, or stopped, they do not ring.
        var off = alert
        off.leaveBy = false
        #expect(
            Reconciler.desired(from: Fixtures.state([off]), now: now, acknowledgedHere: []).map(\.key) == ["dentist#15"]
        )
        #expect(
            !Reconciler.desired(from: state, now: now, acknowledgedHere: ["dentist#ready"]).map(\.key)
                .contains("dentist#ready"))
    }

    @Test func aVirtualEventRingsTenAndTwoMinutesBeforeUntilItsRemindersAreSet() {
        var alert = Fixtures.alert("call", inMinutes: 60)
        alert.location = "https://teams.microsoft.com/l/meetup-join/1"
        alert.remindersSet = false
        let desired = Reconciler.desired(from: Fixtures.state([alert]), now: now, acknowledgedHere: [])
        #expect(desired.map(\.key) == ["call#10", "call#2"])
        #expect(desired.map(\.fireAt) == [60, 68].map { now.addingTimeInterval(Double($0) * 60) })
        #expect(alert.effectiveMode == .virtual)
        #expect(!alert.leaveBy)
    }

}

/// Done, Skip, and Delay on the get-ready and leave notifications, which the
/// phone works out: the first mark stores them under their keys.
@Suite struct WorkedOutNotificationTests {
    let now = Fixtures.now

    @Test func skippingTheTimeToLeaveStoresItAndItNoLongerRings() {
        var alert = Fixtures.alert("dentist", inMinutes: 120)
        alert.location = "2 Oak Ave"
        let skipped = alert.noting(EventNotification.leaveKey(event: "dentist")) { $0.skipped = true }
        #expect(skipped.notifications.map(\.key) == ["dentist#leave"])
        #expect(skipped.notifications.first?.kind == .leaveBy)
        let keys = Reconciler.desired(from: Fixtures.state([skipped]), now: now, acknowledgedHere: []).map(\.key)
        #expect(keys == ["dentist#ready", "dentist"])
    }

    @Test func aDelayOnGetReadyKeepsTheTimeThePhoneWorkedOut() {
        var alert = Fixtures.alert("dentist", inMinutes: 120)
        alert.location = "2 Oak Ave"
        let settings = PhoneSettings()
        let ready = alert.notifications(trip: 600, settings: settings).first { $0.kind == .getReady }!
        let later = ready.ringsAt.addingTimeInterval(600)
        let delayed = alert.noting(ready.key) { $0.delayedTo = later }
        let again = delayed.notifications(trip: 600, settings: settings).first { $0.kind == .getReady }!
        #expect(again.ringsAt == later)
        #expect(again.alertAt == ready.alertAt)
        // An unknown key changes nothing.
        #expect(alert.noting("dentist#99") { $0.skipped = true }.notifications.isEmpty)
    }
}

/// The trip to an event is kept across a relaunch, so the leave alarm set
/// again by a sync in the background keeps its time and does not fall back
/// to the start less the arrival buffer.
@Suite struct TripPersistenceTests {
    @Test func aTripSetOnceHoldsTheLeaveAlarmAfterARelaunch() async {
        var alert = Fixtures.alert("dentist", inMinutes: 120)
        alert.location = "2 Oak Ave"
        let rig = Fixtures.rig([alert])
        _ = await rig.sync.sync()
        _ = await rig.sync.setTrips(["dentist": 25 * 60])
        let leave = AlarmID.of(key: "dentist#leave")
        let expected = alert.startsAt.addingTimeInterval(-40 * 60)
        #expect(await rig.alarms.alarms[leave]?.fireAt == expected)
        // A new process: a fresh sync over the same files, with no trip given.
        let again = AlarmSync(
            credentials: rig.credentials, transport: rig.server, alarms: rig.alarms, documents: rig.documents,
            now: { Fixtures.now })
        _ = await again.sync()
        #expect(await rig.alarms.alarms[leave]?.fireAt == expected)
        // A trip Maps could not work out this time keeps the last one.
        #expect(await again.setTrips([:]) == nil)
    }
}
