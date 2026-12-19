import Foundation

/// A change to a routine for a range of dates, both ends included: it rings
/// at `hour`:`minute` on each of those dates, or not at all when `off`. Its
/// steps keep their offsets and move with the ring. The ring keeps its
/// stamp, the date with the routine's own hour and minute, so Done, Skip,
/// Delay, and check-offs find it as on any other day. Outside every range
/// the schedule applies. Neb asked for this on 2026-12-15. abera.tech
/// applies the same rule where it works out the rings.
public struct RoutineException: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// "yyyy-MM-dd".
    public var from: String
    /// "yyyy-MM-dd", included.
    public var to: String
    /// Nil when off.
    public var hour: Int?
    public var minute: Int?
    public var off: Bool
    /// ISO weekdays, Monday 1 to Sunday 7, or nil. Nil changes the dates the
    /// schedule rings on. Set, it applies on those weekdays of the range
    /// only, and with a time it rings on each of them, on a day the alarm
    /// skips too: a Saturday wake-up. Neb asked for that on 2026-12-15.
    public var days: [Int]?

    enum CodingKeys: String, CodingKey { case id, from, to, hour, minute, off, days }

    /// At most this many in one routine, as abera.tech takes them.
    public static let maxCount = 20
    /// One range covers at most this many dates.
    public static let maxDays = 366

    public init(
        id: UUID = UUID(), from: String, to: String, hour: Int?, minute: Int?, off: Bool = false, days: [Int]? = nil
    ) {
        self.days = days.map { Array(Set($0)).sorted() }
        self.id = id
        self.from = from
        self.to = to
        self.off = off
        self.hour = off ? nil : hour
        self.minute = off ? nil : minute
    }

    /// An off range: nothing rings from `from` to `to`.
    public static func off(id: UUID = UUID(), from: String, to: String, days: [Int]? = nil) -> RoutineException {
        RoutineException(id: id, from: from, to: to, hour: nil, minute: nil, off: true, days: days)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        from = try container.decode(String.self, forKey: .from)
        to = try container.decode(String.self, forKey: .to)
        hour = try container.decodeIfPresent(Int.self, forKey: .hour)
        minute = try container.decodeIfPresent(Int.self, forKey: .minute)
        off = try container.decodeIfPresent(Bool.self, forKey: .off) ?? (hour == nil)
        days = try container.decodeIfPresent([Int].self, forKey: .days)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(from, forKey: .from)
        try container.encode(to, forKey: .to)
        try container.encode(hour, forKey: .hour)
        try container.encode(minute, forKey: .minute)
        try container.encode(off, forKey: .off)
        try container.encodeIfPresent(days, forKey: .days)
    }

    /// True when it applies on `day`: in the range, and on one of its weekdays when it names them.
    public func applies(_ day: CivilDate) -> Bool {
        holds(day) && (days?.contains(day.weekday) ?? true)
    }

    /// It rings on its weekdays whether or not the schedule does.
    public var addsDays: Bool { days != nil && !off }

    /// The dates it adds a ring on, from `first` to `last`.
    func addedDates(from first: CivilDate, through last: CivilDate) -> [CivilDate] {
        guard addsDays, let start, let end else { return [] }
        let from = max(start, first)
        let to = min(end, last)
        guard from <= to else { return [] }
        return (0...(to.dayNumber - from.dayNumber)).compactMap { from.adding(days: $0) }.filter(applies)
    }

    public var start: CivilDate? { CivilDate(iso: from) }
    public var end: CivilDate? { CivilDate(iso: to) }

    /// True when `day` is in the range.
    public func holds(_ day: CivilDate) -> Bool {
        guard let start, let end else { return false }
        return start <= day && day <= end
    }

    /// "Off" or "05:30".
    public var timeText: String {
        guard !off, let hour else { return "Off" }
        return String(format: "%02d:%02d", hour, minute ?? 0)
    }

    /// The dates as the screen says them: "Wed 16 Dec", or "Wed 16 Dec to
    /// Fri 18 Dec", and the weekdays when it names them: ", Sat only".
    public var rangeText: String {
        guard let start, let end else { return "\(from) to \(to)" }
        let dates = start == end ? Self.dayText(start) : Self.dayText(start) + " to " + Self.dayText(end)
        // One date says its weekday already, unless the weekdays leave it out.
        guard let days, start != end || !days.contains(start.weekday) else { return dates }
        return dates + ", " + Routine.daysText(days) + (days.count < 7 ? " only" : "")
    }

    public static func dayText(_ day: CivilDate) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(day.weekdayName) \(day.day) \(months[day.month - 1])"
    }

    /// What is wrong with one range, by the rules abera.tech checks.
    public var problems: [String] {
        var problems: [String] = []
        guard let start, let end else { return ["Choose the dates."] }
        if end < start { problems.append("The last day comes before the first.") }
        if end.dayNumber - start.dayNumber >= Self.maxDays {
            problems.append("A change covers at most \(Self.maxDays) days.")
        }
        if !off {
            if !(0...23).contains(hour ?? -1) || !(0...59).contains(minute ?? -1) { problems.append("Choose a time.") }
        }
        if let days, days.isEmpty || days.contains(where: { !(1...7).contains($0) }) {
            problems.append("Choose at least one day of the week.")
        }
        return problems
    }

    /// The dates it changes for `schedule`: each date of the range it applies
    /// on, where the alarm rings or the change adds a ring. Zero means it
    /// changes nothing, and it is not saved. On 2026-12-17 an Off change for
    /// Fri 18 Dec, limited to no Friday, saved and listed as "Off" for that
    /// Friday.
    public func dayCount(for schedule: RoutineSchedule) -> Int {
        guard let start, let end, start <= end, end.dayNumber - start.dayNumber < Self.maxDays else { return 0 }
        return (0...(end.dayNumber - start.dayNumber)).compactMap { start.adding(days: $0) }
            .filter { applies($0) && (addsDays || schedule.ringsOn($0)) }.count
    }

    /// True when one date of both ranges is a weekday both cover.
    public func overlaps(_ other: RoutineException) -> Bool {
        guard let a = start, let b = other.start, let c = end, let d = other.end else { return false }
        let first = max(a, b)
        let last = min(c, d)
        guard first <= last else { return false }
        for offset in 0...min(6, last.dayNumber - first.dayNumber) {
            if let day = first.adding(days: offset), applies(day), other.applies(day) { return true }
        }
        return false
    }

    /// What is wrong with a routine's ranges: each one's own problems,
    /// overlaps, the count, and the kinds of alarm that take none or off only.
    public static func problems(_ exceptions: [RoutineException], for schedule: RoutineSchedule) -> [String] {
        guard !exceptions.isEmpty else { return [] }
        if schedule.ringsOnce {
            return ["An alarm that rings once takes no changes for a day. Change its time instead."]
        }
        var problems = exceptions.flatMap(\.problems)
        for exception in exceptions where exception.problems.isEmpty && exception.dayCount(for: schedule) == 0 {
            problems.append("No day in \(exception.rangeText) is changed. Choose other dates or weekdays.")
        }
        if exceptions.count > maxCount { problems.append("An alarm holds at most \(maxCount) changes.") }
        if schedule.isElapsed, exceptions.contains(where: { !$0.off }) {
            problems.append("An alarm every few minutes or hours can only be off for a day.")
        }
        for (index, one) in exceptions.enumerated() {
            for other in exceptions.dropFirst(index + 1) where one.overlaps(other) {
                problems.append("\(one.rangeText) and \(other.rangeText) cover the same day.")
            }
        }
        return Array(NSOrderedSet(array: problems).array as? [String] ?? problems)
    }

    /// The ranges with one added or replaced (same id), sorted by start.
    public static func saving(_ exception: RoutineException, in exceptions: [RoutineException]) -> [RoutineException] {
        (exceptions.filter { $0.id != exception.id } + [exception]).sorted { $0.from < $1.from }
    }
}

extension RoutineSchedule {
    /// True when the alarm itself rings on `day`: every day for an interval.
    public func ringsOn(_ day: CivilDate) -> Bool {
        repeatMode == .interval || days.contains(day.weekday)
    }

    /// The exception that applies on `day`, or nil.
    public func exception(on day: CivilDate, in exceptions: [RoutineException]) -> RoutineException? {
        exceptions.first { $0.applies(day) }
    }

    /// The planned rings of the days exceptions add, from `from` to
    /// `through`: each date at the routine's own time, the stamp's time, which
    /// `ring(planned:)` then moves to the exception's time.
    func addedRings(_ exceptions: [RoutineException], from: Date, through: Date, calendar: Calendar) -> [Date] {
        guard !isElapsed, !ringsOnce, exceptions.contains(where: \.addsDays) else { return [] }
        let zone = calendar.timeZone
        let first = CivilDate(from, in: zone)
        let last = CivilDate(through, in: zone)
        return exceptions.flatMap { $0.addedDates(from: first, through: last) }.compactMap { instant(of: $0, in: zone) }
    }

    /// When the ring the schedule plans at `planned` sounds once the ranges
    /// apply. Nil when a range turns it off. A ring every N minutes or hours
    /// is never moved, only turned off. The day is the stamp's day, so a time
    /// the clocks skipped across midnight still belongs to its own date.
    public func ring(planned: Date, exceptions: [RoutineException], calendar: Calendar) -> Date? {
        guard !exceptions.isEmpty, !ringsOnce else { return planned }
        guard let day = CivilDate(iso: String(stamp(of: planned, calendar: calendar).prefix(10))),
            let exception = exception(on: day, in: exceptions)
        else { return planned }
        if exception.off { return nil }
        guard !isElapsed, let hour = exception.hour else { return planned }
        var moved = self
        moved.hour = hour
        moved.minute = exception.minute ?? 0
        return moved.instant(of: day, in: calendar.timeZone)
    }

    /// The next ring strictly after `now` once the ranges apply. A range can
    /// move a ring to any time of its own date, and turn off a year of rings,
    /// so the planned rings are walked from two days back until no later one
    /// can sound sooner. Nil when nothing is left to ring.
    public func nextFire(after now: Date, exceptions: [RoutineException], calendar: Calendar) -> Date? {
        guard !exceptions.isEmpty, !ringsOnce else { return nextFire(after: now, calendar: calendar) }
        let slack: TimeInterval = 2 * 86_400
        var best: Date?
        var probe = nextFire(after: now.addingTimeInterval(-slack), calendar: calendar)
        // A ring every minute through a year off is 527,040 rings: past this
        // many, the series rings nothing the screen needs.
        var walked = 0
        while let planned = probe, walked < 4000 {
            if let best, planned > best.addingTimeInterval(slack) { break }
            if let ring = ring(planned: planned, exceptions: exceptions, calendar: calendar), ring > now,
                best.map({ ring < $0 }) ?? true
            {
                best = ring
            }
            probe = nextFire(after: planned, calendar: calendar)
            walked += 1
        }
        // A day an exception adds rings whether or not the schedule does.
        let reach = (best ?? now.addingTimeInterval(400 * 86_400)).addingTimeInterval(slack)
        for planned in addedRings(exceptions, from: now.addingTimeInterval(-slack), through: reach, calendar: calendar)
        {
            if let ring = ring(planned: planned, exceptions: exceptions, calendar: calendar), ring > now,
                best.map({ ring < $0 }) ?? true
            {
                best = ring
            }
        }
        return best
    }
}

extension Routine {
    /// A range that ends today or later: while one does, AlarmKit holds
    /// this routine ring by ring, since it cannot move one ring of a repeat.
    public func hasExceptions(from now: Date, calendar: Calendar) -> Bool {
        let today = CivilDate(now, in: calendar.timeZone)
        return exceptions.contains { ($0.end ?? today) >= today }
    }

    /// The range holding `day`, or nil.
    public func exception(on day: CivilDate) -> RoutineException? {
        schedule.exception(on: day, in: exceptions)
    }
}

/// Answers for a routine with exceptions, kept for the second they were
/// worked out in. The Alarms and Day tabs tick every second, and each row
/// asks again: with a change in place a tab switch took seconds in the
/// simulator (2026-12-16). Keyed by everything the answer depends on.
final class ExceptionCache: @unchecked Sendable {
    struct Key: Hashable {
        var routine: Routine
        var second: Int
        var zone: String
        var kind: Int
    }

    private let lock = NSLock()
    private var around: [Key: (RoutineCycle?, RoutineCycle?)] = [:]
    private var fires: [Key: Date?] = [:]

    static let shared = ExceptionCache()

    static func key(_ routine: Routine, _ now: Date, _ calendar: Calendar, kind: Int) -> Key {
        Key(
            routine: routine, second: Int(now.timeIntervalSince1970.rounded(.down)), zone: calendar.timeZone.identifier,
            kind: kind)
    }

    func around(_ key: Key, _ work: () -> (RoutineCycle?, RoutineCycle?)) -> (RoutineCycle?, RoutineCycle?) {
        lock.lock()
        if let hit = around[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let value = work()
        lock.lock()
        if around.count > 500 { around.removeAll() }
        around[key] = value
        lock.unlock()
        return value
    }

    func fire(_ key: Key, _ work: () -> Date?) -> Date? {
        lock.lock()
        if let hit = fires[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let value = work()
        lock.lock()
        if fires.count > 500 { fires.removeAll() }
        fires[key] = value
        lock.unlock()
        return value
    }
}
