import Foundation
import Testing

@testable import AberaCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The iPhone pass of the 5e6aae7 build (17 Dec 2026): a removal left to
/// its Undo timer ran in a cancelled task, never reached abera.tech, and
/// the list said "No connection to abera.tech."
struct CancelledRequestTests {
    struct Cancelling: HTTPTransport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw CancellationError() }
    }

    @Test func a_cancelled_request_is_not_called_no_connection() async {
        let client = AberaClient(session: ClientTests.session, transport: Cancelling())
        await #expect(throws: APIError.cancelled) { try await client.requests() }
        #expect(APIError.cancelled.message == "The app stopped the request before abera.tech answered. Try again.")
    }

    @Test func the_demo_server_refuses_a_request_from_a_cancelled_task() async throws {
        let server = FakeAberaServer(token: "abt_token", requests: [RequestItem(id: "r1", title: "Rake")])
        let client = ClientTests.client(server)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await client.removeRequest(id: "r1")
        }
        await #expect(throws: APIError.cancelled) { try await task.value }
        #expect(try await client.requests().map(\.id) == ["r1"])
        #expect(await server.calls == ["GET /api/app/requests"])
    }
}
