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
        /// When to start getting ready: before the time to leave. The phone rings it.
        case getReady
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
        // The phone works out a time to leave and a get-ready time itself:
        // abera.tech may send those with no time.
        alertAt = try container.decodeIfPresent(Date.self, forKey: .alertAt) ?? .distantPast
        acknowledged = try container.decodeIfPresent(Bool.self, forKey: .acknowledged) ?? false
        skipped = try container.decodeIfPresent(Bool.self, forKey: .skipped) ?? false
        delayedTo = try container.decodeIfPresent(Date.self, forKey: .delayedTo)
    }

    /// The key of the notification `leadMinutes` before the event `eventKey`.
    public static func key(event eventKey: String, lead leadMinutes: Int) -> String { "\(eventKey)#\(leadMinutes)" }
    /// The key of the event's leave-by notification.
    public static func leaveKey(event eventKey: String) -> String { "\(eventKey)#leave" }
    /// The key of the event's get-ready alarm.
    public static func readyKey(event eventKey: String) -> String { "\(eventKey)#ready" }

    /// The reminders a virtual event gets until the owner sets its own:
    /// 10 and 2 minutes before. Neb's rule, 2026-12-17.
    public static let virtualLeads = [10, 2]

    /// "60 min before", "At the start", "1 h 30 min before", "Leave by".
    public var text: String {
        switch kind {
        case .leaveBy: return "Time to leave"
        case .getReady: return "Get ready"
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

/// Whether an event needs Neb there or a screen. It sets the event's
/// default reminders. Neb set the rules on 2026-12-17.
public enum EventMode: String, Codable, Sendable, CaseIterable {
    case inPerson, virtual

    public var name: String {
        switch self {
        case .inPerson: "In person"
        case .virtual: "Virtual"
        }
    }

    /// Words that mark a meeting link in a location.
    static let linkWords = [
        "teams.microsoft.com", "microsoft teams", "zoom.us", "zoom meeting", "meet.google.com", "google meet",
        "webex.com", "webex",
    ]

    /// True when `text` names or links a video meeting.
    public static func isMeetingLink(_ text: String?) -> Bool {
        guard let text = text?.lowercased(), !text.isEmpty else { return false }
        return linkWords.contains { text.contains($0) }
    }
}

extension PlannedAlert {
    /// The event with `change` made to its notification under `key`. The
    /// get-ready and leave notifications, which the phone works out, are
    /// stored the first time one is marked, so Done, Skip, and a Delay hold.
    public func noting(_ key: String, _ change: (inout EventNotification) -> Void) -> PlannedAlert {
        var alert = self
        if let at = alert.notifications.firstIndex(where: { $0.key == key }) {
            change(&alert.notifications[at])
            return alert
        }
        let kind: EventNotification.Kind?
        switch key {
        case EventNotification.leaveKey(event: self.key): kind = .leaveBy
        case EventNotification.readyKey(event: self.key): kind = .getReady
        default:
            // A default reminder of a virtual event: "<key>#10", "<key>#2".
            kind = allNotifications.contains { $0.key == key && $0.key != self.key } ? .before : nil
        }
        guard let kind else { return alert }
        var note =
            allNotifications.first { $0.key == key }
            ?? EventNotification(key: key, kind: kind, leadMinutes: nil, alertAt: .distantPast)
        change(&note)
        alert.notifications.append(note)
        return alert
    }

    /// In person when the location is a place, virtual when it, or the
    /// description, holds a meeting link, or when the event names no place.
    public var detectedMode: EventMode {
        if meetingLink || EventMode.isMeetingLink(location) { return .virtual }
        let place = (location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? .virtual : .inPerson
    }

    /// The owner's choice, else the detected one.
    public var effectiveMode: EventMode { mode ?? detectedMode }

    /// The event's reminders before its start, in the order they ring.
    /// Until the owner sets its own, a virtual event has 10 and 2 minutes
    /// before. An event in person keeps the calendar's own reminders, and
    /// gets ready and leaves too (`notifications(trip:settings:)`). A server that sends one
    /// alert and says nothing of defaults gives one, under the event's key.
    public var allNotifications: [EventNotification] {
        guard type != AlertType.none else { return [] }
        // An event in person keeps its own reminders, and gets ready and
        // leaves on top of them (`notifications(trip:settings:)`).
        if !remindersSet, effectiveMode == .virtual {
            let start = startsAt
            return EventNotification.virtualLeads.map { lead in
                let key = EventNotification.key(event: key, lead: lead)
                return notifications.first { $0.key == key }
                    ?? EventNotification(
                        key: key, leadMinutes: lead, alertAt: start.addingTimeInterval(-Double(lead) * 60))
            }
        }
        // A stored get-ready or leave notification is not a reminder list.
        let before = notifications.filter { $0.kind == .before }
        if !before.isEmpty { return before.sorted { $0.ringsAt < $1.ringsAt } }
        return [
            EventNotification(
                key: key, leadMinutes: leadMinutes, alertAt: alertAt, acknowledged: acknowledged, skipped: skipped)
        ]
    }

    /// When to leave: the start, less the arrival buffer, less the trip.
    /// With no trip known, the start less the arrival buffer.
    public func leaveAt(trip: TimeInterval?, settings: PhoneSettings) -> Date {
        startsAt.addingTimeInterval(-Double(settings.arrivalBufferMinutes) * 60 - (trip ?? 0))
    }

    /// Every notification of the event in the order they ring: its
    /// reminders, and for an event that rings its time to leave, the
    /// get-ready alarm (in person only) and the time to leave. Done, Skip,
    /// and a Delay on those two come back from abera.tech under their keys.
    public func notifications(trip: TimeInterval?, settings: PhoneSettings) -> [EventNotification] {
        var all = allNotifications
        guard type != AlertType.none, leaveBy else { return all }
        let leave = leaveAt(trip: trip, settings: settings)
        func stored(_ key: String, _ kind: EventNotification.Kind, _ at: Date) -> EventNotification {
            var note =
                notifications.first { $0.key == key }
                ?? EventNotification(key: key, kind: kind, leadMinutes: nil, alertAt: at)
            note.kind = kind
            note.alertAt = at
            return note
        }
        if effectiveMode == .inPerson {
            all.append(
                stored(
                    EventNotification.readyKey(event: key), .getReady,
                    leave.addingTimeInterval(-Double(settings.getReadyMinutes) * 60)))
        }
        all.append(stored(EventNotification.leaveKey(event: key), .leaveBy, leave))
        return all.sorted { $0.ringsAt < $1.ringsAt }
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

/// A Delay on one reminder: any number of minutes from when it rings, or
/// from now once it has rung.
extension EventNotification {
    /// The presets beside the typed delay, each one tap.
    public static let delayChoices = [5, 10, 15, 30, 60]

    /// What a Delay counts from.
    public func delayStart(now: Date) -> Date { max(now, ringsAt) }

    /// When it rings once `minutes` more are added.
    public func delayed(by minutes: Int, now: Date) -> Date {
        delayStart(now: now).addingTimeInterval(TimeInterval(max(minutes, 0)) * 60)
    }

    /// Why that delay cannot be saved, or nil. abera.tech takes a time up to
    /// 7 days from now, and the phone drops an event's reminders once the
    /// event is over, so a later one would never ring.
    public func delayProblem(adding minutes: Int, event: PlannedAlert, now: Date) -> String? {
        if minutes < 1 { return "Type at least 1 minute." }
        let to = delayed(by: minutes, now: now)
        if !event.isListed(at: to) {
            return event.endsAt == nil ? "That is not before the event starts." : "That is not before the event ends."
        }
        if to > now.addingTimeInterval(TimeInterval(RoutineDelay.minutes.upperBound) * 60) {
            return "At most 7 days from now."
        }
        return nil
    }

    /// A delayed reminder can go back to its own time while that is ahead.
    /// Get ready and the time to leave move with the trip and have no fixed
    /// time to go back to.
    public func canReturnToPlan(now: Date) -> Bool {
        kind == .before && delayedTo.map { $0 != alertAt } == true && alertAt > now
    }
}
