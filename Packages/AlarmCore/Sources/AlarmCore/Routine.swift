import Foundation

/// A Clock-style alarm: a wall-clock time, how it repeats, and an on/off
/// switch. It repeats on weekdays, on weekdays every N weeks, or every N
/// minutes, hours, days, weeks, months, or years from a start date. Stored
/// on abera.tech, rung by the phone. It never passes through Pushover or
/// Google Calendar.
public struct Routine: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var hour: Int
    public var minute: Int
    /// ISO weekdays, Monday 1 to Sunday 7. Empty with `repeatMode` weekdays
    /// rings once, at the next hour:minute, and the phone then switches it
    /// off. Always empty for an interval.
    public var days: [Int]
    /// On weekdays, or every `every` units from `startsOn`. "repeat" in JSON.
    public var repeatMode: RoutineRepeat
    /// The N: weeks between ring weeks on weekdays, units for an interval.
    public var every: Int
    /// Weeks for weekdays. Any of the six for an interval.
    public var unit: RoutineUnit
    /// The local date the series counts from, "yyyy-MM-dd". Nil for
    /// weekdays every week.
    public var startsOn: String?
    public var enabled: Bool
    public var snoozeMinutes: Int
    /// Sub-alarms chained after the ring, in order. An older server sends none.
    public var steps: [RoutineStep]
    /// When abera.tech last saved it. A ring-once routine rings at the
    /// first hour:minute after it. Nil from an older server.
    public var updatedAt: Date?
    /// When the alarm was made, as near as the phone knows: the earlier of
    /// the first sync that listed it and its first `updatedAt`. Kept on the
    /// phone, never sent by abera.tech, and never moved by a later save.
    public var madeAt: Date?
    /// This routine's rings moved later, minutes by ring stamp. Read from
    /// the state's delays, never sent with the routine.
    public var delays: [String: Int] = [:]
    /// Date ranges that ring at another time, or not at all, sorted by
    /// start. An older server sends none.
    public var exceptions: [RoutineException]

    enum CodingKeys: String, CodingKey {
        case id, label, hour, minute, days, enabled, snoozeMinutes, steps, updatedAt, every, unit, startsOn, exceptions
        case madeAt
        case repeatMode = "repeat"
    }

    public init(
        id: UUID, label: String, hour: Int, minute: Int, days: [Int], enabled: Bool = true, snoozeMinutes: Int = 9,
        steps: [RoutineStep] = [], updatedAt: Date? = nil, repeatMode: RoutineRepeat = .weekdays, every: Int = 1,
        unit: RoutineUnit = .weeks, startsOn: String? = nil, exceptions: [RoutineException] = []
    ) {
        self.exceptions = exceptions
        self.id = id
        self.label = label
        self.hour = hour
        self.minute = minute
        self.days = days
        self.enabled = enabled
        self.snoozeMinutes = snoozeMinutes
        self.steps = steps
        self.updatedAt = updatedAt
        self.repeatMode = repeatMode
        self.every = every
        self.unit = unit
        self.startsOn = startsOn
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? RoutineDraft.defaultLabel
        hour = try container.decode(Int.self, forKey: .hour)
        minute = try container.decode(Int.self, forKey: .minute)
        days = try container.decodeIfPresent([Int].self, forKey: .days) ?? []
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        snoozeMinutes = try container.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 9
        steps = try container.decodeIfPresent([RoutineStep].self, forKey: .steps) ?? []
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        madeAt = try container.decodeIfPresent(Date.self, forKey: .madeAt)
        // An older server sends none of the four. A value this build does
        // not know reads as the default, so a newer server never breaks the list.
        repeatMode = (try? container.decodeIfPresent(RoutineRepeat.self, forKey: .repeatMode)) ?? .weekdays
        every = (try? container.decodeIfPresent(Int.self, forKey: .every)) ?? 1
        unit = (try? container.decodeIfPresent(RoutineUnit.self, forKey: .unit)) ?? .weeks
        startsOn = try? container.decodeIfPresent(String.self, forKey: .startsOn)
        exceptions = (try? container.decodeIfPresent([RoutineException].self, forKey: .exceptions)) ?? []
    }

    /// False for a ring-once routine: on weekdays with no days.
    public var repeats: Bool { !schedule.ringsOnce }

    /// A routine on weekdays every week carries no start date and no other
    /// unit, so the alarm the phone holds for it compares equal from one
    /// sync to the next.
    public var schedule: RoutineSchedule {
        let plain = repeatMode == .weekdays && (every <= 1 || days.isEmpty)
        return RoutineSchedule(
            hour: hour, minute: minute, days: days.sorted(), snoozeMinutes: snoozeMinutes, repeatMode: repeatMode,
            every: plain ? 1 : every, unit: plain ? .weeks : unit, startsOn: plain ? nil : startsOn)
    }

    /// The draft that recreates this routine, for an edit or a switch.
    public var draft: RoutineDraft {
        RoutineDraft(
            label: label, hour: hour, minute: minute, days: days, enabled: enabled, snoozeMinutes: snoozeMinutes,
            steps: steps, repeatMode: repeatMode, every: every, unit: unit, startsOn: startsOn, exceptions: exceptions)
    }

    /// The next time it rings after `now`, in the phone's calendar, its
    /// exceptions applied.
    public func nextFire(after now: Date, calendar: Calendar = .current) -> Date? {
        guard !exceptions.isEmpty else { return schedule.nextFire(after: now, calendar: calendar) }
        return ExceptionCache.shared.fire(ExceptionCache.key(self, now, calendar, kind: 1)) {
            schedule.nextFire(after: now, exceptions: exceptions, calendar: calendar)
        }
    }

    /// "No repeat", "Every day", "Weekdays", "Weekends", or the short day names.
    public var daysText: String { Self.daysText(days) }

    public static func daysText(_ days: [Int]) -> String {
        let set = Set(days)
        switch set {
        case []: return "No repeat"
        case Set(1...7): return "Every day"
        case Set(1...5): return "Weekdays"
        case [6, 7]: return "Weekends"
        default: return dayNames(days)
        }
    }

    /// "Mon Wed Fri": the short names in week order.
    static func dayNames(_ days: [Int]) -> String {
        let names = [1: "Mon", 2: "Tue", 3: "Wed", 4: "Thu", 5: "Fri", 6: "Sat", 7: "Sun"]
        return Set(days).sorted().compactMap { names[$0] }.joined(separator: " ")
    }

    /// How it repeats, in the words abera.tech uses: `daysText` on weekdays
    /// every week, "Every 2 weeks on Mon Wed Fri", "Every 97 minutes",
    /// "Every hour".
    public var repeatText: String {
        Self.repeatText(repeatMode: repeatMode, every: every, unit: unit, days: days)
    }

    public static func repeatText(repeatMode: RoutineRepeat, every: Int, unit: RoutineUnit, days: [Int]) -> String {
        switch repeatMode {
        case .interval:
            return unit.describe(every: every)
        case .weekdays:
            guard every > 1, !days.isEmpty else { return daysText(days) }
            return "Every \(every) weeks on " + dayNames(days)
        }
    }
}

/// When a routine rings, as the phone's alarm system needs it.
public struct RoutineSchedule: Codable, Equatable, Hashable, Sendable {
    public var hour: Int
    public var minute: Int
    public var days: [Int]
    public var snoozeMinutes: Int
    public var repeatMode: RoutineRepeat
    public var every: Int
    public var unit: RoutineUnit
    public var startsOn: String?

    enum CodingKeys: String, CodingKey {
        case hour, minute, days, snoozeMinutes, every, unit, startsOn
        case repeatMode = "repeat"
    }

    public init(
        hour: Int, minute: Int, days: [Int], snoozeMinutes: Int, repeatMode: RoutineRepeat = .weekdays,
        every: Int = 1, unit: RoutineUnit = .weeks, startsOn: String? = nil
    ) {
        self.hour = hour
        self.minute = minute
        self.days = days
        self.snoozeMinutes = snoozeMinutes
        self.repeatMode = repeatMode
        self.every = every
        self.unit = unit
        self.startsOn = startsOn
    }

    /// A ledger or a widget snapshot from an older build has none of the
    /// last four. It reads as weekdays every week.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hour = try container.decode(Int.self, forKey: .hour)
        minute = try container.decode(Int.self, forKey: .minute)
        days = try container.decode([Int].self, forKey: .days)
        snoozeMinutes = try container.decode(Int.self, forKey: .snoozeMinutes)
        repeatMode = (try? container.decodeIfPresent(RoutineRepeat.self, forKey: .repeatMode)) ?? .weekdays
        every = (try? container.decodeIfPresent(Int.self, forKey: .every)) ?? 1
        unit = (try? container.decodeIfPresent(RoutineUnit.self, forKey: .unit)) ?? .weeks
        startsOn = try? container.decodeIfPresent(String.self, forKey: .startsOn)
    }

    /// Ring once: on weekdays with no days. An interval has no days and repeats.
    public var ringsOnce: Bool { repeatMode == .weekdays && days.isEmpty }

    /// True when the phone's alarm system can hold it as one alarm: ring
    /// once, or weekdays every week. Any other repeat is held ring by ring.
    public var fitsSystemRepeat: Bool { repeatMode == .weekdays && (every <= 1 || days.isEmpty) }

    /// The next ring strictly after `now`, in the calendar's zone. A time the
    /// clocks skip (02:30 when they go from 02:00 to 03:00) rings when the
    /// clock reaches the next time that exists. A time the clocks pass twice
    /// (01:30 when they go from 02:00 back to 01:00) rings at the first.
    /// Nil when nothing is left to ring, or the repeat needs a start date
    /// and has none.
    public func nextFire(after now: Date, calendar: Calendar = .current) -> Date? {
        guard fitsSystemRepeat else { return seriesFire(after: now, calendar: calendar) }
        return clockFire(after: now, on: days, calendar: calendar)
    }

    /// The next hour:minute after `now` on one of `days`, or on any day when
    /// `days` is empty. Each day has one ring, at `instant(of:in:)` of that
    /// day's hour:minute. The day before `now`'s is looked at too: a time
    /// the clocks skip across midnight rings on the day after its own.
    func clockFire(after now: Date, on days: [Int], calendar: Calendar) -> Date? {
        let zone = calendar.timeZone
        guard let first = CivilDate(now, in: zone).adding(days: -1) else { return nil }
        // Yesterday, today, and the 7 days after: every weekday comes up.
        for ahead in 0..<9 {
            guard let day = first.adding(days: ahead) else { return nil }
            guard days.isEmpty || days.contains(day.weekday) else { continue }
            if let ring = instant(of: day, in: zone), ring > now { return ring }
        }
        return nil
    }

    /// When hour:minute of `day` comes in `zone`, as abera.tech resolves a
    /// local time. A time the clocks pass twice is its first pass. A time
    /// the clocks skip is the first instant after the gap, whatever the
    /// gap's length and wherever it starts: 02:00 to 03:00 in New York,
    /// 23:00 to 00:00 in Nuuk, 02:00 to 02:30 on Lord Howe Island, 02:45 to
    /// 03:45 on the Chatham Islands. `Calendar.nextDate` rang nothing in the
    /// second and third, and 15 minutes late in the fourth.
    func instant(of day: CivilDate, in zone: TimeZone) -> Date? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard
            let naive = utc.date(
                from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))
        else { return nil }
        // The offsets a day either side of the time: the same, or the two
        // sides of one clock change.
        let near = naive.addingTimeInterval(TimeInterval(-zone.secondsFromGMT(for: naive)))
        let before = zone.secondsFromGMT(for: near.addingTimeInterval(-86_400))
        let after = zone.secondsFromGMT(for: near.addingTimeInterval(86_400))
        // An instant reads the local time when the offset there is the one it was worked out with.
        let reads = [before, after]
            .map { (naive.addingTimeInterval(TimeInterval(-$0)), $0) }
            .filter { zone.secondsFromGMT(for: $0.0) == $0.1 }
            .map(\.0)
        if let first = reads.min() { return first }
        // No instant reads it: the clocks skipped it. The change lies
        // between the two candidates, and the ring is the instant of the change.
        var low = naive.addingTimeInterval(TimeInterval(-max(before, after)))
        var high = naive.addingTimeInterval(TimeInterval(-min(before, after)))
        let old = zone.secondsFromGMT(for: low)
        guard zone.secondsFromGMT(for: high) != old else { return nil }
        while high.timeIntervalSince(low) > 1 {
            let middle = low.addingTimeInterval((high.timeIntervalSince(low) / 2).rounded(.down))
            if zone.secondsFromGMT(for: middle) == old { low = middle } else { high = middle }
        }
        return high
    }

    /// The local day a wall-clock ring belongs to: the day whose hour:minute
    /// resolves to it. That is the day the ring reads, except for a time
    /// the clocks skipped across midnight, which rings on the day after its
    /// own (23:30 in Nuuk when 23:00 becomes 00:00).
    func day(of ring: Date, in zone: TimeZone) -> CivilDate {
        let own = CivilDate(ring, in: zone)
        if instant(of: own, in: zone) == ring { return own }
        let before = CivilDate(ring.addingTimeInterval(-1), in: zone)
        return instant(of: before, in: zone) == ring ? before : own
    }
}

/// What the phone sends to add or change a routine.
public struct RoutineDraft: Codable, Equatable, Sendable {
    public static let defaultLabel = "Alarm"
    public static let maxRoutines = 50

    public var label: String
    public var hour: Int
    public var minute: Int
    public var days: [Int]
    public var enabled: Bool
    public var snoozeMinutes: Int
    public var steps: [RoutineStep]
    public var repeatMode: RoutineRepeat
    public var every: Int
    public var unit: RoutineUnit
    public var startsOn: String?
    /// The ranges, sent whole. Nil sends none, and abera.tech keeps its own:
    /// a draft queued by a build before exceptions erases nothing.
    public var exceptions: [RoutineException]?

    enum CodingKeys: String, CodingKey {
        case label, hour, minute, days, enabled, snoozeMinutes, steps, every, unit, startsOn, exceptions
        case repeatMode = "repeat"
    }

    public init(
        label: String = RoutineDraft.defaultLabel, hour: Int, minute: Int, days: [Int] = [], enabled: Bool = true,
        snoozeMinutes: Int = 9, steps: [RoutineStep] = [], repeatMode: RoutineRepeat = .weekdays, every: Int = 1,
        unit: RoutineUnit = .weeks, startsOn: String? = nil, exceptions: [RoutineException]? = nil
    ) {
        self.exceptions = exceptions
        self.label = label
        self.hour = hour
        self.minute = minute
        self.days = days
        self.enabled = enabled
        self.snoozeMinutes = snoozeMinutes
        self.steps = steps
        self.repeatMode = repeatMode
        self.every = every
        self.unit = unit
        self.startsOn = startsOn
    }

    /// A draft queued by a build before steps decodes with none. One queued
    /// by a build before intervals decodes as weekdays every week.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = try container.decode(String.self, forKey: .label)
        hour = try container.decode(Int.self, forKey: .hour)
        minute = try container.decode(Int.self, forKey: .minute)
        days = try container.decodeIfPresent([Int].self, forKey: .days) ?? []
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        snoozeMinutes = try container.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 9
        steps = try container.decodeIfPresent([RoutineStep].self, forKey: .steps) ?? []
        repeatMode = (try? container.decodeIfPresent(RoutineRepeat.self, forKey: .repeatMode)) ?? .weekdays
        every = (try? container.decodeIfPresent(Int.self, forKey: .every)) ?? 1
        unit = (try? container.decodeIfPresent(RoutineUnit.self, forKey: .unit)) ?? .weeks
        startsOn = try? container.decodeIfPresent(String.self, forKey: .startsOn)
        exceptions = try? container.decodeIfPresent([RoutineException].self, forKey: .exceptions)
    }

    /// The label as sent: trimmed, and "Alarm" when empty.
    public var sentLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultLabel : trimmed
    }

    /// The same bounds the server checks. Empty when the draft can be sent.
    public var problems: [String] {
        var problems: [String] = []
        if sentLabel.count > 60 { problems.append("The label is longer than 60 characters.") }
        if !(0...23).contains(hour) || !(0...59).contains(minute) { problems.append("Choose a time.") }
        if days.contains(where: { !(1...7).contains($0) }) { problems.append("Choose days from Monday to Sunday.") }
        if !(1...30).contains(snoozeMinutes) { problems.append("Snooze must be 1 to 30 minutes.") }
        problems += repeatProblems
        problems += RoutineStep.problems(steps)
        problems += RoutineException.problems(exceptions ?? [], for: body.schedule)
        let ids = Set(steps.map(\.id))
        if (exceptions ?? []).contains(where: { $0.stepID.map { !ids.contains($0) } ?? false }) {
            problems.append("A change names a step the alarm no longer has.")
        }
        return problems
    }

    /// What is wrong with the repeat, by the rules abera.tech checks.
    public var repeatProblems: [String] {
        var problems: [String] = []
        if !(1...RoutineUnit.maxEvery).contains(every) {
            problems.append("Repeat every 1 to \(RoutineUnit.maxEvery).")
        }
        let started = startsOn.flatMap { CivilDate(iso: $0) } != nil
        switch repeatMode {
        case .weekdays:
            if unit != .weeks { problems.append("An alarm on days of the week repeats in weeks.") }
            if every > 1 {
                if days.isEmpty { problems.append("Choose the days it rings on.") }
                if !started { problems.append("Choose the date it starts on.") }
            }
        case .interval:
            if !days.isEmpty { problems.append("An alarm that repeats by interval has no days of the week.") }
            if !started { problems.append("Choose the date it starts on.") }
        }
        return problems
    }

    /// The body the server expects: the label trimmed, the days unique and
    /// sorted, and no start date on weekdays every week.
    var body: RoutineDraft {
        var body = self
        body.label = sentLabel
        body.days = Array(Set(days)).sorted()
        body.steps = steps.map(\.sent)
        if repeatMode == .weekdays, every == 1 { body.startsOn = nil }
        body.exceptions = exceptions?.sorted { $0.from < $1.from }
        return body
    }

    /// The schedule the draft would ring on.
    public var schedule: RoutineSchedule {
        Routine(
            id: UUID(), label: label, hour: hour, minute: minute, days: days, repeatMode: repeatMode, every: every,
            unit: unit, startsOn: startsOn
        ).schedule
    }
}

/// A routine change made on the phone that abera.tech has not taken yet.
public enum RoutineChange: Codable, Equatable, Sendable {
    /// A new routine, under an id the phone made until abera.tech gives its own.
    case create(local: UUID, draft: RoutineDraft)
    case update(id: UUID, draft: RoutineDraft)
    case delete(id: UUID)
    /// Undo of a delete: abera.tech brings the routine back under its own
    /// id, with its steps, delays, outcomes and check-offs. A server that
    /// no longer holds it, or one from before the restore route, gets the
    /// draft as a new routine. Until 2026-12-19 Undo always made a new
    /// routine, and that day's delay was gone (build 408).
    case restore(id: UUID, draft: RoutineDraft)

    /// The routine it changes: the phone's own id for one not yet sent.
    public var id: UUID {
        switch self {
        case .create(let local, _): local
        case .update(let id, _), .delete(let id), .restore(let id, _): id
        }
    }

    /// The same change, naming a routine by abera.tech's id once it has one.
    func renaming(_ ids: [UUID: UUID]) -> RoutineChange {
        switch self {
        case .create: self
        case .update(let id, let draft): .update(id: ids[id] ?? id, draft: draft)
        case .delete(let id): .delete(id: ids[id] ?? id)
        case .restore(let id, let draft): .restore(id: ids[id] ?? id, draft: draft)
        }
    }

    /// The fewest changes that leave abera.tech where these would. An edit
    /// to a routine not yet sent folds into its creation, a delete of one
    /// cancels it, and only the last edit of a routine is kept.
    public static func coalesce(_ changes: [RoutineChange]) -> [RoutineChange] {
        var out: [RoutineChange] = []
        for change in changes {
            let created = out.firstIndex { if case .create(change.id, _) = $0 { true } else { false } }
            switch change {
            case .create:
                out.append(change)
            case .update(let id, let draft):
                if let created {
                    out[created] = .create(local: id, draft: draft)
                } else {
                    out.removeAll { if case .update(id, _) = $0 { true } else { false } }
                    out.append(change)
                }
            case .delete(let id):
                if let created {
                    out.remove(at: created)
                } else {
                    out.removeAll { if case .update(id, _) = $0 { true } else { false } }
                    out.append(change)
                }
            case .restore(let id, let draft):
                if let created {
                    // Deleted and brought back before it was ever sent.
                    out[created] = .create(local: id, draft: draft)
                } else if let deleted = out.firstIndex(where: { if case .delete(id) = $0 { true } else { false } }) {
                    // A delete still waiting cancels out: nothing to send.
                    out.remove(at: deleted)
                } else {
                    out.append(change)
                }
            }
        }
        return out
    }

    /// The state as it will be once abera.tech has taken these changes.
    public static func overlay(_ state: AlertsState, _ changes: [RoutineChange]) -> AlertsState {
        guard !changes.isEmpty else { return state }
        var state = state
        for change in changes {
            switch change {
            case .restore(let id, let draft) where !state.routines.contains(where: { $0.id == id }):
                let body = draft.body
                state.routines.append(
                    Routine(
                        id: id, label: body.label, hour: body.hour, minute: body.minute, days: body.days,
                        enabled: body.enabled, snoozeMinutes: body.snoozeMinutes, steps: body.steps,
                        repeatMode: body.repeatMode, every: body.every, unit: body.unit, startsOn: body.startsOn,
                        exceptions: body.exceptions ?? []))
            case .restore:
                continue
            case .create(let local, let draft):
                let body = draft.body
                var made = Routine(
                    id: local, label: body.label, hour: body.hour, minute: body.minute, days: body.days,
                    enabled: body.enabled, snoozeMinutes: body.snoozeMinutes, steps: body.steps,
                    repeatMode: body.repeatMode, every: body.every, unit: body.unit, startsOn: body.startsOn,
                    exceptions: body.exceptions ?? [])
                // Made on this phone and not yet on abera.tech: none of its
                // rings has come. The sync that lists it sets the time.
                made.madeAt = .distantFuture
                state.routines.append(made)
            case .update(let id, let draft):
                guard let index = state.routines.firstIndex(where: { $0.id == id }) else { continue }
                let body = draft.body
                state.routines[index].label = body.label
                state.routines[index].hour = body.hour
                state.routines[index].minute = body.minute
                state.routines[index].days = body.days
                state.routines[index].enabled = body.enabled
                state.routines[index].snoozeMinutes = body.snoozeMinutes
                state.routines[index].steps = body.steps
                state.routines[index].repeatMode = body.repeatMode
                state.routines[index].every = body.every
                state.routines[index].unit = body.unit
                state.routines[index].startsOn = body.startsOn
                if let exceptions = body.exceptions { state.routines[index].exceptions = exceptions }
                // Saved again when abera.tech takes it: a ring-once routine rings after that.
                state.routines[index].updatedAt = nil
            case .delete(let id):
                state.routines.removeAll { $0.id == id }
            }
        }
        state.routines.sort { ($0.hour, $0.minute, $0.label) < ($1.hour, $1.minute, $1.label) }
        return state
    }
}
