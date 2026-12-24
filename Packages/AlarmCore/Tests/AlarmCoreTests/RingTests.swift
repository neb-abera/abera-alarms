import Foundation
import Testing

@testable import AlarmCore

/// Every kind of alarm is one `Ring`, built by one function in the app.
/// The kinds differ only by data: the same chosen sound gives the same
/// file everywhere. Until 2026-12-19 five places built AlarmKit alarms,
/// and the rest timer played the default whatever Neb chose.
@Suite struct RingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!

    func calendar(sound: String) -> DesiredAlarm {
        DesiredAlarm(
            id: id, key: "evt:1", title: "Dentist", location: nil, fireAt: now, startsAt: now, sound: sound,
            snoozeMinutes: 5)
    }

    func routine(sound: String, days: [Int] = [1, 2, 3, 4, 5]) -> DesiredAlarm {
        DesiredAlarm(
            id: id, key: DesiredAlarm.routinePrefix + id.uuidString.lowercased(), title: "Wake", location: nil,
            fireAt: now, startsAt: now,
            routine: RoutineSchedule(hour: 7, minute: 30, days: days, snoozeMinutes: 7), sound: sound)
    }

    /// A step, or one ring held ring by ring, delayed rings included.
    func held(sound: String) -> DesiredAlarm {
        DesiredAlarm(
            id: id, key: DesiredAlarm.routinePrefix + id.uuidString.lowercased() + ":2026-12-19T07:30", title: "Pills",
            location: nil, fireAt: now.addingTimeInterval(1800), startsAt: now, sound: sound, snoozeMinutes: 7)
    }

    func everyKind(sound: String) -> [Ring] {
        [
            .synced(calendar(sound: sound), title: "Dentist at 09:00"),
            .synced(routine(sound: sound), title: "Wake"),
            .synced(routine(sound: sound, days: []), title: "Wake"),
            .synced(held(sound: sound), title: "Pills"),
            .timer(id: id, seconds: 90, label: "Tea", sound: sound),
            .test(id: id, now: now, sound: sound),
            .rest(id: id, endsAt: now, sound: sound),
        ]
    }

    @Test(arguments: ["default", "chime", "beacon", "not-bundled"])
    func everyKindPlaysTheSameFileForTheSameChoice(sound: String) {
        let files = Set(everyKind(sound: sound).map(\.soundFile))
        #expect(files == [AlarmSound.file(sound)])
    }

    @Test func noKindPlaysAlarmKitsOwnDefault() {
        for ring in everyKind(sound: "default") {
            #expect(ring.soundFile == "siren.caf", "\(ring.key)")
        }
    }

    @Test func aCalendarAlertRingsOnceWithSnoozeAndAcknowledgesItsKey() {
        let ring = Ring.synced(calendar(sound: "default"), title: "Dentist at 09:00")
        #expect(ring.when == .at(now))
        #expect(ring.snoozeMinutes == 5)
        #expect(ring.stop == .acknowledge(key: "evt:1"))
        #expect(ring.title == "Dentist at 09:00")
        #expect(ring.countdownTitle == "Dentist at 09:00, snoozing")
    }

    @Test func aWeeklyRoutineIsAClockAlarmThatAcknowledgesTheRoutine() {
        let ring = Ring.synced(routine(sound: "default"), title: "ignored")
        #expect(ring.when == .clock(hour: 7, minute: 30, weekdays: [1, 2, 3, 4, 5]))
        #expect(ring.snoozeMinutes == 7)
        #expect(ring.stop == .acknowledgeRoutine(id: id))
        #expect(ring.title == "Wake")
    }

    @Test func aRoutineThatRingsOnceHasNoWeekdays() {
        let ring = Ring.synced(routine(sound: "default", days: []), title: "Wake")
        #expect(ring.when == .clock(hour: 7, minute: 30, weekdays: []))
    }

    /// A step, a delayed ring, and an alarm every few days take the
    /// calendar path: once at their time, with Snooze, acknowledged by key.
    @Test func aHeldRingRingsOnceAtItsTimeLikeACalendarAlert() {
        let ring = Ring.synced(held(sound: "default"), title: "Pills")
        #expect(ring.when == .at(now.addingTimeInterval(1800)))
        #expect(ring.snoozeMinutes == 7)
        #expect(ring.stop == .acknowledge(key: held(sound: "default").key))
    }

    @Test func aCalendarAlertWithNoSnoozeOfItsOwnSnoozesNineMinutes() {
        var alarm = calendar(sound: "default")
        alarm.snoozeMinutes = nil
        #expect(Ring.synced(alarm, title: "Dentist").snoozeMinutes == 9)
    }

    @Test func theTimerCountsDownUnderItsLabelWithNoSnooze() {
        let ring = Ring.timer(id: id, seconds: 90, label: "Tea", sound: "chime")
        #expect(ring.when == .after(seconds: 90))
        #expect(ring.snoozeMinutes == nil)
        #expect(ring.stop == .nothing)
        #expect(ring.countdownTitle == "Tea")
    }

    @Test func theTestAlarmRingsTenSecondsOn() {
        let ring = Ring.test(id: id, now: now, sound: "chime")
        #expect(ring.when == .at(now.addingTimeInterval(10)))
        #expect(ring.snoozeMinutes == nil)
        #expect(ring.countdownTitle == nil)
    }

    /// The rest plays his chosen sound. Until 2026-12-19 it played the
    /// default whatever he chose.
    @Test func theRestPlaysTheChosenSound() {
        #expect(Ring.rest(id: id, endsAt: now, sound: "beacon").soundFile == "beacon.caf")
    }
}
