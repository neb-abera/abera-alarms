import Foundation

/// One day's food as Apple Health totals it.
public struct FoodDay: Equatable, Sendable {
    /// A moment inside the day.
    public let date: Date
    public let kilocalories: Double

    public init(date: Date, kilocalories: Double) {
        self.date = date
        self.kilocalories = kilocalories
    }
}

/// One finished day's food, as abera.tech keeps it: the day in the phone's zone.
public struct DailyCalories: Codable, Equatable, Sendable {
    public let date: String
    public let kcal: Double

    public init(date: String, kcal: Double) {
        self.date = date
        self.kcal = kcal
    }
}

/// Sends each finished day's food from Apple Health to abera.tech/fitness.
///
/// Lose It writes each food it logs to Apple Health. abera.tech read them
/// from Lose It's export, which needs the dev box running (2026-12-30).
/// Today is left out until it ends, since a half-logged day reads as a
/// large deficit.
public typealias CalorieSync = HealthSync<DailyCalories>

extension HealthSync where Day == DailyCalories {
    public init(
        credentials: any CredentialStore,
        transport: any HTTPTransport,
        reader: any CalorieReading,
        documents: any DocumentStore,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.init(
            feed: HealthFeed(
                kind: "calories",
                document: "calories-sent",
                nothing:
                    "No food in Apple Health in the last 30 days. If Lose It holds some, allow Health access: Settings > Privacy & Security > Health > aberaTech.",
                read: { since, now, calendar in
                    let today = calendar.startOfDay(for: now)
                    return Self.finished(
                        try await reader.food(from: since, to: today, calendar: calendar), before: today,
                        calendar: calendar)
                },
                upload: { client, days throws(APIError) in try await client.uploadCalories(days) }),
            credentials: credentials, transport: transport, documents: documents, now: now, calendar: calendar)
    }

    /// The days that have ended and hold food, oldest first, to the whole
    /// kilocalorie. A total abera.tech would refuse is left out, so one bad
    /// day does not stop the rest.
    static func finished(_ days: [FoodDay], before today: Date, calendar: Calendar) -> [DailyCalories] {
        days.filter { $0.date < today && $0.kilocalories >= 1 && $0.kilocalories <= 20_000 }
            .sorted { $0.date < $1.date }
            .map { DailyCalories(date: dayString($0.date, calendar: calendar), kcal: $0.kilocalories.rounded()) }
    }
}
