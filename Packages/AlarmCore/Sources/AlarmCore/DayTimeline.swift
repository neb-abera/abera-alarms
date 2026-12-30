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
        days(
            state: state, from: day, count: 1, now: now, calendar: calendar, travel: travel,
            bufferMinutes: bufferMinutes)[0]
    }

    /// The plans of `count` days from `first`. Each ring is worked out once
    /// for the whole span and put on its day. Planned a day at a time, a ring
    /// was worked out up to 4 times, since each day looks 2 days back and 1
    /// ahead (2026-12-29).
    public static func days(
        state: AlertsState, from first: CivilDate, count: Int, now: Date, calendar: Calendar,
        travel: [String: TravelEstimate] = [:], bufferMinutes: Int = defaultBufferMinutes
    ) -> [DayPlan] {
        let days = (0..<count).compactMap { first.adding(days: $0) }
        guard let last = days.last else { return [] }
        let starts = days.map { bounds(of: $0, calendar: calendar).start }
        let end = bounds(of: last, calendar: calendar).end
        /// The place in `days` of the day `date` falls on.
        func slot(_ date: Date) -> Int? { date < end ? starts.lastIndex { $0 <= date } : nil }

        let answered = Answered(state)
        var items = [[DayItem]](repeating: [], count: days.count)
        for routine in state.routines where routine.enabled {
            for entry in entries(routine, from: starts[0], through: end, calendar: calendar) {
                switch entry {
                case .off(let exception, let date):
                    guard let index = days.firstIndex(of: date) else { continue }
                    items[index].append(
                        DayItem(
                            id: "off-\(routine.id.uuidString.lowercased())-\(date.iso)", at: starts[index],
                            kind: .off(routine, exception, day: date), conflicts: [], sounds: false))
                case .rings(let cycle, let normal):
                    if let index = slot(cycle.at) {
                        let key = cycle.key
                        items[index].append(
                            DayItem(
                                id: key, at: cycle.at, kind: .ring(routine, cycle, normal: normal), conflicts: [],
                                sounds: answered.sounds(ring: key)))
                        for step in cycle.resting(of: routine) {
                            items[index].append(
                                DayItem(
                                    id: key + ":resting:" + step.id.uuidString.lowercased(), at: cycle.at,
                                    kind: .resting(routine, cycle, step), conflicts: [], sounds: false))
                        }
                    }
                    // A night routine's steps can fall on the day after its ring.
                    for step in cycle.steps {
                        guard let index = slot(step.at) else { continue }
                        items[index].append(
                            DayItem(
                                id: step.key, at: step.at, kind: .step(routine, cycle, step), conflicts: [],
                                sounds: answered.sounds(step: step.key)))
                    }
                }
            }
        }

        var events = [[PlannedAlert]](repeating: [], count: days.count)
        for event in state.alerts where !event.skipped {
            let allDay = isAllDay(event, calendar: calendar)
            if let index = slot(event.startsAt) {
                events[index].append(event)
                items[index].append(
                    DayItem(
                        id: "event-" + event.key, at: allDay ? starts[index] : event.startsAt,
                        kind: .event(event, allDay: allDay), conflicts: [], sounds: event.isAlarm))
            }
            // Each reminder of an event, on the day it rings: a reminder a day
            // ahead sits on the day before its event.
            // An event in person gets ready and leaves: the trip from Maps, the
            // arrival buffer, and the get-ready lead, as Neb set on 2026-12-17.
            guard !allDay else { continue }
            let trip = travel[event.key]
            for note in event.notifications(trip: trip?.seconds, settings: state.phone) {
                guard let index = slot(note.ringsAt) else { continue }
                if note.kind == .leaveBy {
                    let leave = LeaveBy(event: event, at: note.ringsAt, travel: trip, note: note)
                    items[index].append(
                        DayItem(
                            id: "leave-" + event.key, at: note.ringsAt, kind: .leaveBy(leave), conflicts: [],
                            sounds: note.pending))
                } else {
                    items[index].append(
                        DayItem(
                            id: "note-" + note.key, at: note.ringsAt, kind: .notification(event, note), conflicts: [],
                            sounds: note.pending))
                }
            }
        }

        return days.indices.map { index in
            let first = firstPlace(events[index], calendar: calendar)
            markMeetings(events[index].filter { isMeeting($0, calendar: calendar) }, in: &items[index])
            if let first {
                let trip = travel[first.key]
                let leave = LeaveBy(
                    event: first, at: first.leaveAt(trip: trip?.seconds, settings: state.phone), travel: trip, note: nil
                )
                // Its time to leave is listed, silent, when it does not ring its own.
                if !first.leaveBy || first.type == AlertType.none, trip != nil, slot(leave.at) == index {
                    items[index].append(
                        DayItem(
                            id: "leave-" + first.key, at: leave.at, kind: .leaveBy(leave), conflicts: [], sounds: false)
                    )
                }
                // Flagged only once Maps knows the trip.
                if trip != nil {
                    markLate(for: leave, bufferMinutes: bufferMinutes, answered: answered, in: &items[index])
                }
            }
            items[index].sort { lhs, rhs in
                if lhs.at != rhs.at { return lhs.at < rhs.at }
                if order(lhs.kind) != order(rhs.kind) { return order(lhs.kind) < order(rhs.kind) }
                return lhs.id < rhs.id
            }
            return DayPlan(day: days[index], items: items[index], firstPlace: first)
        }
    }

    /// The rings and steps that will not sound: marked, checked off, or stopped.
    private struct Answered {
        let outcomes: (rings: Set<String>, steps: Set<String>)
        let completed: Set<String>
        let stopped: Set<String>

        init(_ state: AlertsState) {
            outcomes = state.answeredByOutcome()
            completed = Set(state.routineCompletions.map(\.stepKey))
            stopped = Set(state.routineRings.filter(\.acknowledged).map(\.key))
        }

        func sounds(ring key: String) -> Bool { !outcomes.rings.contains(key) && !stopped.contains(key) }
        func sounds(step key: String) -> Bool { isOpen(step: key) && !stopped.contains(key) }
        /// Still to do. A step whose alarm was stopped is.
        func isOpen(step key: String) -> Bool { !completed.contains(key) && !outcomes.steps.contains(key) }
    }

    /// Flags each ring inside a timed event, and the event with how many.
    private static func markMeetings(_ meetings: [PlannedAlert], in items: inout [DayItem]) {
        guard !meetings.isEmpty else { return }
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
    }

    /// Flags each routine that ends too late to leave for the day's first
    /// event with a place.
    private static func markLate(
        for leave: LeaveBy, bufferMinutes: Int, answered: Answered, in items: inout [DayItem]
    ) {
        let deadline = leave.at.addingTimeInterval(-TimeInterval(bufferMinutes * 60))
        for index in items.indices {
            guard case .ring(_, let cycle, _) = items[index].kind, cycle.at < leave.event.startsAt else { continue }
            // The last ring of the routine that will sound: a ring marked
            // Done still has its steps, a skipped one has none.
            let stepTimes = cycle.steps.filter { answered.isOpen(step: $0.key) }.map(\.at)
            guard let last = (stepTimes + (items[index].sounds ? [cycle.at] : [])).max(), last > deadline
            else { continue }
            let over = Int((last.timeIntervalSince(deadline) / 60).rounded(.up))
            items[index].conflicts.append(.lateForLeave(leaveBy: leave.at, overrunMinutes: over))
        }
    }

    /// A routine's cycles, and its dates an exception turns off.
    enum Entry: Equatable {
        case rings(RoutineCycle, normal: Date?)
        case off(RoutineException, CivilDate)
    }

    /// Every planned ring that can reach the span from `from` to `through`,
    /// made into a cycle or an off date. It starts before `from`, since a
    /// night routine's steps run past midnight and a delay can move a ring
    /// into a later day.
    static func entries(_ routine: Routine, from: Date, through: Date, calendar: Calendar) -> [Entry] {
        let schedule = routine.schedule
        if !routine.repeats {
            let cycle = RoutineCycle.around(routine, now: from, calendar: calendar)
            return [cycle.current, cycle.next].compactMap { $0 }.map { .rings($0, normal: nil) }
        }
        var entries: [Entry] = []
        var seen = Set<String>()
        var planned: [Date] = []
        // The longest a ring's steps and its delay can carry it. Each step
        // counts from the one before, so the steps' minutes add up. A change
        // can give a step other minutes, so those count too.
        let reach = TimeInterval(
            60
                * (routine.steps.map(\.offsetMinutes).reduce(0, +)
                    + routine.exceptions.compactMap(\.offsetMinutes).reduce(0, +)
                    + max(routine.delays.values.max() ?? 0, 0)))
        // A change moves a ring within its own date, so a ring on a weekday
        // looks a day further back and one ahead. One every few minutes is
        // never moved, and walks 2 hours more than its reach.
        let interval = routine.repeatMode == .interval
        let back = reach + (interval ? 2 * 3600 : 2 * 86_400)
        let ahead: TimeInterval = interval ? 0 : 86_400
        var probe = schedule.nextFire(after: from.addingTimeInterval(-back), calendar: calendar)
        while let ring = probe, ring < through.addingTimeInterval(ahead) {
            planned.append(ring)
            probe = schedule.nextFire(after: ring, calendar: calendar)
        }
        planned += schedule.addedRings(
            routine.exceptions, from: from.addingTimeInterval(-back), through: through, calendar: calendar)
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
