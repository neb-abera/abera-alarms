import Foundation

/// One notification of one event: a time before its start, or the time to
/// leave for it. An event holds several, and each has Done, Delay, and Skip,
/// as an alarm's ring and its steps do. Neb asked for this on 2026-12-17:
/// a 60 minute and a 15 minute reminder, and one that says to leave the house.
public struct EventNotification: Codable, Equatable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// A set time before the start: a Google Calendar reminder.
        case before
        /// When to leave, from the trip Maps works out. The phone rings it.
        case leaveBy
    }

    /// The event's key, then "#" and the lead in minutes, or "#leave". An
    /// event from a server with one alert has one notification under the
    /// event's own key, so Done and Skip reach it as before.
    public var key: String
    public var kind: Kind
    /// Minutes before the start, for `before`.
    public var leadMinutes: Int?
    public var alertAt: Date
    public var acknowledged: Bool
    public var skipped: Bool
    /// When a Delay moved it to.
    public var delayedTo: Date?

    public var id: String { key }

    /// When it rings: the delayed time, or its own.
    public var ringsAt: Date { delayedTo ?? alertAt }

    /// True when it will still ring: not Done, not Skipped.
    public var pending: Bool { !acknowledged && !skipped }

    public init(
        key: String, kind: Kind = .before, leadMinutes: Int?, alertAt: Date, acknowledged: Bool = false,
        skipped: Bool = false, delayedTo: Date? = nil
    ) {
        self.key = key
        self.kind = kind
        self.leadMinutes = leadMinutes
        self.alertAt = alertAt
        self.acknowledged = acknowledged
        self.skipped = skipped
        self.delayedTo = delayedTo
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .before
        leadMinutes = try container.decodeIfPresent(Int.self, forKey: .leadMinutes)
        alertAt = try container.decode(Date.self, forKey: .alertAt)
        acknowledged = try container.decodeIfPresent(Bool.self, forKey: .acknowledged) ?? false
        skipped = try container.decodeIfPresent(Bool.self, forKey: .skipped) ?? false
        delayedTo = try container.decodeIfPresent(Date.self, forKey: .delayedTo)
    }

    /// The key of the notification `leadMinutes` before the event `eventKey`.
    public static func key(event eventKey: String, lead leadMinutes: Int) -> String { "\(eventKey)#\(leadMinutes)" }
    /// The key of the event's leave-by notification.
    public static func leaveKey(event eventKey: String) -> String { "\(eventKey)#leave" }

    /// "60 min before", "At the start", "1 h 30 min before", "Leave by".
    public var text: String {
        switch kind {
        case .leaveBy: return "Time to leave"
        case .before: return Self.leadText(leadMinutes ?? 0)
        }
    }

    public static func leadText(_ minutes: Int) -> String {
        if minutes == 0 { return "At the start" }
        if minutes < 60 { return "\(minutes) min before" }
        let hours = minutes / 60
        let rest = minutes % 60
        if minutes % 1440 == 0 { return minutes == 1440 ? "1 day before" : "\(minutes / 1440) days before" }
        return rest == 0 ? "\(hours) h before" : "\(hours) h \(rest) min before"
    }

    /// At most this many reminders on one event: Google Calendar's limit.
    public static let maxBefore = 5
}

extension PlannedAlert {
    /// The event's notifications in the order they ring. A server that
    /// sends one alert gives one, under the event's key, at its alert time.
    /// The leave-by one is added by the phone when the trip is known.
    public var allNotifications: [EventNotification] {
        guard type != AlertType.none else { return [] }
        if !notifications.isEmpty { return notifications.sorted { $0.ringsAt < $1.ringsAt } }
        return [
            EventNotification(
                key: key, leadMinutes: leadMinutes, alertAt: alertAt, acknowledged: acknowledged, skipped: skipped)
        ]
    }

    /// The minutes before the start of each reminder, earliest first.
    public var leads: [Int] {
        let leads = allNotifications.filter { $0.kind == .before }.compactMap(\.leadMinutes)
        return leads.isEmpty ? [leadMinutes] : Array(Set(leads)).sorted(by: >)
    }
}

extension EventEdit {
    /// What is wrong with a list of reminders, by Google Calendar's rules.
    public static func leadProblems(_ leads: [Int]) -> [String] {
        var problems: [String] = []
        if leads.count > EventNotification.maxBefore {
            problems.append("An event holds at most \(EventNotification.maxBefore) reminders.")
        }
        if leads.contains(where: { !(0...40_320).contains($0) }) {
            problems.append("A reminder is 0 minutes to 4 weeks before the start.")
        }
        if Set(leads).count != leads.count { problems.append("Two reminders are at the same time.") }
        return problems
    }
}
