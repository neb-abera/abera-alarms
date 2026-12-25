import Foundation
import Testing

@testable import AberaCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The defects the full test pass of build 56 found (15 Dec 2026), each
/// written as a test before its fix.
struct BuildFiftySixTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func day(_ text: String) -> Date { DayText.wire.date(from: text)! }

    // MARK: Dates carry their year

    @Test func a_date_shows_its_year() {
        #expect(DayText.display("2028-12-31") == "Sun 31 Dec 2028")
        #expect(DayText.display("2031-12-14") == "Sun 14 Dec 2031")
    }

    @Test func a_time_stamp_reads_as_the_dates_do() {
        let utc = TimeZone(identifier: "UTC")!
        let date = Self.utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 21, minute: 14))!
        #expect(DayText.stamp(date, zone: utc) == "Tue 15 Dec 2026 21:14")
    }

    @Test func a_date_that_is_not_a_date_shows_as_sent() {
        #expect(DayText.display("soon") == "soon")
    }

    @Test func a_due_date_before_today_is_past_and_today_is_not() {
        let today = Self.day("2026-12-15")
        #expect(DayText.isPast("2026-12-12", today: today, calendar: Self.utc))
        #expect(!DayText.isPast("2026-12-15", today: today, calendar: Self.utc))
        #expect(!DayText.isPast("2027-01-02", today: today, calendar: Self.utc))
        #expect(!DayText.isPast("not a date", today: today, calendar: Self.utc))
    }

    @Test func an_open_request_past_its_due_date_is_overdue_and_a_finished_one_is_not() {
        let today = Self.day("2026-12-15")
        let open = RequestItem(id: "r1", title: "Rake", due: "2026-12-12")
        #expect(open.overdue(today: today, calendar: Self.utc))
        var done = open
        done.status = .done
        #expect(!done.overdue(today: today, calendar: Self.utc))
        #expect(!RequestItem(id: "r2", title: "No date").overdue(today: today, calendar: Self.utc))
    }

    // MARK: Each goal carries its own forecast date

    @Test func a_goal_reads_its_own_due_date_and_falls_back_to_the_summary() throws {
        let json = """
            {"dueOn":"2028-12-31","weight":[],"sections":[{"name":"Lifetime goal","goals":[
              {"label":"3200 m","unit":"s","lowerIsBetter":true,"dueOn":"2031-12-14","lifetime":true},
              {"label":"Bench Press","unit":"lb","lowerIsBetter":false}]}]}
            """
        let summary = try JSONDecoder().decode(FitnessSummary.self, from: Data(json.utf8))
        let goals = summary.sections[0].goals
        #expect(goals[0].forecastOn(summary) == "2031-12-14")
        #expect(goals[0].lifetime)
        #expect(goals[1].forecastOn(summary) == "2028-12-31")
        #expect(!goals[1].lifetime)
    }

    // MARK: Links are https

    @Test func a_link_must_be_https() {
        #expect(RequestInput(title: "Buy", link: "http://example.com").problem == "The link must start with https://.")
        #expect(RequestInput(title: "Buy", link: "https://example.com").problem == nil)
    }

    // MARK: A timeout says so

    struct TimingOut: HTTPTransport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.timedOut) }
    }

    @Test func a_timeout_is_not_called_no_connection() async {
        let client = AberaClient(session: ClientTests.session, transport: TimingOut())
        await #expect(throws: APIError.timedOut) { try await client.requests() }
        #expect(APIError.timedOut.message == "abera.tech did not answer within 20 seconds. Try again.")
    }

    @Test func the_demo_server_can_time_out_its_writes_and_fail_its_reads() async throws {
        let server = FakeAberaServer(token: "abt_token", requests: [RequestItem(id: "r1", title: "Rake")])
        let client = ClientTests.client(server)
        await server.setWritesTimeOut(true)
        await #expect(throws: APIError.timedOut) { try await client.addRequest(RequestInput(title: "Buy")) }
        #expect(try await client.requests().count == 1)
        await server.setReadsFail(true)
        await #expect(throws: APIError.unavailable) { try await client.fitness() }
        await #expect(throws: APIError.unavailable) { try await client.wishList() }
        #expect(try await client.requests().count == 1)
    }

    // MARK: When weigh-ins last went up

    @Test func a_sent_upload_records_when_and_a_repeat_keeps_that_time() async throws {
        let owner = Session(server: Session.production, token: "abt_token", name: "Neb", role: .owner)
        let server = FakeAberaServer(token: "abt_token", name: "Neb", role: .owner)
        let documents = MemoryDocuments()
        let clock = Clock(Self.day("2026-12-15").addingTimeInterval(3600))
        let sync = WeightSync(
            credentials: MemoryCredentials(owner), transport: server,
            reader: MemoryWeights([WeightSample(date: Self.day("2026-12-14"), kilograms: 77.1)]),
            documents: documents, now: { clock.now }, calendar: Self.utc)

        #expect(await sync.lastSent() == nil)
        _ = await sync.run()
        #expect(await sync.lastSent() == clock.now)

        let first = clock.now
        clock.now = first.addingTimeInterval(600)
        #expect(await sync.run() == .alreadySent)
        #expect(await sync.lastSent() == first)
    }

    final class Clock: @unchecked Sendable {
        var now: Date
        init(_ now: Date) { self.now = now }
    }
}
