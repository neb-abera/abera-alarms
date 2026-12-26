import Foundation

/// The Alarms tab's order and which alarms show their steps. Neb asked on
/// 2026-11-21 for the alarms in the order they next ring, and for steps
/// that open and close, closed by default on an alarm that does not ring
/// that day unless he opened it.
public enum AlarmList {
    /// Switched-on alarms by their next ring not marked Done or Skipped,
    /// soonest first. An alarm that has rung with steps still to clear
    /// keeps the ring it rang, so it stays at the top. Switched-off alarms
    /// after them, by time and label.
    public static func ordered(_ routines: [Routine], in state: AlertsState, now: Date, calendar: Calendar)
        -> [Routine]
    {
        let next = Dictionary(
            routines.map { routine in
                (
                    routine.id,
                    underWay(routine, in: state, now: now, calendar: calendar)?.at
                        ?? Reconciler.nextRing(of: routine, in: state, now: now, calendar: calendar)
                )
            },
            uniquingKeysWith: { first, _ in first })
        return routines.sorted { a, b in
            switch (next[a.id] ?? nil, next[b.id] ?? nil) {
            case (let x?, let y?): (x, a.label, a.id.uuidString) < (y, b.label, b.id.uuidString)
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): (a.hour, a.minute, a.label, a.id.uuidString) < (b.hour, b.minute, b.label, b.id.uuidString)
            }
        }
    }

    /// The ring that has rung and still has steps to clear: not skipped,
    /// and not every step checked off. Its steps ring for up to the stop
    /// window after the last one. Nil once nothing is left, and for an
    /// alarm that is off. On 2026-11-22 Neb stopped the 21:30 night
    /// routine and the list moved it to Tuesday's ring while its steps
    /// were still to ring. He said the alarm should not move to its next
    /// ring until every step is cleared.
    public static func underWay(_ routine: Routine, in state: AlertsState, now: Date, calendar: Calendar)
        -> RoutineCycle?
    {
        guard routine.enabled, !routine.steps.isEmpty else { return nil }
        let window = TimeInterval(state.stopAfterMinutes * 60)
        guard let cycle = RoutineCycle.shown(routine, in: state, now: now, window: window, calendar: calendar),
            cycle.at <= now, !cycle.isSettled(in: state, now: now)
        else { return nil }
        return cycle
    }

    /// Steps show by default when the ring they list is today or has rung,
    /// and the alarm is on. A delayed ring counts by the day it was planned
    /// for: today's ring delayed past midnight is still today's.
    public static func openByDefault(_ routine: Routine, cycle: RoutineCycle?, now: Date, calendar: Calendar) -> Bool {
        guard routine.enabled, let cycle else { return false }
        let planned = cycle.planned(in: routine) ?? cycle.at
        return cycle.at <= now || calendar.isDate(cycle.at, inSameDayAs: now)
            || calendar.isDate(planned, inSameDayAs: now)
    }

    /// Open or closed: his own choice for this ring when he made one, else
    /// the default. A choice holds for the ring it was made on. The next
    /// ring starts from the default again. A ring whose steps are `flagged`,
    /// one ringing during a meeting, opens by default whatever its day, so
    /// the flag and its fixes show: tomorrow's clash sat under closed steps
    /// on the Agenda in the evening (CI, 2026-12-22). A `skipped` ring's
    /// steps fold under its Skipped line, since none of them rings (Neb's
    /// pick 5A, 2026-12-22).
    public static func isOpen(
        _ routine: Routine, cycle: RoutineCycle?, now: Date, calendar: Calendar, choices: [String: Bool],
        flagged: Bool = false, skipped: Bool = false
    ) -> Bool {
        if let cycle, let chosen = choices[cycle.key] { return chosen }
        if skipped { return false }
        return (flagged && routine.enabled && cycle != nil)
            || openByDefault(routine, cycle: cycle, now: now, calendar: calendar)
    }

    /// The choices still about a ring the list can show. Older ones go.
    public static func pruned(_ choices: [String: Bool], keeping keys: Set<String>) -> [String: Bool] {
        choices.filter { keys.contains($0.key) }
    }

    /// The choices about a ring on `day` or later, by the stamp that ends
    /// each ring's key. The Agenda opens and closes the steps of rings a
    /// week ahead, so a choice holds until its day has passed.
    public static func pruned(_ choices: [String: Bool], from day: CivilDate) -> [String: Bool] {
        choices.filter { key, _ in
            let parts = key.split(separator: ":", maxSplits: 2)
            return parts.count == 3 && String(parts[2].prefix(10)) >= day.iso
        }
    }

    /// The rings that show Done, Skip, and Delay as buttons: each ring that
    /// has rung with steps left, and the one ring, of any alarm, that rings
    /// next with nothing marked on it. Every other ring offers them in its
    /// menu. Neb chose this on 2026-12-21 (option C): one tap for the alarm
    /// that matters now, and one line for each other alarm.
    public static func current(_ routines: [Routine], in state: AlertsState, now: Date, calendar: Calendar)
        -> Set<String>
    {
        var keys = Set<String>()
        var next: RoutineCycle?
        for routine in routines where routine.enabled {
            if let cycle = underWay(routine, in: state, now: now, calendar: calendar), cycle.outcome(in: state) == nil {
                keys.insert(cycle.key)
            }
            // A ring already marked hands the buttons to the ring after it.
            var from = now
            for _ in 0..<4 {
                guard let cycle = RoutineCycle.around(routine, now: from, calendar: calendar).next, cycle.at > from
                else { break }
                if cycle.outcome(in: state) == nil {
                    if next.map({ cycle.at < $0.at }) ?? true { next = cycle }
                    break
                }
                from = cycle.at
            }
        }
        if let next { keys.insert(next.key) }
        return keys
    }
}
