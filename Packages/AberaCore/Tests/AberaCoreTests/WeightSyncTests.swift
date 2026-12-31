import Foundation
import Testing

@testable import AberaCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Apple Health's weigh-ins reach abera.tech/fitness: one a day, the last of
/// the day, sent with the paired token, and not sent twice.
struct WeightSyncTests {
    static let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// 21 November 2026, 12:00 in New York.
    static let noon = newYork.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 12))!

    static func at(day: Int, hour: Int, month: Int = 11) -> Date {
        newYork.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    struct Rig {
        let server: FakeAberaServer
        let health: MemoryWeights
        let documents: MemoryDocuments
        let sync: WeightSync
    }

    static let owner = Session(server: Session.production, token: "abt_owner", name: "Neb", role: .owner)

    static func rig(_ samples: [WeightSample], paired: Bool = true, role: Session.Role = .owner) async -> Rig {
        let server = FakeAberaServer(token: "abt_owner", name: "Neb", role: role)
        let credentials = MemoryCredentials()
        if paired {
            await credentials.save(Session(server: Session.production, token: "abt_owner", name: "Neb", role: role))
        }
        let health = MemoryWeights(samples)
        let documents = MemoryDocuments()
        let sync = WeightSync(
            credentials: credentials, transport: server, reader: health, documents: documents,
            now: { noon }, calendar: newYork)
        return Rig(server: server, health: health, documents: documents, sync: sync)
    }

    @Test func lose_it_weigh_ins_reach_abera_tech_once_a_day_with_the_last_of_each_day() async {
        // 170.6 lb on 19 November and 170.0 lb on 21 November, as Lose It
        // wrote them. The 21st also has an earlier 171.2 lb.
        let rig = await Self.rig([
            WeightSample(date: Self.at(day: 19, hour: 15), kilograms: 77.383),
            WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.656),
            WeightSample(date: Self.at(day: 21, hour: 7).addingTimeInterval(600), kilograms: 77.111),
        ])

        let outcome = await rig.sync.run()

        #expect(outcome == .sent(HealthUploadResult(saved: 2, unchanged: 0)))
        #expect(await rig.server.weights == ["2026-11-19": 77.383, "2026-11-21": 77.111])
        #expect(await rig.server.calls == ["POST /api/app/health/weights"])
    }

    @Test func the_same_weigh_ins_are_not_sent_again_and_a_new_one_is() async {
        let rig = await Self.rig([WeightSample(date: Self.at(day: 19, hour: 15), kilograms: 77.383)])
        _ = await rig.sync.run()

        #expect(await rig.sync.run() == .alreadySent)
        // Nothing uploaded, and abera.tech still hears the phone is alive.
        #expect(await rig.server.calls == ["POST /api/app/health/weights", "POST /api/app/health/status"])
        #expect(await rig.server.healthReports == ["Up to date with abera.tech."])

        await rig.health.add(WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.111))
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 1)))
    }

    @Test func a_weigh_in_older_than_thirty_days_or_implausible_is_left_out() async {
        let rig = await Self.rig([
            WeightSample(date: Self.at(day: 20, hour: 7, month: 10), kilograms: 78.0),
            WeightSample(date: Self.at(day: 20, hour: 7), kilograms: 7.7),
            WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.111),
        ])

        _ = await rig.sync.run()

        #expect(await rig.server.weights == ["2026-11-21": 77.111])
    }

    @Test func a_day_is_the_phones_day_and_not_utcs() {
        // 22:30 in New York on the 20th is 03:30 UTC on the 21st.
        let late = Self.newYork.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 22, minute: 30))!
        let daily = WeightSync.daily([WeightSample(date: late, kilograms: 77.0)], calendar: Self.newYork)
        #expect(daily == [DailyWeight(date: "2026-11-20", weightKg: 77.0)])
    }

    @Test func body_fat_is_the_days_last_scale_reading_even_after_a_later_weigh_in_without_one() {
        // The Withings scale writes 77.4 kg at 17.6% at 06:00. Lose It copies
        // the weight into Health at 06:05 with no body fat.
        let scale = Self.at(day: 21, hour: 6)
        let daily = WeightSync.daily(
            [
                WeightSample(date: scale, kilograms: 77.4, bodyFatPercent: 17.64),
                WeightSample(date: scale.addingTimeInterval(300), kilograms: 77.4),
                WeightSample(date: Self.at(day: 20, hour: 6), kilograms: 77.6, bodyFatPercent: 75),
            ], calendar: Self.newYork)
        #expect(
            daily == [
                DailyWeight(date: "2026-11-20", weightKg: 77.6),
                DailyWeight(date: "2026-11-21", weightKg: 77.4, bodyFatPercent: 17.6),
            ])
    }

    @Test func the_scales_body_fat_reaches_abera_tech_and_a_new_reading_on_a_sent_day_is_sent() async {
        let rig = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 6), kilograms: 77.4, bodyFatPercent: 17.6)])
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 0)))
        #expect(await rig.server.bodyFat == ["2026-11-21": 17.6])

        // The same weight with a new body fat is a change.
        await rig.health.add(WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.4, bodyFatPercent: 17.4))
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 0)))
        #expect(await rig.server.bodyFat == ["2026-11-21": 17.4])
    }

    @Test func the_fake_server_refuses_an_empty_upload_and_an_empty_report() async throws {
        let server = FakeAberaServer(token: "abt_owner", name: "Neb", role: .owner)
        for (path, body) in [("health/weights", #"{"weights":[]}"#), ("health/status", #"{"outcome":""}"#)] {
            var request = URLRequest(url: Session.production.appendingPathComponent("api/app/\(path)"))
            request.httpMethod = "POST"
            request.setValue("Bearer abt_owner", forHTTPHeaderField: "Authorization")
            request.httpBody = Data(body.utf8)
            #expect(try await server.send(request).1.statusCode == 400)
        }
    }

    @Test func a_day_without_body_fat_encodes_no_key() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let bytes = try encoder.encode(DailyWeight(date: "2026-11-21", weightKg: 77.1))
        #expect(String(decoding: bytes, as: UTF8.self) == #"{"date":"2026-11-21","weightKg":77.1}"#)
    }

    @Test func nothing_is_sent_without_a_session_from_a_household_phone_or_without_weigh_ins() async {
        let unpaired = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.1)], paired: false)
        #expect(await unpaired.sync.run() == .notSignedIn)
        #expect(await unpaired.server.calls.isEmpty)

        let household = await Self.rig(
            [WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.1)], role: .household)
        #expect(await household.sync.run() == .notOwner)
        #expect(await household.server.calls.isEmpty)

        let denied = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.1)])
        await denied.health.deny()
        #expect(await denied.sync.run().message.hasPrefix("No weigh-ins in Apple Health"))
        #expect(await denied.server.calls == ["POST /api/app/health/status"])
        #expect(await denied.server.healthReports.first?.hasPrefix("No weigh-ins in Apple Health") == true)
    }

    @Test func a_read_apple_health_refuses_says_why_and_the_next_run_sends() async {
        let rig = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.111)])
        await rig.health.fail("Protected health data is inaccessible")
        let refused = await rig.sync.run()
        #expect(refused == .unreadable("Protected health data is inaccessible"))
        #expect(refused.message == "Apple Health could not be read: Protected health data is inaccessible")
        #expect(
            await rig.server.healthReports == ["Apple Health could not be read: Protected health data is inaccessible"])
        #expect(await rig.server.weights.isEmpty)

        await rig.health.fail(nil)
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 0)))
    }

    @Test func a_failed_upload_is_tried_again_on_the_next_run() async {
        let rig = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.111)])
        await rig.server.setOffline(true)
        #expect(await rig.sync.run() == .failed(.offline))

        await rig.server.setOffline(false)
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 0)))

        await rig.server.revoke()
        await rig.health.add(WeightSample(date: Self.at(day: 20, hour: 7), kilograms: 77.3))
        #expect(await rig.sync.run() == .failed(.unauthorized))
        // A revoked token cannot report either, and does not try.
        #expect(await rig.server.calls.last == "POST /api/app/health/weights")
    }

    @Test func an_upload_is_its_own_report() async {
        let rig = await Self.rig([WeightSample(date: Self.at(day: 21, hour: 7), kilograms: 77.111)])
        _ = await rig.sync.run()
        #expect(await rig.server.healthReports.isEmpty)
    }
}
