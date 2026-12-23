import Foundation

/// Every alarm the phone rings, as data: a calendar alert, a routine alarm,
/// a step, a delayed or held ring, the timer, the test alarm, and the rest
/// timer. One function in the app, `Ringer.schedule`, turns a ring into an
/// AlarmKit alarm, so the kinds differ only by these fields.
///
/// On 2026-12-19 Neb asked for one design across the ring types, so they
/// cannot drift. Until then five places each built an AlarmKit alarm: the
/// rest timer had left his chosen sound for the default and taken its own
/// color. `scripts/check-one-ring-path.sh` fails when AlarmKit is called
/// anywhere else.
public struct Ring: Equatable, Sendable {
    /// When it rings.
    public enum When: Equatable, Sendable {
        /// Once, at this moment.
        case at(Date)
        /// At hour:minute in the phone's zone, on these ISO weekdays
        /// (Monday 1 to Sunday 7). No weekdays: once, at the next
        /// hour:minute.
        case clock(hour: Int, minute: Int, weekdays: [Int])
        /// When this many seconds have run, counting down on the Lock
        /// Screen.
        case after(seconds: Int)
    }

    /// What the Stop button tells abera.tech.
    public enum Stop: Equatable, Sendable {
        /// Nothing: the phone alone knows the ring.
        case nothing
        /// The calendar occurrence or held ring, by its key.
        case acknowledge(key: String)
        /// The routine ring at the time it is stopped.
        case acknowledgeRoutine(id: UUID)
    }

    public var id: UUID
    /// The calendar key, or "routine:" and the routine's id, or the kind:
    /// "timer", "test", "rest".
    public var key: String
    public var title: String
    public var when: When
    /// Snooze rings again after this many minutes. Nil: no Snooze button.
    public var snoozeMinutes: Int?
    public var stop: Stop
    /// The sound's name from the settings, or "default".
    public var sound: String

    public init(
        id: UUID, key: String, title: String, when: When, snoozeMinutes: Int?, stop: Stop, sound: String
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.when = when
        self.snoozeMinutes = snoozeMinutes
        self.stop = stop
        self.sound = sound
    }

    /// The bundled file it plays: never AlarmKit's own default
    /// (`AlarmSound`).
    public var soundFile: String { AlarmSound.file(sound) }

    /// The words on the Lock Screen while it snoozes or counts down.
    public var countdownTitle: String? {
        switch (when, snoozeMinutes) {
        case (.after, _): title
        case (_, .some): "\(title), snoozing"
        case (_, .none): nil
        }
    }

    // MARK: The kinds

    /// An alarm the sync wants on the phone: a calendar alert, a routine
    /// alarm, a step, or one ring of a routine held ring by ring, delayed
    /// rings included.
    public static func synced(_ alarm: DesiredAlarm, title: String) -> Ring {
        if let routine = alarm.routine, routine.fitsSystemRepeat {
            return Ring(
                id: alarm.id, key: alarm.key, title: alarm.title,
                when: .clock(
                    hour: routine.hour, minute: routine.minute, weekdays: routine.ringsOnce ? [] : routine.days),
                snoozeMinutes: routine.snoozeMinutes, stop: .acknowledgeRoutine(id: alarm.id), sound: alarm.sound)
        }
        return Ring(
            id: alarm.id, key: alarm.key, title: title, when: .at(alarm.fireAt),
            snoozeMinutes: alarm.snoozeMinutes ?? PhoneSettings().snoozeMinutes,
            stop: .acknowledge(key: alarm.key), sound: alarm.sound)
    }

    /// The timer on the Alarms and Timer tabs.
    public static func timer(id: UUID, seconds: Int, label: String, sound: String) -> Ring {
        Ring(
            id: id, key: "timer", title: label, when: .after(seconds: seconds), snoozeMinutes: nil, stop: .nothing,
            sound: sound)
    }

    /// The test alarm, 10 seconds from `now`.
    public static func test(id: UUID, now: Date, sound: String) -> Ring {
        Ring(
            id: id, key: "test", title: "Test alarm", when: .at(now.addingTimeInterval(10)), snoozeMinutes: nil,
            stop: .nothing, sound: sound)
    }

    /// The workout's rest, over at `endsAt`.
    public static func rest(id: UUID, endsAt: Date, sound: String) -> Ring {
        Ring(
            id: id, key: "rest", title: "Rest over", when: .at(endsAt), snoozeMinutes: nil, stop: .nothing,
            sound: sound)
    }
}
