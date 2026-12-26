import Foundation

/// The clock beside an alarm that counts down to its next ring, in the
/// countdowns' words: "Rings in 06:12:33".
public enum RingClock {
    /// A switched-on routine counts down to its next ring in the phone's
    /// zone. One that is off has no clock.
    public static func text(for routine: Routine, at now: Date, calendar: Calendar = .current) -> String? {
        guard routine.enabled, let next = routine.nextFire(after: now, calendar: calendar) else { return nil }
        return "Rings in " + Remaining(from: now, to: next).short
    }

    /// The same, past any ring marked Done or Skipped. An alarm that has
    /// rung with steps left says so: "Rang today, Sun 22 Nov at 21:30, 3 steps
    /// to go". The countdown names the ring it counts to: "Rings in 1 day
    /// 23:54:56, Tue 24 Nov at 21:30".
    public static func text(for routine: Routine, in state: AlertsState, at now: Date, calendar: Calendar = .current)
        -> String?
    {
        if let cycle = AlarmList.underWay(routine, in: state, now: now, calendar: calendar) {
            let checked = Set(state.routineCompletions.map(\.stepKey))
            let left = cycle.steps.filter { !checked.contains($0.key) }.count
            let togo = left == 1 ? "1 step to go" : "\(left) steps to go"
            // Heard, or rang unheard, as a fact (Neb's pick A, 2026-12-22).
            if let heard = cycle.heardText(in: state, now: now, calendar: calendar) { return heard + ", " + togo }
            return "Rang " + rang(cycle, routine, state, now: now, calendar: calendar) + ", " + togo
        }
        guard let next = Reconciler.nextRing(of: routine, in: state, now: now, calendar: calendar) else { return nil }
        let countdown =
            "Rings in " + Remaining(from: now, to: next).short + ", " + RingDay.time(next, now: now, calendar: calendar)
        // A delayed next ring names the time it was planned for, and says
        // when that time already rang.
        guard
            let cycle = RoutineCycle.upcoming(routine, now: now, ahead: Reconciler.answeredAhead, calendar: calendar)
                .first(where: { $0.at == next }),
            let planned = cycle.planned(in: routine)
        else { return countdown }
        let from = RingDay.clock(planned, calendar: calendar)
        if cycle.rangBeforeDelay(in: routine, state: state) == true {
            return "Rang at \(from), rings again in " + Remaining(from: now, to: next).short + ", "
                + RingDay.time(next, now: now, calendar: calendar)
        }
        return countdown + ", delayed from \(from)"
    }

    /// "today, Sat 19 Dec at 08:00", and for a delayed ring the time it was
    /// planned for: "today, Sat 19 Dec at 07:30 and again at 08:00" when
    /// that time rang before the delay, "today, Sat 19 Dec at 08:00,
    /// delayed from 07:30" when it did not.
    static func rang(_ cycle: RoutineCycle, _ routine: Routine, _ state: AlertsState, now: Date, calendar: Calendar)
        -> String
    {
        guard let planned = cycle.planned(in: routine) else {
            return RingDay.time(cycle.at, now: now, calendar: calendar)
        }
        if cycle.rangBeforeDelay(in: routine, state: state) == true {
            return RingDay.time(planned, now: now, calendar: calendar) + " and again at "
                + RingDay.clock(cycle.at, calendar: calendar)
        }
        return RingDay.time(cycle.at, now: now, calendar: calendar) + ", delayed from "
            + RingDay.clock(planned, calendar: calendar)
    }

    /// A calendar alarm counts down to its alert while it is set on this
    /// phone and has not rung. Skipped, muted or acknowledged, it has none.
    public static func text(for alert: PlannedAlert, held: Bool, at now: Date) -> String? {
        guard alert.isAlarm, held, !alert.skipped, !alert.muted, !alert.acknowledged, alert.alertAt > now
        else { return nil }
        return "Rings in " + Remaining(from: now, to: alert.alertAt).short
    }
}
