import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// One alarm the phone should hold.
public struct DesiredAlarm: Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var key: String
    public var title: String
    public var location: String?
    public var fireAt: Date
    public var startsAt: Date
    /// Set for a routine: the alarm repeats on its days, or rings once at
    /// the next hour:minute, in whatever zone the phone is in. Nil for a
    /// calendar alert, which rings once at fireAt, and for one ring of a
    /// routine held ring by ring.
    public var routine: RoutineSchedule?
    /// The bundled sound's name, or "default".
    public var sound: String
    /// Snooze minutes for a calendar alarm. A routine carries its own.
    public var snoozeMinutes: Int?
    /// How the app set the alarm up in the alarm system, such as what its
    /// Stop button does. An alarm held with an older setup is scheduled again.
    public var setup: Int

    /// 1: routine alarms had no Stop acknowledgement (build 16 and before).
    /// 2: Stop on a routine alarm acknowledges its ring on abera.tech.
    public static let currentSetup = 2

    public init(
        id: UUID, key: String, title: String, location: String?, fireAt: Date, startsAt: Date,
        routine: RoutineSchedule? = nil, sound: String = "default", snoozeMinutes: Int? = nil,
        setup: Int = DesiredAlarm.currentSetup
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.location = location
        self.fireAt = fireAt
        self.startsAt = startsAt
        self.routine = routine
        self.sound = sound
        self.snoozeMinutes = snoozeMinutes
        self.setup = setup
    }

    enum CodingKeys: String, CodingKey {
        case id, key, title, location, fireAt, startsAt, routine, sound, snoozeMinutes, setup
    }

    /// A ledger from an older build has no sound. It reads as "default".
    /// It has no setup either, and reads as setup 1.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        key = try container.decode(String.self, forKey: .key)
        title = try container.decode(String.self, forKey: .title)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        fireAt = try container.decode(Date.self, forKey: .fireAt)
        startsAt = try container.decode(Date.self, forKey: .startsAt)
        routine = try container.decodeIfPresent(RoutineSchedule.self, forKey: .routine)
        sound = try container.decodeIfPresent(String.self, forKey: .sound) ?? "default"
        snoozeMinutes = try container.decodeIfPresent(Int.self, forKey: .snoozeMinutes)
        setup = try container.decodeIfPresent(Int.self, forKey: .setup) ?? 1
    }

    /// The same alarm to the alarm system. A routine's next fire time moves
    /// every day while its schedule stays the same, so it is compared by
    /// schedule and title.
    func sameAlarm(as other: DesiredAlarm) -> Bool {
        guard let routine else { return self == other }
        return routine == other.routine && title == other.title && key == other.key && sound == other.sound
            && setup == other.setup
    }

    public static let routinePrefix = "routine:"

    public var isRoutine: Bool { routine != nil }
}

/// What to change on the phone to match the server.
public struct AlarmChanges: Equatable, Sendable {
    public var cancel: [UUID]
    public var schedule: [DesiredAlarm]

    public var isEmpty: Bool { cancel.isEmpty && schedule.isEmpty }
}

/// The alarm id for an occurrence key. The same key gives the same id on
/// every sync and every install, so a sync can never schedule the same
/// occurrence twice under two ids.
public enum AlarmID {
    public static func of(key: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        // RFC 9562 version 8 (custom) and the RFC variant.
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }
}

/// Pure: the server's state and the phone's in, the changes out.
public enum Reconciler {
    /// The alarms the phone should hold at `now`. An alert rings on the phone
    /// when its type is alarm, it is not skipped, muted or acknowledged
    /// anywhere, nobody acknowledged it on this phone while offline, and its
    /// time is still ahead.
    /// `trips` holds the trip to an event in seconds, by its key, from Maps
    /// on this phone: it sets the time to leave and to get ready.
    public static func desired(
        from state: AlertsState, now: Date, acknowledgedHere: Set<String>, calendar: Calendar = .current,
        trips: [String: TimeInterval] = [:]
    ) -> [DesiredAlarm] {
        guard state.configured else { return [] }
        let sound = state.phone.sound
        return
            (alerts(from: state, now: now, acknowledgedHere: acknowledgedHere, trips: trips)
            .map { alarm in
                var alarm = alarm
                alarm.snoozeMinutes = state.phone.snoozeMinutes
                return alarm
            }
            + routines(from: state, now: now, acknowledgedHere: acknowledgedHere, calendar: calendar)
            + steps(from: state, now: now, acknowledgedHere: acknowledgedHere, calendar: calendar))
            .map { alarm in
                var alarm = alarm
                alarm.sound = sound
                return alarm
            }
    }

    /// How far ahead the phone holds an alarm's rings one by one, once one
    /// of them is marked Done or Skipped. AlarmKit cannot skip one ring of
    /// a repeating alarm, so those rings are held as one-time alarms. An
    /// alarm AlarmKit cannot repeat is always held this way: every N weeks,
    /// and every interval. Each routine holds at most 16 rings
    /// (`RoutineCycle.upcoming`), and every sync adds the ones that came
    /// into reach.
    public static let answeredAhead: TimeInterval = 7 * 86_400

    /// Every switched-on routine. The abera.tech mute does not touch them,
    /// as the Clock app's alarms are not touched by a notification mute.
    /// A routine with no ring ahead marked Done or Skipped is one repeating
    /// alarm. One with such a ring is a one-time alarm for each other ring
    /// of the next 7 days, until the answered ring has passed. A routine
    /// every N weeks or every interval is always one-time alarms: its next
    /// ring, and the rings of the next 7 days.
    static func routines(
        from state: AlertsState, now: Date, acknowledgedHere: Set<String> = [], calendar: Calendar
    ) -> [DesiredAlarm] {
        let marked = state.answeredByOutcome().rings
        let answered = marked.union(acknowledgedHere)
        let window = TimeInterval(state.stopAfterMinutes * 60)
        return state.routines
            .filter(\.enabled)
            .flatMap { routine -> [DesiredAlarm] in
                let ahead = RoutineCycle.upcoming(routine, now: now, ahead: answeredAhead, calendar: calendar)
                    .filter { $0.at > now }
                // A ring moved later is held one by one too. A Stop before
                // the delay does not answer the moved ring: it rings again.
                func isAnswered(_ cycle: RoutineCycle) -> Bool {
                    (routine.delays[cycle.stamp] == nil ? answered : marked).contains(cycle.key)
                }
                let moved = ahead.contains { routine.delays[$0.stamp] != nil }
                // AlarmKit cannot move one ring of a repeat: a routine with
                // a change for a day still to come is held ring by ring.
                let ringByRing =
                    !routine.schedule.fitsSystemRepeat
                    || routine.hasExceptions(from: now, calendar: calendar)
                guard ringByRing || moved || ahead.contains(where: isAnswered) else {
                    guard let next = routine.nextFire(after: now, calendar: calendar) else { return [] }
                    return [
                        DesiredAlarm(
                            id: routine.id, key: DesiredAlarm.routinePrefix + routine.id.uuidString.lowercased(),
                            title: routine.label, location: nil, fireAt: next, startsAt: next,
                            routine: routine.schedule)
                    ]
                }
                var held = ahead.filter { !isAnswered($0) }
                // Every ring in reach is marked: the one after them is held
                // however far off it is. Skipped on a Friday, Monday's weekly
                // ring left the phone with no alarm for the Monday after.
                if held.isEmpty, routine.repeats,
                    let next = RoutineCycle.coming(routine, in: state, now: now, calendar: calendar).open
                {
                    held = [next]
                }
                return held.map { cycle in
                    DesiredAlarm(
                        id: AlarmID.of(key: cycle.key), key: cycle.key, title: routine.label, location: nil,
                        fireAt: cycle.at, startsAt: cycle.at.addingTimeInterval(window),
                        snoozeMinutes: routine.snoozeMinutes)
                }
            }
            .sorted { ($0.fireAt, $0.key) < ($1.fireAt, $1.key) }
    }

    /// The next ring of a switched-on routine that is not marked Done or
    /// Skipped, for the clock beside it.
    public static func nextRing(of routine: Routine, in state: AlertsState, now: Date, calendar: Calendar) -> Date? {
        guard routine.enabled else { return nil }
        return RoutineCycle.coming(routine, in: state, now: now, calendar: calendar).open?.at
    }

    /// How far ahead the phone holds step alarms, so they ring offline.
    public static let stepsAhead: TimeInterval = 48 * 3600

    /// The step rings still to come in the cycle under way and the cycles
    /// of the next two days, each a one-time alarm. A step checked off for
    /// a cycle, or stopped anywhere, has no alarm in that cycle.
    static func steps(from state: AlertsState, now: Date, acknowledgedHere: Set<String>, calendar: Calendar)
        -> [DesiredAlarm]
    {
        let answered = answeredSteps(state, acknowledgedHere: acknowledgedHere)
        // A step of a ring moved later rings again unless checked off or skipped.
        let firm = Set(state.routineCompletions.map(\.stepKey)).union(state.answeredByOutcome().steps)
        let window = TimeInterval(state.stopAfterMinutes * 60)
        var seen = Set<UUID>()
        return state.routines
            .filter { $0.enabled && !$0.steps.isEmpty }
            .flatMap { routine in
                RoutineCycle.upcoming(routine, now: now, ahead: stepsAhead, calendar: calendar).flatMap { cycle in
                    cycle.steps.compactMap { ring -> DesiredAlarm? in
                        let done = routine.delays[cycle.stamp] == nil ? answered : firm
                        guard ring.at > now, !done.contains(ring.key) else { return nil }
                        let id = AlarmID.of(key: ring.key)
                        guard seen.insert(id).inserted else { return nil }
                        return DesiredAlarm(
                            id: id, key: ring.key, title: ring.step.sentLabel, location: nil, fireAt: ring.at,
                            startsAt: ring.at.addingTimeInterval(window), snoozeMinutes: routine.snoozeMinutes)
                    }
                }
            }
            .sorted { ($0.fireAt, $0.key) < ($1.fireAt, $1.key) }
    }

    /// The step rings that need no alarm: checked off, or stopped on abera.tech or here.
    static func answeredSteps(_ state: AlertsState, acknowledgedHere: Set<String>) -> Set<String> {
        Set(state.routineCompletions.map(\.stepKey))
            .union(state.routineRings.filter { $0.acknowledged && $0.stepId != nil }.map(\.key))
            .union(state.answeredByOutcome().steps)
            .union(acknowledgedHere)
    }

    /// One alarm per reminder of an event that rings until stopped: each
    /// reminder is its own alarm, under its own key, so Stop on one leaves
    /// the others set. An event from a server with one alert has one, under
    /// the event's key, as before. The time to leave rings too when the event
    /// asks for it, and an event in person rings its get-ready time. Neb asked
    /// on 2026-12-17.
    static func alerts(
        from state: AlertsState, now: Date, acknowledgedHere: Set<String>, trips: [String: TimeInterval] = [:]
    ) -> [DesiredAlarm] {
        var seen = Set<UUID>()
        var rings: [(alert: PlannedAlert, key: String, at: Date, kind: EventNotification.Kind)] = []
        for alert in state.alerts
        // Until the event ends: a reminder delayed past the start still rings.
        where alert.type != AlertType.none && !alert.skipped && !alert.muted && alert.isListed(at: now) {
            // An event acknowledged as a whole rings none of its notifications.
            if alert.acknowledged || acknowledgedHere.contains(alert.key) { continue }
            for note in alert.notifications(trip: trips[alert.key], settings: state.phone)
            where note.pending && !acknowledgedHere.contains(note.key) {
                // Get ready and the time to leave ring until stopped whatever the
                // event's reminders do: Neb asked for an alarm to get ready.
                guard alert.isAlarm || note.kind != .before else { continue }
                rings.append((alert, note.key, note.ringsAt, note.kind))
            }
        }
        return
            rings
            .filter { $0.at > now && !mutedAt($0.at, until: state.mutedUntil) }
            .sorted { ($0.at, $0.key) < ($1.at, $1.key) }
            .compactMap { ring in
                let id = AlarmID.of(key: ring.key)
                guard seen.insert(id).inserted else { return nil }
                let title: String
                switch ring.kind {
                case .leaveBy: title = "Leave for \(ring.alert.title)"
                case .getReady: title = "Get ready for \(ring.alert.title)"
                case .before: title = ring.alert.title
                }
                return DesiredAlarm(
                    id: id, key: ring.key, title: title,
                    location: ring.alert.location, fireAt: ring.at, startsAt: ring.alert.startsAt)
            }
    }

    /// The event alarms ringing or snoozed now that nothing has answered.
    /// Their time has passed, so `desired` leaves them out, but a ring ends
    /// only on Stop or when abera.tech says it was answered, skipped, muted,
    /// or deleted. A routine needs none of this: its alarm stays wanted for
    /// its next time.
    public static func stillRinging(
        _ state: AlertsState, ringing: Set<UUID>, ledger: [UUID: DesiredAlarm], acknowledgedHere: Set<String>
    ) -> [DesiredAlarm] {
        guard state.configured else { return [] }
        let open = Set(
            state.alerts
                .filter { alert in
                    alert.type != AlertType.none && !alert.skipped && !alert.muted && !alert.acknowledged
                        && !acknowledgedHere.contains(alert.key)
                }
                .flatMap { alert in
                    alert.notifications(trip: nil, settings: state.phone)
                        .filter { $0.pending && (alert.isAlarm || $0.kind != .before) }.map(\.key)
                }
                .filter { !acknowledgedHere.contains($0) })
        let answered = answeredSteps(state, acknowledgedHere: acknowledgedHere)
        let rings = state.answeredByOutcome().rings.union(acknowledgedHere)
        let routines = Set(state.routines.filter(\.enabled).map(\.id))
        return ringing.sorted { $0.uuidString < $1.uuidString }.compactMap { id in
            guard let held = ledger[id], !held.isRoutine else { return nil }
            if let step = RoutineCycle.parseStepKey(held.key) {
                // A step ringing or snoozed rings on until Stop, a check-off,
                // or a Stop elsewhere, or until its routine is switched off.
                return routines.contains(step.routineID) && !answered.contains(held.key) ? held : nil
            }
            if let ring = RoutineCycle.parseParentKey(held.key) {
                // One ring of an alarm held as a one-time alarm rings on the same way.
                let done =
                    rings.contains(held.key)
                    || state.routineRings.contains { $0.key == held.key && $0.acknowledged }
                return routines.contains(ring.routineID) && !done ? held : nil
            }
            return open.contains(held.key) ? held : nil
        }
    }

    /// What to cancel and schedule so the phone holds exactly `desired`.
    ///
    /// `ledger` is what this app scheduled and still believes is there.
    /// `system` is the ids the alarm system reports. An alarm in the ledger
    /// that the system no longer has already rang or was removed, and is
    /// scheduled again only if it is still wanted and still ahead. An alarm
    /// the system has that is not wanted is cancelled, whoever made it.
    public static func changes(desired: [DesiredAlarm], ledger: [UUID: DesiredAlarm], system: Set<UUID>) -> AlarmChanges
    {
        let wanted = Dictionary(desired.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cancel = Set(system.subtracting(wanted.keys))
        var schedule: [DesiredAlarm] = []

        for alarm in desired {
            let held = system.contains(alarm.id)
            if held, let known = ledger[alarm.id], known.sameAlarm(as: alarm) { continue }
            if held { cancel.insert(alarm.id) }
            schedule.append(alarm)
        }
        return AlarmChanges(cancel: cancel.sorted { $0.uuidString < $1.uuidString }, schedule: schedule)
    }

    private static func mutedAt(_ time: Date, until: Date?) -> Bool {
        guard let until else { return false }
        return time < until
    }
}
