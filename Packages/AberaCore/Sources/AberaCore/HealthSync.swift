import Foundation

/// What abera.tech did with an upload.
public struct HealthUploadResult: Codable, Equatable, Sendable {
    public let saved: Int
    public let unchanged: Int

    public init(saved: Int, unchanged: Int) {
        self.saved = saved
        self.unchanged = unchanged
    }
}

/// One kind of Apple Health reading and where it goes. The weigh-ins and
/// the food differ by this value alone.
struct HealthFeed<Day: Codable & Equatable & Sendable>: Sendable {
    /// The name abera.tech files a report under, nil for the weigh-ins.
    let kind: String?
    /// The file that holds what was last sent.
    let document: String
    /// What to say when Apple Health gave nothing.
    let nothing: String
    /// The days to send, oldest first, from `since` as of `now`.
    let read: @Sendable (_ since: Date, _ now: Date, _ calendar: Calendar) async throws -> [Day]
    let upload: @Sendable (AberaClient, [Day]) async throws(APIError) -> HealthUploadResult
}

/// What a run did.
public enum HealthOutcome: Equatable, Sendable {
    case notSignedIn
    /// Signed in as someone other than the owner.
    case notOwner
    /// Apple Health gave nothing: no readings, or no permission. iOS does
    /// not tell an app which.
    case nothingToSend(String)
    /// Apple Health refused the read and said why.
    case unreadable(String)
    /// The same days and values as the last run.
    case alreadySent
    case sent(HealthUploadResult)
    case failed(APIError)

    /// What the Me tab says.
    public var message: String {
        switch self {
        case .notSignedIn: "Sign in to send Apple Health."
        case .notOwner: "Apple Health goes up from Neb's phone."
        case .nothingToSend(let why): why
        case .unreadable(let reason): "Apple Health could not be read: \(reason)"
        case .alreadySent: "Up to date with abera.tech."
        case .sent(let result): "Sent to abera.tech: \(result.saved) new, \(result.unchanged) already there."
        case .failed(let error): error.message
        }
    }
}

/// Sends one kind of Apple Health reading to abera.tech/fitness.
///
/// Apple Health has no server API, so the phone reads it and sends it.
/// Each run sends the last 30 days. abera.tech stores a day once and
/// answers a repeat with nothing changed. A run that would send exactly
/// what the last one sent stops before the network. Only the owner sends: a
/// household member's phone reads his fitness and never writes it.
public actor HealthSync<Day: Codable & Equatable & Sendable> {
    public typealias Outcome = HealthOutcome
    public static var days: Int { 30 }

    let feed: HealthFeed<Day>
    let credentials: any CredentialStore
    let transport: any HTTPTransport
    let documents: any DocumentStore
    let now: @Sendable () -> Date
    let calendar: Calendar

    init(
        feed: HealthFeed<Day>, credentials: any CredentialStore, transport: any HTTPTransport,
        documents: any DocumentStore, now: @escaping @Sendable () -> Date, calendar: Calendar
    ) {
        self.feed = feed
        self.credentials = credentials
        self.transport = transport
        self.documents = documents
        self.now = now
        self.calendar = calendar
    }

    private var sentDocument: String { "\(feed.document).json" }
    private var sentAtDocument: String { "\(feed.document)-at.txt" }

    /// When abera.tech last took an upload from this phone; nil before the
    /// first. The Me tab shows it, since "Up to date" alone did not say
    /// how old the last upload was (build 56, 15 Dec 2026).
    public func lastSent() async -> Date? {
        guard let data = try? await documents.load(sentAtDocument) else { return nil }
        return ISO8601DateFormatter().date(from: String(decoding: data, as: UTF8.self))
    }

    /// Sends, then tells abera.tech what a run that uploaded nothing found.
    /// An upload is its own report. Until 2026-12-09 a run that sent nothing
    /// left no trace on the server: the phone sent nothing after
    /// 21 November, and nobody saw it for 18 days.
    @discardableResult
    public func run() async -> HealthOutcome {
        guard let session = try? await credentials.load() else { return .notSignedIn }
        guard session.role == .owner else { return .notOwner }
        let client = AberaClient(session: session, transport: transport)
        let outcome = await send(client)
        switch outcome {
        case .sent, .notSignedIn, .notOwner, .failed(.unauthorized), .failed(.forbidden):
            break
        default:
            try? await client.reportHealth(outcome.message, kind: feed.kind)
        }
        return outcome
    }

    private func send(_ client: AberaClient) async -> HealthOutcome {
        let now = now()
        let since = calendar.date(byAdding: .day, value: -Self.days, to: calendar.startOfDay(for: now)) ?? now
        let days: [Day]
        do {
            days = try await feed.read(since, now, calendar)
        } catch {
            return .unreadable(String(describing: error))
        }
        guard !days.isEmpty else { return .nothingToSend(feed.nothing) }

        // Sorted keys: the encoder's key order is not fixed, and this is compared byte for byte.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = try? encoder.encode(days)
        if let body, let last = try? await documents.load(sentDocument), last == body { return .alreadySent }

        do {
            let result = try await feed.upload(client, days)
            if let body { try? await documents.save(body, as: sentDocument) }
            let stamp = ISO8601DateFormatter().string(from: now)
            try? await documents.save(Data(stamp.utf8), as: sentAtDocument)
            return .sent(result)
        } catch {
            return .failed(error)
        }
    }

    /// The day in the calendar's zone, as abera.tech names it.
    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
