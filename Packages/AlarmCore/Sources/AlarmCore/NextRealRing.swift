import Foundation

/// "Off for the next ring" means the ring he would hear next: changes
/// counted, a ring of today that has passed left out. A change already on
/// that ring gives way, and the sheet says so before Save. Neb chose this
/// on 2026-12-25 ("1: the next real ring"). Until then the sheet started
/// the change today, counted rings from the plain schedule, and refused to
/// save when the next ring held a change: a Friday evening, with Saturday
/// changed to 22:30.
extension RoutineSchedule {
    /// The next `count` rings as they will sound, changes included, from the
    /// start of `first` and never at or before `now`. Fewer when the alarm
    /// rings fewer times in two years.
    public func nextRings(
        _ count: Int, from first: CivilDate, after now: Date, exceptions: [RoutineException], calendar: Calendar
    ) -> [Date] {
        guard count >= 1, let start = instant(midnightOf: first, calendar: calendar) else { return [] }
        let limit = max(start, now).addingTimeInterval(2 * 366 * 86_400)
        var probe = max(start.addingTimeInterval(-1), now)
        var rings: [Date] = []
        while rings.count < count, let next = nextFire(after: probe, exceptions: exceptions, calendar: calendar),
            next < limit
        {
            rings.append(next)
            probe = next
        }
        return rings
    }

    /// What Until and Dates start from: the next real ring, as "For the next
    /// ring" does (Neb, 2026-12-25, "1: the next real ring"). Until runs from
    /// that ring's day to the planned time of the ring after it, so it takes
    /// that one ring. Dates take that ring's day. At 23:00 a new Until
    /// started today and ended at the alarm's own time, covering only a ring
    /// that had rung, and Save stayed off (CI, 2026-12-25). Nil when nothing
    /// rings in two years.
    public func changeDefaults(after now: Date, exceptions: [RoutineException], calendar: Calendar) -> (
        from: CivilDate, to: CivilDate, untilHour: Int, untilMinute: Int, dates: CivilDate
    )? {
        let zone = calendar.timeZone
        let today = CivilDate(now, in: zone)
        let rings = nextRings(2, from: today, after: now, exceptions: exceptions, calendar: calendar)
        guard let first = rings.first else { return nil }
        let day = CivilDate(first, in: zone)
        guard rings.count == 2 else { return (day, day.adding(days: 1) ?? day, hour, minute, day) }
        // The ring after it ends the change: "until" covers rings planned
        // before that time on that day.
        return (day, CivilDate(rings[1], in: zone), hour, minute, day)
    }

    private func instant(midnightOf day: CivilDate, calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
    }
}

extension RoutineException {
    /// The dates a change for these rings covers: from the first ring's day
    /// to the last's. A change with a time names the rings' weekdays when
    /// the plain schedule would not ring on exactly those days, so a ring
    /// another change added, Saturday on a weekday alarm, stays a ring day.
    /// Off covers every date between, which turns off those rings and no
    /// other: the rings are consecutive.
    public static func ringDays(_ rings: [Date], schedule: RoutineSchedule, off: Bool, calendar: Calendar) -> (
        from: CivilDate, to: CivilDate, days: [Int]?
    )? {
        let zone = calendar.timeZone
        let ringDates = rings.map { CivilDate($0, in: zone) }
        guard let first = ringDates.min(), let last = ringDates.max() else { return nil }
        if off { return (first, last, nil) }
        let span = (0...(last.dayNumber - first.dayNumber)).compactMap { first.adding(days: $0) }
        let planned = Set(span.filter { schedule.ringsOn($0) })
        if planned == Set(ringDates) { return (first, last, nil) }
        return (first, last, Array(Set(ringDates.map(\.weekday))).sorted())
    }

    /// Why one change with a time cannot take exactly these rings, or nil.
    /// Naming a weekday keeps a ring another change added, but over more
    /// than a week it adds that weekday again: 9 rings of a weekday alarm
    /// from an added Saturday would add the next Saturday too.
    public static func ringsProblem(
        _ rings: [Date], change: RoutineException, schedule: RoutineSchedule, calendar: Calendar
    ) -> String? {
        guard !rings.isEmpty, !change.off, change.isWhole, let start = change.start, let end = change.end, start <= end
        else {
            return nil
        }
        let zone = calendar.timeZone
        let wanted = Set(rings.map { CivilDate($0, in: zone) })
        let covered = (0...(end.dayNumber - start.dayNumber)).compactMap { start.adding(days: $0) }
            .filter { change.applies($0) && (change.addsDays || schedule.ringsOn($0)) }
        guard Set(covered) != wanted else { return nil }
        return "These rings run past a week and include a day another change adds. Choose fewer rings, or Dates."
    }

    /// Why a change of the whole alarm changes no ring he will hear, or nil:
    /// every ring it covers has rung. "For the next day" at 14:38 on a day
    /// that rang at 06:00 covered only that ring (simulator, Friday
    /// 2026-12-25), the confusion Neb chose "the next real ring" to end.
    /// `exceptions` are the alarm's changes with this one saved.
    public func ringsProblem(
        after now: Date, schedule: RoutineSchedule, exceptions: [RoutineException], calendar: Calendar
    ) -> String? {
        guard isWhole, let start, let end, start <= end, end.dayNumber - start.dayNumber < Self.maxDays else {
            return nil
        }
        let zone = calendar.timeZone
        var covered = 0
        for offset in 0...(end.dayNumber - start.dayNumber) {
            guard let day = start.adding(days: offset), applies(day), addsDays || schedule.ringsOn(day),
                let planned = schedule.instant(of: day, in: zone)
            else { continue }
            covered += 1
            // A planned ring still to come counts: the change silences or
            // moves it. So does a ring moved to a time still to come.
            if planned > now { return nil }
            if !off, let ring = schedule.ring(planned: planned, exceptions: exceptions, calendar: calendar), ring > now
            {
                return nil
            }
        }
        guard covered > 0 else { return nil }
        return "That covers only rings that have rung. Choose more days, or a later start."
    }

    /// A change that gives way to a new one: removed when the new one covers
    /// all of it, else cut to the dates outside the new one.
    public struct Replacement: Equatable, Sendable {
        /// The change as saved before.
        public var old: RoutineException
        /// The dates the new change takes from it.
        public var from: CivilDate
        public var to: CivilDate
        /// What is left of it, as dates. Empty when it goes.
        public var kept: [RoutineException]

        /// "Sat 26 Dec is changed to 22:30. Save replaces it with Off.", or
        /// "Thu 24 Dec to Sun 27 Dec is changed to 20:00. Save replaces Sat
        /// 26 Dec and keeps the rest." `time` writes a time the phone's way.
        public func text(for new: RoutineException, time: (Int, Int) -> String) -> String {
            let state: String
            if old.off {
                state = "is off"
            } else if let offset = old.offsetMinutes {
                state = "is changed to \(offset) min after the step before"
            } else {
                state = "is changed to \(time(old.hour ?? 0, old.minute ?? 0))"
            }
            guard kept.isEmpty else {
                let taken = from == to ? RoutineException.dayText(from) : "\(dayText(from)) to \(dayText(to))"
                return "\(old.rangeText) \(state). Save replaces \(taken) and keeps the rest."
            }
            let with: String
            if new.off {
                with = "Off"
            } else if let offset = new.offsetMinutes {
                with = "\(offset) min after the step before"
            } else {
                with = time(new.hour ?? 0, new.minute ?? 0)
            }
            return "\(old.rangeText) \(state). Save replaces it with \(with)."
        }

        private func dayText(_ day: CivilDate) -> String { RoutineException.dayText(day) }
    }

    /// The changes once `new` is saved: added, or put in place of the one
    /// with its id, and every other change on the same target that meets it
    /// on a date gives way. What gave way is returned, for the sheet to name
    /// before Save. Pieces that change no ring are dropped.
    public static func replacing(
        _ new: RoutineException, in exceptions: [RoutineException], schedule: RoutineSchedule
    ) -> (exceptions: [RoutineException], replaced: [Replacement]) {
        var kept: [RoutineException] = []
        var replaced: [Replacement] = []
        for other in exceptions where other.id != new.id {
            guard other.overlaps(new), let a = other.start, let b = other.end, let c = new.start, let d = new.end
            else {
                kept.append(other)
                continue
            }
            var pieces: [RoutineException] = []
            if a < c, let before = c.adding(days: -1) {
                var piece = other
                piece.to = before.iso
                piece.untilTime = nil
                piece.span = nil
                pieces.append(piece)
            }
            if d < b, let after = d.adding(days: 1) {
                var piece = other
                piece.id = UUID()
                piece.from = after.iso
                piece.span = nil
                pieces.append(piece)
            }
            pieces = pieces.filter { $0.dayCount(for: schedule) > 0 }
            replaced.append(Replacement(old: other, from: max(a, c), to: min(b, d), kept: pieces))
            kept += pieces
        }
        // Off on a ring only another change added, Saturday on a weekday
        // alarm: with that change gone the day rings nothing, and the Off
        // would change no ring, which a change may not. Its going is the Off.
        if new.off, !replaced.isEmpty, new.dayCount(for: schedule) == 0 {
            return (kept.sorted { $0.from < $1.from }, replaced)
        }
        return ((kept + [new]).sorted { $0.from < $1.from }, replaced)
    }
}
