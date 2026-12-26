import Foundation

/// One weigh-in as Apple Health holds it.
public struct WeightSample: Equatable, Sendable {
    public let date: Date
    public let kilograms: Double
    /// Body fat in percent, from a scale that writes it with the weight,
    /// such as the Withings Body Comp (2026-12-12). Nil for a typed weigh-in.
    public let bodyFatPercent: Double?

    public init(date: Date, kilograms: Double, bodyFatPercent: Double? = nil) {
        self.date = date
        self.kilograms = kilograms
        self.bodyFatPercent = bodyFatPercent
    }
}

/// One day's weigh-in, as abera.tech keeps them: the day in the phone's zone.
/// A day without body fat encodes no key, so its bytes match an upload
/// made before body fat was sent.
public struct DailyWeight: Codable, Equatable, Sendable {
    public let date: String
    public let weightKg: Double
    public let bodyFatPercent: Double?

    public init(date: String, weightKg: Double, bodyFatPercent: Double? = nil) {
        self.date = date
        self.weightKg = weightKg
        self.bodyFatPercent = bodyFatPercent
    }
}

/// What abera.tech did with an upload.
public struct WeightUploadResult: Codable, Equatable, Sendable {
    public let saved: Int
    public let unchanged: Int

    public init(saved: Int, unchanged: Int) {
        self.saved = saved
        self.unchanged = unchanged
    }
}

/// Sends Apple Health's weigh-ins to abera.tech/fitness, from Neb's phone.
///
/// Neb logs his weight in Lose It, which writes it to Apple Health and
/// sends nothing to Garmin. Apple Health has no server API, so the phone
/// reads it and sends it (2026-11-21).
///
/// Each run sends the last 30 days, one weigh-in a day: the last of the
/// day in the phone's zone. abera.tech stores a day once and answers a
/// repeat with nothing changed. A run that would send exactly what the
/// last one sent stops before the network. Only the owner sends: a
/// household member's phone reads his fitness and never writes it.
public actor WeightSync {
    public static let days = 30
    static let sentDocument = "weights-sent.json"
    static let sentAtDocument = "weights-sent-at.txt"

    let credentials: any CredentialStore
    let transport: any HTTPTransport
    let reader: any WeightReading
    let documents: any DocumentStore
    let now: @Sendable () -> Date
    let calendar: Calendar

    public init(
        credentials: any CredentialStore,
        transport: any HTTPTransport,
        reader: any WeightReading,
        documents: any DocumentStore,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.credentials = credentials
        self.transport = transport
        self.reader = reader
        self.documents = documents
        self.now = now
        self.calendar = calendar
    }

    public enum Outcome: Equatable, Sendable {
        case notSignedIn
        /// Signed in as someone other than the owner.
        case notOwner
        /// Apple Health gave nothing: no weigh-ins, or no permission. iOS
        /// does not tell an app which.
        case nothingToSend
        /// Apple Health refused the read and said why.
        case unreadable(String)
        /// The same days and weights as the last run.
        case alreadySent
        case sent(WeightUploadResult)
        case failed(APIError)

        /// What the Me tab says.
        public var message: String {
            switch self {
            case .notSignedIn: "Sign in to send weigh-ins."
            case .notOwner: "Weigh-ins go up from Neb's phone."
            case .nothingToSend:
                "No weigh-ins in Apple Health in the last 30 days. If Lose It holds some, allow Health access: Settings > Privacy & Security > Health > aberaTech."
            case .unreadable(let reason): "Apple Health could not be read: \(reason)"
            case .alreadySent: "Up to date with abera.tech."
            case .sent(let result): "Sent to abera.tech: \(result.saved) new, \(result.unchanged) already there."
            case .failed(let error): error.message
            }
        }
    }

    /// When abera.tech last took an upload from this phone; nil before the
    /// first. The Me tab shows it, since "Up to date" alone did not say
    /// how old the last upload was (build 56, 15 Dec 2026).
    public func lastSent() async -> Date? {
        guard let data = try? await documents.load(Self.sentAtDocument) else { return nil }
        return ISO8601DateFormatter().date(from: String(decoding: data, as: UTF8.self))
    }

    /// Sends, then tells abera.tech what a run that uploaded nothing found.
    /// An upload is its own report. Until 2026-12-09 a run that sent nothing
    /// left no trace on the server: the phone sent nothing after
    /// 21 November, and nobody saw it for 18 days.
    @discardableResult
    public func run() async -> Outcome {
        guard let session = try? await credentials.load() else { return .notSignedIn }
        guard session.role == .owner else { return .notOwner }
        let outcome = await send(session)
        switch outcome {
        case .sent, .notSignedIn, .notOwner, .failed(.unauthorized), .failed(.forbidden):
            break
        default:
            try? await AberaClient(session: session, transport: transport).reportHealth(outcome.message)
        }
        return outcome
    }

    private func send(_ session: Session) async -> Outcome {
        let since = calendar.date(byAdding: .day, value: -Self.days, to: calendar.startOfDay(for: now())) ?? now()
        let samples: [WeightSample]
        do {
            samples = try await reader.samples(since: since)
        } catch {
            return .unreadable(String(describing: error))
        }
        let weights = Self.daily(samples, calendar: calendar)
        guard !weights.isEmpty else { return .nothingToSend }

        // Sorted keys: the encoder's key order is not fixed, and this is compared byte for byte.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = try? encoder.encode(weights)
        if let body, let last = try? await documents.load(Self.sentDocument), last == body { return .alreadySent }

        do {
            let result = try await AberaClient(session: session, transport: transport).uploadWeights(weights)
            if let body { try? await documents.save(body, as: Self.sentDocument) }
            let stamp = ISO8601DateFormatter().string(from: now())
            try? await documents.save(Data(stamp.utf8), as: Self.sentAtDocument)
            return .sent(result)
        } catch {
            return .failed(error)
        }
    }

    /// One weigh-in a day, the last of the day in the calendar's zone, oldest
    /// first. Body fat is the day's last reading that has one: Lose It may
    /// copy the scale's weight into Health later, without the body fat. A
    /// sample abera.tech would refuse is left out, so one bad reading does
    /// not stop the rest.
    static func daily(_ samples: [WeightSample], calendar: Calendar) -> [DailyWeight] {
        var last: [String: WeightSample] = [:]
        var fat: [String: WeightSample] = [:]
        for sample in samples where sample.kilograms > 30 && sample.kilograms <= 250 {
            let day = dayString(sample.date, calendar: calendar)
            if last[day].map({ $0.date < sample.date }) ?? true { last[day] = sample }
            if let percent = sample.bodyFatPercent, percent >= 2, percent <= 60,
                fat[day].map({ $0.date < sample.date }) ?? true
            {
                fat[day] = sample
            }
        }
        return last.keys.sorted().map { day in
            DailyWeight(
                date: day, weightKg: (last[day]!.kilograms * 1000).rounded() / 1000,
                bodyFatPercent: fat[day]?.bodyFatPercent.map { ($0 * 10).rounded() / 10 })
        }
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
