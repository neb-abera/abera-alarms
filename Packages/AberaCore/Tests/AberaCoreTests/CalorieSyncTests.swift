import Foundation
import Testing

@testable import AberaCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Apple Health's food reaches abera.tech/fitness: a total for each finished
/// day, and today only once it has ended. The numbers are invented.
struct CalorieSyncTests {
    static let calendar = WeightSyncTests.newYork

    struct Rig {
        let server: FakeAberaServer
        let health: MemoryFood
        let sync: CalorieSync
    }

    /// It is 21 November 2026, 12:00 in New York.
    static func rig(_ days: [FoodDay], role: Session.Role = .owner) async -> Rig {
        let server = FakeAberaServer(token: "abt_owner", name: "Neb", role: role)
        let credentials = MemoryCredentials(
            Session(server: Session.production, token: "abt_owner", name: "Neb", role: role))
        let health = MemoryFood(days)
        let sync = CalorieSync(
            credentials: credentials, transport: server, reader: health, documents: MemoryDocuments(),
            now: { WeightSyncTests.noon }, calendar: calendar)
        return Rig(server: server, health: health, sync: sync)
    }

    static func food(day: Int, _ kilocalories: Double, month: Int = 11) -> FoodDay {
        FoodDay(date: WeightSyncTests.at(day: day, hour: 0, month: month), kilocalories: kilocalories)
    }

    @Test func each_finished_day_is_sent_and_today_waits_until_it_ends() async {
        let rig = await Self.rig([Self.food(day: 21, 640), Self.food(day: 20, 2100.4), Self.food(day: 19, 1990.6)])

        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 2, unchanged: 0)))

        #expect(await rig.server.food == ["2026-11-19": 1991, "2026-11-20": 2100])
        #expect(await rig.server.calls == ["POST /api/app/health/calories"])
        #expect(await rig.server.foodReports.isEmpty)
    }

    @Test func the_same_days_are_not_sent_again_and_a_food_added_to_an_old_day_is() async {
        let rig = await Self.rig([Self.food(day: 19, 2000), Self.food(day: 20, 2100)])
        _ = await rig.sync.run()

        #expect(await rig.sync.run() == .alreadySent)
        // The food's report is filed under its own name, never as a weigh-in.
        #expect(await rig.server.foodReports == ["Up to date with abera.tech."])
        #expect(await rig.server.healthReports.isEmpty)

        await rig.health.set([Self.food(day: 19, 2000), Self.food(day: 20, 2350)])
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 1)))
        #expect(await rig.server.food["2026-11-20"] == 2350)
    }

    @Test func a_day_without_food_over_thirty_days_old_or_past_belief_is_left_out() async {
        let rig = await Self.rig([
            Self.food(day: 20, 1900, month: 10), Self.food(day: 17, 0), Self.food(day: 18, 90_000),
            Self.food(day: 20, 2100),
        ])
        _ = await rig.sync.run()
        #expect(await rig.server.food == ["2026-11-20": 2100])
    }

    @Test func no_food_says_so_and_names_the_setting() async {
        let rig = await Self.rig([Self.food(day: 21, 640)])
        let outcome = await rig.sync.run()
        #expect(outcome.message.hasPrefix("No food in Apple Health in the last 30 days."))
        #expect(await rig.server.foodReports == [outcome.message])
    }

    @Test func a_read_a_locked_phone_refuses_is_reported_and_the_next_run_sends() async {
        let rig = await Self.rig([Self.food(day: 20, 2100)])
        await rig.health.fail("Protected health data is inaccessible")
        #expect(await rig.sync.run() == .unreadable("Protected health data is inaccessible"))
        #expect(await rig.server.foodReports.count == 1)

        await rig.health.fail(nil)
        #expect(await rig.sync.run() == .sent(HealthUploadResult(saved: 1, unchanged: 0)))
    }

    @Test func a_household_phone_sends_no_food() async {
        let rig = await Self.rig([Self.food(day: 20, 2100)], role: .household)
        #expect(await rig.sync.run() == .notOwner)
        #expect(await rig.server.calls.isEmpty)
    }

    @Test func the_two_syncs_keep_what_they_sent_apart() async {
        let server = FakeAberaServer(token: "abt_owner", name: "Neb", role: .owner)
        let credentials = MemoryCredentials(WeightSyncTests.owner)
        let documents = MemoryDocuments()
        let weights = WeightSync(
            credentials: credentials, transport: server,
            reader: MemoryWeights([WeightSample(date: WeightSyncTests.at(day: 20, hour: 7), kilograms: 77.1)]),
            documents: documents, now: { WeightSyncTests.noon }, calendar: Self.calendar)
        let food = CalorieSync(
            credentials: credentials, transport: server, reader: MemoryFood([Self.food(day: 20, 2100)]),
            documents: documents, now: { WeightSyncTests.noon }, calendar: Self.calendar)

        _ = await weights.run()
        #expect(await food.lastSent() == nil)
        _ = await food.run()
        #expect(await food.lastSent() == WeightSyncTests.noon)
        #expect(await weights.run() == .alreadySent)
        #expect(await food.run() == .alreadySent)
    }

    @Test func the_fake_server_refuses_empty_food_a_household_phone_and_an_unknown_report() async throws {
        let owner = FakeAberaServer(token: "abt_owner", name: "Neb", role: .owner)
        let household = FakeAberaServer(token: "abt_owner", name: "Heb", role: .household)
        for (server, path, body, status) in [
            (owner, "health/calories", #"{"days":[]}"#, 400),
            (owner, "health/status", #"{"outcome":"x","kind":"steps"}"#, 400),
            (household, "health/calories", #"{"days":[{"date":"2026-11-20","kcal":2100}]}"#, 403),
        ] {
            var request = URLRequest(url: Session.production.appendingPathComponent("api/app/\(path)"))
            request.httpMethod = "POST"
            request.setValue("Bearer abt_owner", forHTTPHeaderField: "Authorization")
            request.httpBody = Data(body.utf8)
            #expect(try await server.send(request).1.statusCode == status)
        }
    }
}
