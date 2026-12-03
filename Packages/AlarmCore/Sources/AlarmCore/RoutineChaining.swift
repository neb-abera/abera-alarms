import Foundation

/// Moving alarms under one another and back out. An alarm moved under
/// another becomes one of its steps, at the time it rang on its own. A step
/// separated becomes an alarm of its own, at the time it rang as a step.
/// The other steps keep their times either way.
public enum RoutineChaining {
    public enum Refusal: Error, Equatable, Sendable {
        /// The chain would hold more than 20 steps.
        case tooManySteps
        /// A step would ring more than 24 hours after the alarm.
        case tooLate
        /// An alarm cannot be moved under itself.
        case sameAlarm
        /// One of the two repeats by interval, so it has no time of day to keep.
        case interval
        /// The step to ring after is not one of the alarm's.
        case noSuchStep

        public var message: String {
            switch self {
            case .interval: RoutineChaining.intervalReason
            case .tooManySteps: "An alarm holds at most \(RoutineStep.maxSteps) steps."
            case .tooLate: "Every step must ring within 24 hours of its alarm."
            case .sameAlarm: "An alarm cannot be moved under itself."
            case .noSuchStep: "That step is no longer part of the alarm."
            }
        }
    }

    /// Why an alarm that repeats by interval is not moved under another,
    /// takes none under it, and gives none of its steps back as an alarm.
    public static let intervalReason = "Only an alarm set by days of the week can become a step or take one."

    /// True when the alarm can become a step of another, take another as a
    /// step, or give a step back as an alarm: it repeats on weekdays or
    /// rings once. An interval rings at no fixed time of day.
    public static func canChain(_ routine: Routine) -> Bool { routine.repeatMode == .weekdays }

    /// The steps with one more, at `delta` minutes after the alarm. It goes
    /// before the first step that rings later, and that step's offset
    /// shrinks so its own time stays.
    public static func insert(_ step: RoutineStep, atDelta delta: Int, into steps: [RoutineStep]) -> [RoutineStep] {
        var steps = steps
        let times = RoutineStep.cumulativeMinutes(steps)
        let index = times.firstIndex { $0 > delta } ?? steps.count
        let before = index == 0 ? 0 : times[index - 1]
        var added = step
        added.offsetMinutes = delta - before
        if index < steps.count { steps[index].offsetMinutes = times[index] - delta }
        steps.insert(added, at: index)
        return steps
    }

    /// The steps with one taken out. The step after it keeps its time.
    public static func remove(_ id: UUID, from steps: [RoutineStep]) -> [RoutineStep] {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return steps }
        var steps = steps
        let removed = steps.remove(at: index)
        if index < steps.count { steps[index].offsetMinutes += removed.offsetMinutes }
        return steps
    }

    /// Minutes from `parent`'s ring to the next time `hour:minute` comes, 0 to 1439.
    static func delta(from parent: (hour: Int, minute: Int), to hour: Int, _ minute: Int) -> Int {
        ((hour * 60 + minute) - (parent.hour * 60 + parent.minute) + 1440) % 1440
    }

    /// Where an alarm moved under another rings as a step.
    public enum Placement: Equatable, Sendable {
        /// At the time it rang on its own.
        case ownTime
        /// `minutes` after the alarm's own ring (`anchor` nil), or after
        /// the step of it that `anchor` names.
        case after(anchor: UUID?, minutes: Int)
    }

    /// Why an alarm has no time of its own to keep under another.
    public static let noOwnTimeReason =
        "One of the two repeats by interval, so it rings a set time after the other."

    /// Minutes from `parent`'s ring to `child`'s own time, or nil when one
    /// of them repeats by interval and has no time of day to keep.
    public static func ownTimeMinutes(of child: Routine, under parent: Routine) -> Int? {
        guard canChain(child), canChain(parent) else { return nil }
        return delta(from: (parent.hour, parent.minute), to: child.hour, child.minute)
    }

    /// `parent`'s draft with `child` as a step at the time `child` rings,
    /// and `child`'s own steps after it at their times. The step rings on
    /// the parent's days. The caller deletes `child`.
    public static func subordinate(_ child: Routine, under parent: Routine) -> Result<RoutineDraft, Refusal> {
        subordinate(child, under: parent, .ownTime)
    }

    /// The same with the step where `placement` puts it. A set time after
    /// the alarm or one of its steps needs no time of day, so an alarm that
    /// repeats by interval can go under another, or take one, that way. The
    /// other steps keep their times.
    public static func subordinate(_ child: Routine, under parent: Routine, _ placement: Placement)
        -> Result<RoutineDraft, Refusal>
    {
        guard child.id != parent.id else { return .failure(.sameAlarm) }
        let start: Int
        switch placement {
        case .ownTime:
            guard let own = ownTimeMinutes(of: child, under: parent) else { return .failure(.interval) }
            start = own
        case .after(let anchor, let minutes):
            var base = 0
            if let anchor {
                guard let index = parent.steps.firstIndex(where: { $0.id == anchor }) else {
                    return .failure(.noSuchStep)
                }
                base = RoutineStep.cumulativeMinutes(parent.steps)[index]
            }
            guard (0...RoutineStep.maxOffsetMinutes).contains(minutes),
                base + minutes <= RoutineStep.maxOffsetMinutes
            else { return .failure(.tooLate) }
            start = base + minutes
        }
        var first = RoutineStep(id: child.id, label: child.label, offsetMinutes: 0)
        // An alarm every N days stays every N days as a step.
        if child.repeatMode == .interval, child.unit == .days, (2...RoutineStep.maxEveryDays).contains(child.every),
            let from = child.schedule.start
        {
            first.everyDays = child.every
            first.startsOn = from.iso
        }
        var steps = insert(first, atDelta: start, into: parent.steps)
        for (step, minutes) in zip(child.steps, RoutineStep.cumulativeMinutes(child.steps)) {
            guard start + minutes <= RoutineStep.maxOffsetMinutes else { return .failure(.tooLate) }
            steps = insert(step, atDelta: start + minutes, into: steps)
        }
        if steps.count > RoutineStep.maxSteps { return .failure(.tooManySteps) }
        if !RoutineStep.problems(steps).isEmpty { return .failure(.tooLate) }
        var draft = parent.draft
        draft.steps = steps
        return .success(draft)
    }

    /// The alarm a step would be on its own, for the editor to open with:
    /// the time it rings as a step, and the repeat nearest the one it had.
    /// The owner sets the time and the repeat it keeps. Nil when the parent
    /// has no such step.
    ///
    /// A step every N days under an alarm that rings every day becomes an
    /// alarm every N days from the step's first day. A step under an alarm
    /// on days of the week keeps those days, a day on when it rang after
    /// midnight. A step under an alarm that repeats by interval keeps the
    /// interval, counted from its own time.
    public static func proposedAlarm(for stepID: UUID, from parent: Routine) -> RoutineDraft? {
        guard let index = parent.steps.firstIndex(where: { $0.id == stepID }) else { return nil }
        let step = parent.steps[index]
        let at = parent.hour * 60 + parent.minute + RoutineStep.cumulativeMinutes(parent.steps)[index]
        let nextDay = at >= 1440
        let hour = (at / 60) % 24
        let minute = at % 60
        func moved(_ date: CivilDate?) -> String? {
            guard let date else { return nil }
            return nextDay ? CivilDate(dayNumber: date.dayNumber + 1).iso : date.iso
        }
        let everyDay =
            parent.repeatMode == .weekdays && parent.schedule.fitsSystemRepeat
            && Set(parent.days) == Set(1...7)
        if step.everyDays > 1, everyDay, let first = step.startsOn.flatMap({ CivilDate(iso: $0) }) {
            return RoutineDraft(
                label: step.sentLabel, hour: hour, minute: minute, days: [], enabled: parent.enabled,
                snoozeMinutes: parent.snoozeMinutes, repeatMode: .interval, every: step.everyDays, unit: .days,
                startsOn: moved(first))
        }
        if parent.repeatMode == .interval {
            return RoutineDraft(
                label: step.sentLabel, hour: hour, minute: minute, days: [], enabled: parent.enabled,
                snoozeMinutes: parent.snoozeMinutes, repeatMode: .interval, every: parent.every, unit: parent.unit,
                startsOn: moved(parent.schedule.start) ?? parent.startsOn)
        }
        if let exact = separate(stepID, from: parent) { return exact.alarm }
        // No one alarm rings where the step did. The nearest: the parent's days, a day on.
        return RoutineDraft(
            label: step.sentLabel, hour: hour, minute: minute,
            days: (nextDay ? parent.days.map { $0 % 7 + 1 } : parent.days).sorted(), enabled: parent.enabled,
            snoozeMinutes: parent.snoozeMinutes, repeatMode: .weekdays, every: parent.every, unit: .weeks,
            startsOn: parent.startsOn)
    }

    /// `parent`'s draft without the step, and a new alarm at the time the
    /// step rang, on the parent's days, moved a day on when the step rang
    /// after midnight. A parent every N weeks gives its weeks too, with the
    /// start date moved a day on with the days. Nil when the parent has no
    /// such step, when the parent repeats by interval, and when no one
    /// alarm rings where the step did: every N weeks, after midnight, from
    /// Sunday and another day, so Sunday's step falls in the next week and
    /// the others do not.
    public static func separate(_ stepID: UUID, from parent: Routine) -> (parent: RoutineDraft, alarm: RoutineDraft)? {
        guard canChain(parent), let index = parent.steps.firstIndex(where: { $0.id == stepID }) else { return nil }
        let step = parent.steps[index]
        let at = parent.hour * 60 + parent.minute + RoutineStep.cumulativeMinutes(parent.steps)[index]
        let nextDay = at >= 1440
        let days = nextDay ? parent.days.map { $0 % 7 + 1 } : parent.days
        let schedule = parent.schedule
        var startsOn = schedule.startsOn
        if !schedule.fitsSystemRepeat, nextDay, let start = schedule.start {
            // The ring weeks count from the Monday of the start's week.
            let monday = start.dayNumber - (start.weekday - 1)
            if parent.days.contains(7) {
                // Sunday's step rings on the Monday of the week after.
                guard Set(parent.days) == [7] else { return nil }
                startsOn = CivilDate(dayNumber: monday + 7).iso
            } else if start.weekday == 7 {
                // No ring in the start's own week. The first is a whole step on.
                startsOn = CivilDate(dayNumber: monday + 7 * schedule.step).iso
            } else {
                startsOn = CivilDate(dayNumber: start.dayNumber + 1).iso
            }
        }
        var remaining = parent.draft
        remaining.steps = remove(stepID, from: parent.steps)
        let alarm = RoutineDraft(
            label: step.sentLabel, hour: (at / 60) % 24, minute: at % 60, days: days.sorted(),
            enabled: parent.enabled, snoozeMinutes: parent.snoozeMinutes, repeatMode: .weekdays,
            every: schedule.every, unit: .weeks, startsOn: startsOn)
        return (remaining, alarm)
    }
}

extension RoutineCycle {
    /// The ring a list shows under the alarm: the one under way until it is
    /// settled (skipped, or done or stopped with every step checked off) or
    /// its last step has rung out `window`, then the next. At 06:40 before a
    /// 07:00 alarm that is the 07:00 ring, so it can be marked ahead. Once
    /// that ring is settled, the list shows tomorrow's.
    public static func shown(
        _ routine: Routine, in state: AlertsState, now: Date, window: TimeInterval, calendar: Calendar,
        acknowledgedHere: Set<String> = []
    ) -> RoutineCycle? {
        let (current, next) = around(routine, now: now, calendar: calendar)
        let candidates = [current, next].compactMap { $0 }.filter { cycle in
            !cycle.isSettled(in: state, acknowledgedHere: acknowledgedHere, now: now)
                && (cycle.steps.last?.at ?? cycle.at).addingTimeInterval(window) > now
        }
        if let open = candidates.first { return open }
        guard let next else { return current }
        // The next ring settled ahead (Done or Skipped at 06:40 for 07:00):
        // the one after it.
        if next.isSettled(in: state, acknowledgedHere: acknowledgedHere, now: now), routine.repeats,
            let after = routine.schedule.nextFire(after: next.at, calendar: calendar)
        {
            return make(routine, at: after, calendar: calendar)
        }
        return next
    }

    /// The same with no outcomes or check-offs, as before either existed.
    public static func shown(_ routine: Routine, now: Date, window: TimeInterval, calendar: Calendar)
        -> RoutineCycle?
    {
        shown(routine, in: AlertsState(), now: now, window: window, calendar: calendar)
    }
}
