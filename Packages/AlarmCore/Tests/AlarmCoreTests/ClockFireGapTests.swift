import Foundation
import Testing

@testable import AlarmCore

/// A wall-clock time the clocks skip rings at the first instant after the
/// gap, under the stamp of the time it was set for. A time the clocks pass
/// twice rings at the first pass. abera.tech resolves a local time the same
/// way. Until 2026-11-30 the phone asked `Calendar.nextDate`, which is right
/// only when the gap runs from one whole hour to the next inside one day:
/// it rang nothing in Nuuk and on Lord Howe Island, and 15 minutes late on
/// the Chatham Islands.
@Suite struct ClockFireGapTests {
    func at(_ text: String) -> Date { ServerDates.parse(text)! }

    func calendar(_ zone: String) -> Calendar { RoutineRingTests.calendar(zone) }

    func daily(_ hour: Int, _ minute: Int, days: [Int] = Array(1...7)) -> RoutineSchedule {
        RoutineSchedule(hour: hour, minute: minute, days: days, snoozeMinutes: 9)
    }

    /// The next `count` rings after `now`, each with its stamp.
    func rings(_ schedule: RoutineSchedule, after now: Date, _ count: Int, in calendar: Calendar) -> [String] {
        var out: [String] = []
        var after = now
        while out.count < count, let next = schedule.nextFire(after: after, calendar: calendar) {
            out.append(schedule.stamp(of: next, calendar: calendar) + " " + next.formatted(Date.ISO8601FormatStyle()))
            after = next
        }
        return out
    }

    // MARK: Gaps that are not a whole hour inside one day

    @Test func aTimeSkippedAcrossMidnightRingsAtTheNextTimeUnderItsOwnDay() {
        // Nuuk, 27 March 2027: 23:00 becomes 00:00 on the 28th.
        let nuuk = calendar("America/Nuuk")
        for days in [Array(1...7), [], [6]] {
            #expect(
                rings(daily(23, 30, days: days), after: at("2027-03-27T12:00:00Z"), 1, in: nuuk)
                    == ["2027-03-27T23:30 2027-03-28T01:00:00Z"], "days \(days)")
        }
        #expect(
            rings(daily(23, 30), after: at("2027-03-26T12:00:00Z"), 3, in: nuuk) == [
                "2027-03-26T23:30 2027-03-27T01:30:00Z", "2027-03-27T23:30 2027-03-28T01:00:00Z",
                "2027-03-28T23:30 2027-03-29T00:30:00Z",
            ])
        // The ring belongs to Saturday the 27th, so a Sunday alarm does not take it.
        #expect(
            rings(daily(23, 30, days: [7]), after: at("2027-03-27T12:00:00Z"), 1, in: nuuk)
                == ["2027-03-28T23:30 2027-03-29T00:30:00Z"])
    }

    @Test func aTimeInAHalfHourGapRingsWhenTheGapEnds() {
        // Lord Howe Island, 3 October 2027: 02:00 becomes 02:30.
        let lordHowe = calendar("Australia/Lord_Howe")
        #expect(
            rings(daily(2, 7), after: at("2027-10-01T16:00:00Z"), 2, in: lordHowe) == [
                "2027-10-03T02:07 2027-10-02T15:30:00Z", "2027-10-04T02:07 2027-10-03T15:07:00Z",
            ])
        // A time after the gap is not moved.
        #expect(
            rings(daily(2, 45), after: at("2027-10-02T12:00:00Z"), 1, in: lordHowe)
                == ["2027-10-03T02:45 2027-10-02T15:45:00Z"])
    }

    @Test func aTimeInAGapThatStartsOffTheHourRingsWhenTheGapEnds() {
        // Chatham Islands, 27 September 2026: 02:45 becomes 03:45.
        let chatham = calendar("Pacific/Chatham")
        #expect(
            rings(daily(3, 15), after: at("2026-09-26T00:00:00Z"), 2, in: chatham) == [
                "2026-09-27T03:15 2026-09-26T14:00:00Z", "2026-09-28T03:15 2026-09-27T13:30:00Z",
            ])
    }

    @Test func aTimePassedTwiceInAHalfHourOverlapRingsAtTheFirstPassOnly() {
        // Lord Howe Island, 2 April 2028: 02:00 becomes 01:30, so 01:45 comes twice.
        let lordHowe = calendar("Australia/Lord_Howe")
        #expect(
            rings(daily(1, 45), after: at("2028-04-01T00:00:00Z"), 2, in: lordHowe) == [
                "2028-04-02T01:45 2028-04-01T14:45:00Z", "2028-04-03T01:45 2028-04-02T15:15:00Z",
            ])
        // Between the two passes the next ring is tomorrow's.
        #expect(
            rings(daily(1, 45), after: at("2028-04-01T15:00:00Z"), 1, in: lordHowe)
                == ["2028-04-03T01:45 2028-04-02T15:15:00Z"])
    }

    // MARK: The ring of one date

    @Test func theRingOfADateIsThatDatesOrNone() throws {
        let lordHowe = calendar("Australia/Lord_Howe")
        let sunday = try #require(CivilDate(iso: "2027-10-03"))
        #expect(daily(2, 7).ring(on: sunday, calendar: lordHowe) == at("2027-10-02T15:30:00Z"))
        let nuuk = calendar("America/Nuuk")
        let saturday = try #require(CivilDate(iso: "2027-03-27"))
        #expect(daily(23, 30).ring(on: saturday, calendar: nuuk) == at("2027-03-28T01:00:00Z"))
        #expect(
            daily(23, 30).ring(on: try #require(CivilDate(iso: "2027-03-28")), calendar: nuuk)
                == at("2027-03-29T00:30:00Z"))
        // Every 3 weeks from 12 September: Sunday 3 October rings, and Monday 4 October is an off week.
        let every3 = RoutineSchedule(
            hour: 2, minute: 7, days: Array(1...7), snoozeMinutes: 9, repeatMode: .weekdays, every: 3, unit: .weeks,
            startsOn: "2027-09-12")
        #expect(
            rings(every3, after: at("2027-10-01T16:00:00Z"), 2, in: lordHowe) == [
                "2027-10-03T02:07 2027-10-02T15:30:00Z", "2027-10-18T02:07 2027-10-17T15:07:00Z",
            ])
        #expect(
            every3.lastFire(atOrBefore: at("2027-10-10T00:00:00Z"), calendar: lordHowe) == at("2027-10-02T15:30:00Z"))
    }

    // MARK: The stamp, the key, the steps, and a delay follow the nominal day

    @Test func aRingMovedPastMidnightByAGapKeepsItsDayInItsStampKeyAndSteps() {
        let nuuk = calendar("America/Nuuk")
        let id = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000ABCD")!
        let step = RoutineStep(
            id: UUID(uuidString: "0A1B2C3D-0000-4000-8000-000000000051")!, label: "Serum", offsetMinutes: 5,
            everyDays: 2, startsOn: "2027-03-27")
        var routine = Routine(id: id, label: "Night", hour: 23, minute: 30, days: Array(1...7), steps: [step])
        let ring = at("2027-03-28T01:00:00Z")
        let cycle = RoutineCycle.make(routine, at: ring, calendar: nuuk)
        #expect(cycle.stamp == "2027-03-27T23:30")
        #expect(cycle.key == "routine:0a1b2c3d-0000-4000-8000-00000000abcd:2027-03-27T23:30")
        // The step counts its days from the stamp's day, the 27th, as abera.tech does.
        #expect(cycle.steps.map(\.at) == [at("2027-03-28T01:05:00Z")])
        let next = RoutineCycle.make(routine, at: at("2027-03-29T00:30:00Z"), calendar: nuuk)
        #expect(next.stamp == "2027-03-28T23:30" && next.steps.isEmpty)
        // Stop within the window names the ring by its own day.
        #expect(
            RoutineRing.key(
                routineID: id, schedule: routine.schedule, stoppedAt: at("2027-03-28T01:10:00Z"), window: 3600,
                calendar: nuuk) == cycle.key)
        // A delay of that ring is found under its stamp and moves from the instant it rings.
        routine.delays = ["2027-03-27T23:30": 60]
        let moved = RoutineCycle.moved(
            routine, before: at("2027-03-28T12:00:00Z"), now: at("2027-03-28T01:30:00Z"), calendar: nuuk)
        #expect(moved.map(\.at) == [at("2027-03-28T02:00:00Z")])
        #expect(moved.first?.stamp == "2027-03-27T23:30")
    }

    // MARK: Whole-hour zones ring as they always did

    /// `clockFire` as it was until 2026-11-30: `Calendar.nextDate` with
    /// `.nextTime`, and a second try past the repeat of a time passed twice.
    func foundation(_ schedule: RoutineSchedule, after now: Date, calendar: Calendar) -> Date? {
        var best: Date?
        let weekdays: [Int?] = schedule.days.isEmpty ? [nil] : schedule.days.map { Optional($0) }
        for iso in weekdays {
            var components = DateComponents(hour: schedule.hour, minute: schedule.minute, second: 0)
            if let iso { components.weekday = iso % 7 + 1 }
            var after = now
            for _ in 0..<2 {
                guard
                    let next = calendar.nextDate(
                        after: after, matching: components, matchingPolicy: .nextTime, direction: .forward)
                else { break }
                let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute]
                let again =
                    calendar.dateComponents(fields, from: next)
                    == calendar.dateComponents(fields, from: next.addingTimeInterval(-3600))
                if again {
                    after = next
                    continue
                }
                if best == nil || next < best! { best = next }
                break
            }
        }
        return best
    }

    static let wholeHourZones = [
        "America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles",
        "America/Anchorage", "Pacific/Honolulu", "Europe/London", "Europe/Berlin", "Asia/Amman", "Asia/Tokyo",
        "Asia/Kolkata", "Australia/Sydney", "UTC",
    ]

    static let times: [(Int, Int)] = [
        (0, 0), (0, 30), (1, 0), (1, 30), (1, 59), (2, 0), (2, 30), (2, 59), (3, 0), (5, 30), (12, 0), (23, 30),
        (23, 59),
    ]

    static let dayLists: [[Int]] = [[], Array(1...7), [1, 2, 3, 4, 5], [6, 7], [7], [1, 3, 5]]

    @Test(arguments: wholeHourZones)
    func aWholeHourZoneRingsWhereFoundationRangForAYear(zone: String) {
        let calendar = calendar(zone)
        var compared = 0
        var differences: [String] = []
        for (hour, minute) in Self.times {
            for days in Self.dayLists {
                let schedule = daily(hour, minute, days: days)
                // 31 December 2025 to 2 January 2027, and each ring also asked from 20 minutes before it.
                var after = at("2025-12-31T00:00:00Z")
                let end = at("2027-01-02T00:00:00Z")
                while after < end {
                    let new = schedule.nextFire(after: after, calendar: calendar)
                    let old = foundation(schedule, after: after, calendar: calendar)
                    compared += 1
                    if new != old, differences.count < 5 {
                        differences.append(
                            "\(hour):\(minute) \(days) after \(after): \(String(describing: new)) not \(String(describing: old))"
                        )
                    }
                    guard let new else { break }
                    let probe = new.addingTimeInterval(-20 * 60)
                    if probe > after {
                        compared += 1
                        let late = schedule.nextFire(after: probe, calendar: calendar)
                        if late != foundation(schedule, after: probe, calendar: calendar), differences.count < 5 {
                            differences.append("\(hour):\(minute) \(days) from 20 minutes before \(new)")
                        }
                    }
                    after = new
                }
            }
        }
        #expect(differences.isEmpty, "\(zone): \(differences)")
        #expect(compared > 30_000, "\(zone): \(compared)")
    }

    // MARK: The rule itself, in every kind of zone

    @Test(arguments: [
        "America/New_York", "America/Nuuk", "Australia/Lord_Howe", "Pacific/Chatham", "Africa/Cairo",
        "America/Santiago", "Asia/Beirut", "America/St_Johns", "Asia/Kathmandu",
    ])
    func everyDayHasOneRingAtItsTimeOrAtTheEndOfAGap(zone: String) throws {
        let calendar = calendar(zone)
        let time = calendar.timeZone
        for (hour, minute) in Self.times {
            let schedule = daily(hour, minute)
            // From the last second of 31 December 2025 in the zone: the first ring is 1 January's.
            let newYear = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
            var after = newYear.addingTimeInterval(-1)
            var day = try #require(CivilDate(iso: "2025-12-31"))
            var count = 0
            while let ring = schedule.nextFire(after: after, calendar: calendar), count < 500 {
                count += 1
                #expect(ring > after)
                // One ring for each day, in order, under that day's stamp.
                day = try #require(day.adding(days: 1))
                let stamp = schedule.stamp(of: ring, calendar: calendar)
                #expect(stamp == day.iso + String(format: "T%02d:%02d", hour, minute), "\(zone) \(ring)")
                #expect(schedule.ring(on: day, calendar: calendar) == ring, "\(zone) \(stamp)")
                let read = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: ring)
                let exact =
                    read.hour == hour && read.minute == minute && read.day == day.day && read.month == day.month
                if exact {
                    // A time passed twice: this is the first pass, so no earlier instant reads the same.
                    let offset = time.secondsFromGMT(for: ring)
                    for shift in [1800, 3600, 7200]
                    where time.secondsFromGMT(for: ring.addingTimeInterval(-Double(shift))) == offset + shift {
                        Issue.record("\(zone) \(stamp) rang at its second pass")
                    }
                } else {
                    // A skipped time: the ring is the instant the clocks jump, and the
                    // time asked for lies between the last reading before the jump and
                    // the first after it.
                    let before = ring.addingTimeInterval(-1)
                    let was = time.secondsFromGMT(for: before)
                    let now = time.secondsFromGMT(for: ring)
                    #expect(was < now, "\(zone) \(stamp): no jump forward at the ring")
                    var utc = Calendar(identifier: .gregorian)
                    utc.timeZone = TimeZone(secondsFromGMT: 0)!
                    let asked = try #require(
                        utc.date(
                            from: DateComponents(
                                year: day.year, month: day.month, day: day.day, hour: hour, minute: minute)))
                    #expect(before.addingTimeInterval(Double(was)) < asked, "\(zone) \(stamp): not skipped")
                    #expect(asked < ring.addingTimeInterval(Double(now)), "\(zone) \(stamp): not skipped")
                }
                after = ring
            }
            #expect(count == 500)
        }
    }
}
