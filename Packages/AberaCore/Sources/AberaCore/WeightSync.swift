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

/// Sends Apple Health's weigh-ins to abera.tech/fitness, from Neb's phone.
///
/// Neb logs his weight in Lose It, which writes it to Apple Health and
/// sends nothing to Garmin. Each run sends one weigh-in a day: the last of
/// the day in the phone's zone (2026-11-21).
public typealias WeightSync = HealthSync<DailyWeight>

extension HealthSync where Day == DailyWeight {
    public init(
        credentials: any CredentialStore,
        transport: any HTTPTransport,
        reader: any WeightReading,
        documents: any DocumentStore,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.init(
            feed: HealthFeed(
                kind: nil,
                document: "weights-sent",
                nothing:
                    "No weigh-ins in Apple Health in the last 30 days. If Lose It holds some, allow Health access: Settings > Privacy & Security > Health > aberaTech.",
                read: { since, _, calendar in Self.daily(try await reader.samples(since: since), calendar: calendar) },
                upload: { client, days throws(APIError) in try await client.uploadWeights(days) }),
            credentials: credentials, transport: transport, documents: documents, now: now, calendar: calendar)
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
}
