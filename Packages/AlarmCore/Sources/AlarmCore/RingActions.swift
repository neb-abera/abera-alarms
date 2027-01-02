import Foundation

/// What an alarm offers for one of its rings: Done, Skip, and Delay. One
/// rule for every alarm on both tabs. It takes the ring and nothing about
/// the tab that lists it, so the two cannot differ. Until 2027-01-02 the
/// Alarms tab had a rule of its own, a ring within 12 hours, and "water
/// grass", 24 hours off, offered nothing there and all three on the Agenda.
public struct RingActions: Equatable, Sendable {
    /// How far ahead abera.tech takes a mark or a delay (`EarlyFor` there).
    public static let reach: TimeInterval = 8 * 86_400
    /// How long a mark on a ring that has passed keeps its Undo.
    public static let undoFor: TimeInterval = 12 * 3600

    /// The ring the three act on. Nil for an alarm that is off, and for a
    /// ring already marked, which offers Undo.
    public var ring: RoutineCycle?
    /// When abera.tech starts to take them for a ring further off than
    /// `reach`. Nil when it takes them now.
    public var opens: Date?

    /// A ring marked Done or Skipped, for its Undo.
    public struct Mark: Hashable, Sendable {
        public var cycle: RoutineCycle
        public var outcome: RoutineOutcome

        public init(cycle: RoutineCycle, outcome: RoutineOutcome) {
            self.cycle = cycle
            self.outcome = outcome
        }
    }

    /// What `cycle` offers.
    public static func of(_ cycle: RoutineCycle?, routine: Routine, in state: AlertsState, now: Date) -> RingActions {
        guard routine.enabled, let cycle, cycle.outcome(in: state) == nil else { return RingActions() }
        // A delay keeps the ring's planned time, which abera.tech counts to.
        let opens = (cycle.planned(in: routine) ?? cycle.at).addingTimeInterval(-reach)
        return RingActions(ring: cycle, opens: opens > now ? opens : nil)
    }

    /// The marks an alarm's row on Alarms lists: each ring marked ahead of
    /// the ring the row is on, or else the last ring's for 12 hours after it.
    public static func marks(_ routine: Routine, in state: AlertsState, now: Date, calendar: Calendar) -> [Mark] {
        guard routine.enabled else { return [] }
        let ahead = RoutineCycle.coming(routine, in: state, now: now, calendar: calendar).marked
        if !ahead.isEmpty { return ahead }
        guard let last = RoutineCycle.around(routine, now: now, calendar: calendar).current,
            let outcome = last.outcome(in: state), last.at.addingTimeInterval(undoFor) > now
        else { return [] }
        return [Mark(cycle: last, outcome: outcome)]
    }
}

extension RoutineCycle {
    /// The next ring with no Done or Skip on it, and the marked rings
    /// before it, soonest first. Every screen and the phone's own alarms ask
    /// here, so they agree on the ring that sounds next.
    static func coming(_ routine: Routine, in state: AlertsState, now: Date, calendar: Calendar) -> (
        marked: [RingActions.Mark], open: RoutineCycle?
    ) {
        var marked: [RingActions.Mark] = []
        var from = now
        // Today's 07:00 ring delayed to 08:30 is still the current one at 07:10.
        func following() -> RoutineCycle? {
            let (current, next) = around(routine, now: from, calendar: calendar)
            return [current, next].compactMap { $0 }.filter { $0.at > from }.min { $0.at < $1.at }
        }
        // Ends at the first ring with no mark, and the marks are few.
        while let cycle = following() {
            guard let outcome = cycle.outcome(in: state) else { return (marked, cycle) }
            marked.append(RingActions.Mark(cycle: cycle, outcome: outcome))
            guard routine.repeats else { break }
            from = cycle.at
        }
        return (marked, nil)
    }
}
