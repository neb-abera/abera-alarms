import Foundation

/// How long the trip to an event takes, and from where.
public struct TravelEstimate: Equatable, Hashable, Sendable {
    public enum Origin: String, Equatable, Hashable, Sendable { case here, home }

    public var seconds: TimeInterval
    public var origin: Origin

    public init(seconds: TimeInterval, origin: Origin) {
        self.seconds = seconds
        self.origin = origin
    }

    /// "40 min" or "1 h 5 min".
    public var text: String {
        let minutes = Int((seconds / 60).rounded(.up))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }
}

/// What a day's first event with a place needs: when to leave for it.
public struct LeaveBy: Equatable, Hashable, Sendable {
    public var event: PlannedAlert
    public var at: Date
    /// Nil until Maps has worked out the trip: the time is then the start
    /// less the arrival buffer alone.
    public var travel: TravelEstimate?
    /// The notification under the event's leave key: Done, Skip, a Delay.
    public var note: EventNotification?
}

/// Why a row on the day needs a look.
public enum DayConflict: Equatable, Hashable, Sendable {
    /// A ring or a step sounds while an event is on.
    case ringsDuring(event: PlannedAlert)
    /// An event has rings or steps sounding inside it.
    case ringsInside(count: Int)
    /// The routine's last step ends after the time to leave, less the buffer.
    case lateForLeave(leaveBy: Date, overrunMinutes: Int)
}

/// One row of the day, in time order.
public struct DayItem: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The routine's own ring of a cycle. `normal` is the time the
        /// schedule plans when an exception moved it.
        case ring(Routine, RoutineCycle, normal: Date?)
        case step(Routine, RoutineCycle, RoutineCycle.StepRing)
        /// A step that sits this ring out, shown at its ring's time.
        case resting(Routine, RoutineCycle, RoutineStep)
        /// A date an exception turns the routine off.
        case off(Routine, RoutineException, day: CivilDate)
        case event(PlannedAlert, allDay: Bool)
        /// One reminder of an event, at the time it rings.
        case notification(PlannedAlert, EventNotification)
        case leaveBy(LeaveBy)
    }

    public var id: String
    public var at: Date
    public var kind: Kind
    public var conflicts: [DayConflict]
    /// False for a ring or step that will not sound: marked Done or Skipped,
    /// checked off, stopped, or resting.
    public var sounds: Bool
}

/// One day of the timeline.
public struct DayPlan: Equatable, Sendable {
    public var day: CivilDate
    public var items: [DayItem]
    /// The day's first timed event with a place, when it has one.
    public var firstPlace: PlannedAlert?

    /// The events whose trip Maps should work out: the first with a place,
    /// and every other one that rings its time to leave.
    public var places: [PlannedAlert] {
        var places = firstPlace.map { [$0] } ?? []
        for item in items {
            if case .event(let event, _) = item.kind, event.leaveBy, event.effectiveMode == .inPerson,
                event.key != firstPlace?.key, !(event.location ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            {
                places.append(event)
            }
        }
        return places
    }
}

/// The day view: routine rings, their steps, and calendar events on one
/// timeline per day, with what clashes. Pure, so it is tested without a
/// phone. Neb asked for this on 2026-12-15: wake up in time for the morning
/// routine and the trip to the first event, and no alarm in a meeting.
public enum DayTimeline {
    /// The buffer before leaving, when none is set: the routine should end
    /// this long before it is time to go.
    public static let defaultBufferMinutes = 10

    /// The plans of `count` days from `first`.
    public static func days(
        state: AlertsState, from first: CivilDate, count: Int, now: Date, calendar: Calendar,
        travel: [String: TravelEstimate] = [:], bufferMinutes: Int = defaultBufferMinutes
    ) -> [DayPlan] {
        (0..<count).compactMap { first.adding(days: $0) }.map {
            plan(state: state, day: $0, now: now, calendar: calendar, travel: travel, bufferMinutes: bufferMinutes)
        }
    }

    /// Midnight to midnight of `day` in the calendar's zone.
    public static func bounds(of day: CivilDate, calendar: Calendar) -> (start: Date, end: Date) {
        let start = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        let next = day.adding(days: 1) ?? day
        let end = calendar.date(from: DateComponents(year: next.year, month: next.month, day: next.day))!
        return (start, end)
    }

    /// The day's rows. `travel` holds the trip to an event by its key.
    public static func plan(
        state: AlertsState, day: CivilDate, now: Date, calendar: Calendar,
        travel: [String: TravelEstimate] = [:], bufferMinutes: Int = defaultBufferMinutes
    ) -> DayPlan {
        let (start, end) = bounds(of: day, calendar: calendar)
        func inDay(_ date: Date) -> Bool { date >= start && date < end }

        let outcomes = state.answeredByOutcome()
        let completed = Set(state.routineCompletions.map(\.stepKey))
        let stopped = Set(state.routineRings.filter(\.acknowledged).map(\.key))

        var items: [DayItem] = []
        var cycles: [(Routine, RoutineCycle)] = []
        for routine in state.routines where routine.enabled {
            for entry in entries(routine, from: start, through: end, calendar: calendar) {
                switch entry {
                case .off(let exception, let date):
                    if date == day {
                        items.append(
                            DayItem(
                                id: "off-\(routine.id.uuidString.lowercased())-\(date.iso)", at: start,
                                kind: .off(routine, exception, day: date), conflicts: [], sounds: false))
                    }
                case .rings(let cycle, let normal):
                    cycles.append((routine, cycle))
                    if inDay(cycle.at) {
                        let sounds = !outcomes.rings.contains(cycle.key) && !stopped.contains(cycle.key)
                        items.append(
                            DayItem(
                                id: cycle.key, at: cycle.at, kind: .ring(routine, cycle, normal: normal), conflicts: [],
                                sounds: sounds))
                        for step in cycle.resting(of: routine) {
                            items.append(
                                DayItem(
                                    id: cycle.key + ":resting:" + step.id.uuidString.lowercased(), at: cycle.at,
                                    kind: .resting(routine, cycle, step), conflicts: [], sounds: false))
                        }
                    }
                    for step in cycle.steps where inDay(step.at) {
                        let sounds =
                            !completed.contains(step.key) && !outcomes.steps.contains(step.key)
                            && !stopped.contains(step.key)
                        items.append(
                            DayItem(
                                id: step.key, at: step.at, kind: .step(routine, cycle, step), conflicts: [],
                                sounds: sounds))
                    }
                }
            }
        }

        let events = state.alerts.filter { !$0.skipped && inDay($0.startsAt) }
        for event in events {
            let allDay = isAllDay(event, calendar: calendar)
            items.append(
                DayItem(
                    id: "event-" + event.key, at: allDay ? start : event.startsAt, kind: .event(event, allDay: allDay),
                    conflicts: [], sounds: event.isAlarm))
        }

        // Each reminder of an event, on the day it rings: a reminder a day
        // ahead sits on the day before its event.
        // An event in person gets ready and leaves: the trip from Maps, the
        // arrival buffer, and the get-ready lead, as Neb set on 2026-12-17.
        for event in state.alerts where !event.skipped && !isAllDay(event, calendar: calendar) {
            let trip = travel[event.key]
            for note in event.notifications(trip: trip?.seconds, settings: state.phone) where inDay(note.ringsAt) {
                if note.kind == .leaveBy {
                    let leave = LeaveBy(event: event, at: note.ringsAt, travel: trip, note: note)
                    items.append(
                        DayItem(
                            id: "leave-" + event.key, at: note.ringsAt, kind: .leaveBy(leave), conflicts: [],
                            sounds: note.pending))
                } else {
                    items.append(
                        DayItem(
                            id: "note-" + note.key, at: note.ringsAt, kind: .notification(event, note), conflicts: [],
                            sounds: note.pending))
                }
            }
        }

        // Rings inside a timed event.
        let meetings = events.filter { isMeeting($0, calendar: calendar) }
        var inside: [String: Int] = [:]
        for index in items.indices {
            guard items[index].sounds, isRingOrStep(items[index].kind),
                let meeting = meetings.first(where: { $0.startsAt <= items[index].at && items[index].at < $0.endsAt! })
            else { continue }
            items[index].conflicts.append(.ringsDuring(event: meeting))
            inside[meeting.key, default: 0] += 1
        }
        for index in items.indices {
            if case .event(let event, _) = items[index].kind, let count = inside[event.key] {
                items[index].conflicts.append(.ringsInside(count: count))
            }
        }

        // The first event with a place: a routine that ends too late to leave
        // for it is flagged. Its time to leave is listed, silent, when it does
        // not ring its own.
        let first = firstPlace(events, calendar: calendar)
        if let first {
            let trip = travel[first.key]
            let at = first.leaveAt(trip: trip?.seconds, settings: state.phone)
            let leave = LeaveBy(event: first, at: at, travel: trip, note: nil)
            if !first.leaveBy || first.type == AlertType.none, trip != nil, inDay(at) {
                items.append(
                    DayItem(id: "leave-" + first.key, at: at, kind: .leaveBy(leave), conflicts: [], sounds: false))
            }
            let deadline = leave.at.addingTimeInterval(-TimeInterval(bufferMinutes * 60))
            // Flagged only once Maps knows the trip.
            for (_, cycle) in cycles where trip != nil && cycle.at >= start && cycle.at < first.startsAt {
                // The last ring of the routine that will sound: a ring marked
                // Done still has its steps, a skipped one has none.
                let ringSounds = !outcomes.rings.contains(cycle.key) && !stopped.contains(cycle.key)
                let stepTimes = cycle.steps
                    .filter { !completed.contains($0.key) && !outcomes.steps.contains($0.key) }
                    .map(\.at)
                guard let last = (stepTimes + (ringSounds ? [cycle.at] : [])).max(), last > deadline,
                    let index = items.firstIndex(where: { $0.id == cycle.key })
                else { continue }
                let over = Int((last.timeIntervalSince(deadline) / 60).rounded(.up))
                items[index].conflicts.append(.lateForLeave(leaveBy: leave.at, overrunMinutes: over))
            }
        }

        items.sort { lhs, rhs in
            if lhs.at != rhs.at { return lhs.at < rhs.at }
            if order(lhs.kind) != order(rhs.kind) { return order(lhs.kind) < order(rhs.kind) }
            return lhs.id < rhs.id
        }
        return DayPlan(day: day, items: items, firstPlace: first)
    }

    /// A routine's cycles, and its dates an exception turns off.
    enum Entry: Equatable {
        case rings(RoutineCycle, normal: Date?)
        case off(RoutineException, CivilDate)
    }

    /// Every planned ring from a day before `from` to `through`, made into
    /// a cycle or an off date. A day before, since a night routine's steps
    /// run past midnight and a delay can move a ring into the next day.
    static func entries(_ routine: Routine, from: Date, through: Date, calendar: Calendar) -> [Entry] {
        let schedule = routine.schedule
        if !routine.repeats {
            let cycle = RoutineCycle.around(routine, now: from, calendar: calendar)
            return [cycle.current, cycle.next].compactMap { $0 }.map { .rings($0, normal: nil) }
        }
        var entries: [Entry] = []
        var seen = Set<String>()
        var planned: [Date] = []
        // How far before the day a ring can start and still reach into it.
        // A ring on a weekday reaches back 2 days and ahead 1. One that
        // repeats every few minutes walks only the rings whose steps or delay
        // can reach the day, plus 2 hours: from 2 days back, the first 2,000
        // rings of one every minute all fell before the day, and the Agenda
        // showed no ring of it on any day (2026-12-21).
        var back: TimeInterval = 2 * 86_400
        var ahead: TimeInterval = 86_400
        if routine.repeatMode == .interval {
            let steps = routine.steps.map(\.offsetMinutes) + routine.exceptions.compactMap(\.offsetMinutes)
            let reach = (steps.max() ?? 0) + max(routine.delays.values.max() ?? 0, 0) + 120
            back = min(back, TimeInterval(reach * 60))
            ahead = 0
        }
        var probe = schedule.nextFire(after: from.addingTimeInterval(-back), calendar: calendar)
        while let ring = probe, ring < through.addingTimeInterval(ahead), planned.count < 5000 {
            planned.append(ring)
            probe = schedule.nextFire(after: ring, calendar: calendar)
        }
        planned += schedule.addedRings(
            routine.exceptions, from: from.addingTimeInterval(-2 * 86_400), through: through, calendar: calendar)
        for planned in planned.sorted() {
            let stamp = schedule.stamp(of: planned, calendar: calendar)
            guard seen.insert(stamp).inserted else { continue }
            if let cycle = RoutineCycle.ringing(routine, at: planned, calendar: calendar) {
                let moved =
                    routine.exception(
                        on: CivilDate(iso: String(stamp.prefix(10))) ?? CivilDate(planned, in: calendar.timeZone))
                    != nil
                entries.append(.rings(cycle, normal: moved ? planned : nil))
            } else if let day = CivilDate(iso: String(stamp.prefix(10))), let exception = routine.exception(on: day) {
                entries.append(.off(exception, day))
            }
        }
        return entries
    }

    static func isRingOrStep(_ kind: DayItem.Kind) -> Bool {
        switch kind {
        case .ring, .step: true
        default: false
        }
    }

    static func order(_ kind: DayItem.Kind) -> Int {
        switch kind {
        case .off: 0
        case .leaveBy: 1
        case .notification: 2
        case .event: 3
        case .ring: 4
        case .step: 5
        case .resting: 6
        }
    }

    /// An event that takes the whole day: from local midnight for whole days.
    /// The feed sends no all-day flag.
    public static func isAllDay(_ event: PlannedAlert, calendar: Calendar) -> Bool {
        if event.allDay { return true }
        guard let end = event.endsAt, calendar.startOfDay(for: event.startsAt) == event.startsAt else { return false }
        let hours = end.timeIntervalSince(event.startsAt) / 3600
        return hours >= 23 && calendar.startOfDay(for: end) == end
    }

    /// A timed event with an end: a meeting no alarm should ring in.
    public static func isMeeting(_ event: PlannedAlert, calendar: Calendar) -> Bool {
        guard let end = event.endsAt, end > event.startsAt else { return false }
        return !isAllDay(event, calendar: calendar)
    }

    /// The earliest timed event that has a place.
    public static func firstPlace(_ events: [PlannedAlert], calendar: Calendar) -> PlannedAlert? {
        events
            .filter {
                !isAllDay($0, calendar: calendar) && !($0.location ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                    && $0.effectiveMode == .inPerson
            }
            .min { ($0.startsAt, $0.key) < ($1.startsAt, $1.key) }
    }

    /// The minutes a delay needs for a ring at `at` to sound after `meeting`
    /// ends, held to what abera.tech takes. The cycle's delay so far counts.
    public static func delayToClear(_ at: Date, meeting: PlannedAlert, delayedAlready: Int = 0) -> Int {
        let end = meeting.endsAt ?? meeting.startsAt
        let extra = Int((end.timeIntervalSince(at) / 60).rounded(.up))
        return min(max(1, delayedAlready + extra), RoutineDelay.minutes.upperBound)
    }

    /// The fewest minutes that move every ring in `times` (a cycle's ring and
    /// its steps that sound) out of `meeting`. A delay moves the whole cycle,
    /// so clearing one step must not push the ring into the meeting. The
    /// cycle's delay so far counts, and the total is held to what abera.tech takes.
    public static func delayToClear(_ times: [Date], meeting: PlannedAlert, delayedAlready: Int = 0) -> Int {
        let start = meeting.startsAt
        let end = meeting.endsAt ?? meeting.startsAt
        let candidates = Set(times.filter { $0 < end }.map { Int((end.timeIntervalSince($0) / 60).rounded(.up)) })
            .filter { $0 > 0 }.sorted()
        let extra =
            candidates.first { minutes in
                times.allSatisfy { time in
                    let moved = time.addingTimeInterval(TimeInterval(minutes * 60))
                    return !(moved >= start && moved < end)
                }
            } ?? candidates.last ?? 1
        return min(max(1, delayedAlready + extra), RoutineDelay.minutes.upperBound)
    }

    /// An exception for the cycle's date that moves the ring `overrunMinutes`
    /// earlier, to a whole 5 minutes, and never before the date's midnight.
    public static func earlier(_ routine: Routine, _ cycle: RoutineCycle, by overrunMinutes: Int, calendar: Calendar)
        -> RoutineException
    {
        let parts = calendar.dateComponents([.hour, .minute], from: cycle.at)
        let now = (parts.hour ?? routine.hour) * 60 + (parts.minute ?? routine.minute)
        var moved = now - overrunMinutes
        moved = max(0, moved - ((moved % 5) + 5) % 5)
        let day = String(cycle.stamp.prefix(10))
        let existing = CivilDate(iso: day).flatMap { routine.exception(on: $0) }
        return RoutineException(
            id: existing?.from == day && existing?.to == day ? existing!.id : UUID(), from: day, to: day,
            hour: moved / 60, minute: moved % 60)
    }
}
