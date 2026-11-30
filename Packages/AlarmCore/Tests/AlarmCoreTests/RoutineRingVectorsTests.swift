import Foundation
import Testing

@testable import AlarmCore

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// The rings of routine alarms against the golden vectors abera.tech tests
/// too. Resources/routine-ring-vectors.json is the same file, byte for byte,
/// as aberaTech.Server.Tests/Alerts/Golden/routine-ring-vectors.json in
/// aberaTech. Each vector was worked out from the written contract, by
/// neither side's code.
@Suite struct RoutineRingVectorsTests {
    /// The SHA-256 of the file. The server's test holds the same value.
    /// Change the file in both repositories and this with it.
    static let sha256 = "2e8564b13518f7d131cc051fdc0e097fc180a08a398985e08c17fe3dd8d48c88"

    static let id = UUID(uuidString: "0D8C6F1E-3F6E-4A53-9D53-8F1B2A7C4D10")!

    /// Vectors the phone does not meet. None since 2026-11-30. Five were
    /// listed from 2026-11-26: a time the clocks skip where the gap does
    /// not run from one whole hour to the next inside one day (23:00 to
    /// 00:00 in Nuuk, 02:00 to 02:30 on Lord Howe Island, 02:45 to 03:45 on
    /// the Chatham Islands). `clockFire` asked `Calendar.nextDate`, which
    /// rang nothing or 15 minutes late. It now resolves the local time
    /// itself (`RoutineSchedule.instant`). A name goes here only with the
    /// reason the phone cannot meet it, and leaves when it does.
    static let knownDifferences: Set<String> = []

    struct VectorFile: Decodable {
        var vectors: [Vector]
    }

    struct Vector: Decodable, Sendable, CustomTestStringConvertible {
        var name: String
        var zone: String
        var routine: Given
        var from: Date
        var until: Date
        var summary: String
        var rings: [Ring]

        var testDescription: String { name }
    }

    /// The fields of a routine a vector gives. `updatedAt` is left out of
    /// one saved long before its window.
    struct Given: Decodable, Sendable {
        var hour: Int
        var minute: Int
        var days: [Int]
        var `repeat`: RoutineRepeat
        var every: Int
        var unit: RoutineUnit
        var startsOn: String?
        var updatedAt: Date?
    }

    struct Ring: Decodable, Equatable, Sendable {
        var stamp: String
        var at: Date
    }

    static func bytes() throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: "routine-ring-vectors", withExtension: "json", subdirectory: "Resources")
                ?? Bundle.module.url(forResource: "routine-ring-vectors", withExtension: "json"))
        return try Data(contentsOf: url)
    }

    static let vectors: [Vector] = {
        guard let data = try? bytes(), let file = try? ServerDates.decoder().decode(VectorFile.self, from: data)
        else { return [] }
        return file.vectors
    }()

    /// Every ring from `from` to `until`, both ends included, and after the
    /// save. `nextFire` gives the first ring strictly after a time, so the
    /// walk starts a second before `from`, or at the save when that is
    /// later. Every ring is on a whole minute. A ring-once routine has one
    /// ring: the first after its save.
    static func rings(_ vector: Vector) throws -> [Ring] {
        let given = vector.routine
        let routine = Routine(
            id: id, label: "Alarm", hour: given.hour, minute: given.minute, days: given.days,
            updatedAt: given.updatedAt, repeatMode: given.repeat, every: given.every, unit: given.unit,
            startsOn: given.startsOn)
        let calendar = RoutineRingTests.calendar(vector.zone)
        let schedule = routine.schedule

        func ring(_ at: Date) -> Ring {
            let key = RoutineRing.key(routineID: id, schedule: schedule, ring: at, calendar: calendar)
            let cycle = RoutineCycle.make(routine, at: at, calendar: calendar)
            #expect(cycle.key == key)
            #expect(key.hasPrefix("routine:\(id.uuidString.lowercased()):"))
            return Ring(stamp: schedule.stamp(of: at, calendar: calendar), at: at)
        }

        if !routine.repeats {
            let saved = try #require(given.updatedAt)
            guard let at = routine.nextFire(after: saved, calendar: calendar), at >= vector.from, at <= vector.until
            else { return [] }
            return [ring(at)]
        }
        var found: [Ring] = []
        var after = vector.from.addingTimeInterval(-1)
        if let saved = given.updatedAt, saved > after { after = saved }
        while let at = routine.nextFire(after: after, calendar: calendar), at <= vector.until {
            try #require(at > after)
            found.append(ring(at))
            after = at
        }
        return found
    }

    func text(_ rings: [Ring]) -> [String] {
        rings.map { "\($0.stamp) \(Self.utc($0.at))" }
    }

    /// "2026-11-01T04:30:00Z", as the file writes an instant.
    static func utc(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle())
    }

    @Test func theFileIsTheOneTheServerTests() throws {
        let digest = SHA256.hash(data: try Self.bytes()).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.sha256)
        #expect(Self.vectors.count >= 50)
        #expect(Set(Self.vectors.map(\.name)).count == Self.vectors.count)
    }

    @Test(arguments: vectors)
    func nextFireListsExactlyTheRingsOfTheVector(_ vector: Vector) throws {
        let found = text(try Self.rings(vector))
        let listed = text(vector.rings)
        if Self.knownDifferences.contains(vector.name) {
            withKnownIssue("Calendar.nextDate does not ring at the next time that exists after this gap.") {
                #expect(found == listed)
            }
        } else {
            #expect(found == listed)
        }
    }

    @Test(arguments: vectors)
    func theSummaryIsTheTextOfTheVector(_ vector: Vector) {
        let given = vector.routine
        let text = Routine.repeatText(
            repeatMode: given.repeat, every: given.every, unit: given.unit, days: given.days)
        #expect(text == vector.summary)
    }
}
