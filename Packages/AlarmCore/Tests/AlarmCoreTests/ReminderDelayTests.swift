import Foundation
import Testing

@testable import AlarmCore

/// Delay on one of an event's reminders takes any number of minutes, as an
/// alarm's Delay does. It was a menu of 5 to 60 minutes until 2027-01-02.
@Suite struct ReminderDelayTests {
    let now = Date(timeIntervalSince1970: 1_798_800_000)
    func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    /// Rings 10 minutes before a meeting that runs from 30 to 90 minutes from now.
    func meeting(ends: Double? = 90, delayedTo: Date? = nil) -> PlannedAlert {
        PlannedAlert(
            key: "m", title: "Meeting", startsAt: at(30), alertAt: at(20), type: AlertType.alarm,
            endsAt: ends.map { at($0) },
            notifications: [EventNotification(key: "m#10", leadMinutes: 10, alertAt: at(20), delayedTo: delayedTo)])
    }

    @Test func aDelayCountsFromTheRingOrFromNowOnceItHasRung() {
        let note = meeting().notifications[0]
        #expect(note.delayed(by: 7, now: now) == at(27))
        #expect(note.delayed(by: 7, now: at(25)) == at(32))
        #expect(meeting(delayedTo: at(40)).notifications[0].delayed(by: 7, now: now) == at(47))
    }

    @Test func aDelayPastTheEventIsRefused() {
        let note = meeting().notifications[0]
        #expect(note.delayProblem(adding: 0, event: meeting(), now: now) == "Type at least 1 minute.")
        #expect(note.delayProblem(adding: 69, event: meeting(), now: now) == nil)
        #expect(
            note.delayProblem(adding: 70, event: meeting(), now: now) == "That is not before the event ends.")
        #expect(note.delayProblem(adding: 9, event: meeting(ends: nil), now: now) == nil)
        #expect(
            note.delayProblem(adding: 10, event: meeting(ends: nil), now: now) == "That is not before the event starts."
        )
    }

    /// abera.tech refuses a time more than 7 days from now.
    @Test func aDelayEndsSevenDaysFromNow() {
        let long = meeting(ends: 20 * 1440)
        let note = long.notifications[0]
        #expect(note.delayProblem(adding: 7 * 1440 - 20, event: long, now: now) == nil)
        #expect(note.delayProblem(adding: 7 * 1440 - 19, event: long, now: now) == "At most 7 days from now.")
    }

    @Test func aDelayedReminderGoesBackToItsOwnTimeWhileThatIsAhead() {
        #expect(!meeting().notifications[0].canReturnToPlan(now: now))
        #expect(!meeting(delayedTo: at(20)).notifications[0].canReturnToPlan(now: now))
        #expect(meeting(delayedTo: at(40)).notifications[0].canReturnToPlan(now: now))
        #expect(!meeting(delayedTo: at(40)).notifications[0].canReturnToPlan(now: at(21)))
        let leave = EventNotification(
            key: "m#leave", kind: .leaveBy, leadMinutes: nil, alertAt: at(5), delayedTo: at(9))
        #expect(!leave.canReturnToPlan(now: now))
    }

    /// A reminder delayed to 10 minutes after the start lost its alarm at
    /// the first sync once the event had started.
    @Test func aReminderDelayedPastTheStartStillRings() {
        let state = AlertsState(configured: true, alerts: [meeting(delayedTo: at(40))])
        for minute in [0.0, 31] {
            let held = Reconciler.desired(from: state, now: at(minute), acknowledgedHere: [])
            #expect(held.map(\.fireAt) == [at(40)], "\(minute) minutes on")
        }
        #expect(Reconciler.desired(from: state, now: at(41), acknowledgedHere: []).isEmpty)
    }
}
