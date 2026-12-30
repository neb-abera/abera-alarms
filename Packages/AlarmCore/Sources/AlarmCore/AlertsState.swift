import Foundation

/// What `GET /api/alerts/status` on abera.tech answers: the page's whole
/// state. Only the fields the phone uses are decoded. A field the server
/// adds later is ignored, and one it has not shipped yet has a default.
public struct AlertsState: Codable, Equatable, Sendable {
    /// False when the server is missing a secret. Nothing else is sent then.
    public var configured: Bool
    /// The zone the alert text is written in: the calendar's own.
    public var timeZone: String?
    public var mutedUntil: Date?
    public var lastFetchAt: Date?
    public var lastFetchError: String?
    public var lastSuccessAt: Date?
    /// Why the last type change or new event did not reach Google Calendar.
    /// Null when it did, or when nothing was written.
    public var calendarWrite: String?
    public var alerts: [PlannedAlert]
    /// The Clock-style alarms, on or off.
    public var routines: [Routine] { didSet { attachDelays() } }
    /// Dates counted down to, sorted by target then label. An older server
    /// sends none.
    public var countdowns: [Countdown]
    /// The sound and snooze every alarm on the phone uses.
    public var phone: PhoneSettings
    /// The routine rings abera.tech planned, each acknowledged or not. An
    /// older server sends none.
    public var routineRings: [RoutineRing]
    /// How long an alarm rings before it gives up, the owner's setting. A
    /// routine ring stopped later than this after its time names no ring.
    public var stopAfterMinutes: Int
    /// The rules for what an event sends, in order. An older server sends none.
    public var rules: [TypeRule]
    /// The steps checked off, for cycles from two days ago on. An older
    /// server sends none.
    public var routineCompletions: [RoutineCompletion]
    /// Rings marked Done or Skipped, for cycles from two days ago on. An
    /// older server sends none.
    public var routineOutcomes: [RoutineOutcome]
    /// Rings moved later, for cycles from two days ago on. An older server
    /// sends none.
    public var routineDelays: [RoutineDelay] { didSet { attachDelays() } }
    /// When rings were stopped, from two days ago on, with the stops the
    /// phone has not sent yet laid over them: "Heard at 06:51". An older
    /// server sends none.
    public var routineStops: [RoutineStop]
    /// How far the listed events reach: abera.tech sends none after it. Nil
    /// from an older server.
    public var horizon: Date?

    /// abera.tech's own default.
    public static let defaultStopAfterMinutes = 180

    public init(
        configured: Bool = true,
        timeZone: String? = nil,
        mutedUntil: Date? = nil,
        lastFetchAt: Date? = nil,
        lastFetchError: String? = nil,
        lastSuccessAt: Date? = nil,
        calendarWrite: String? = nil,
        alerts: [PlannedAlert] = [],
        routines: [Routine] = [],
        countdowns: [Countdown] = [],
        phone: PhoneSettings = PhoneSettings(),
        routineRings: [RoutineRing] = [],
        stopAfterMinutes: Int = AlertsState.defaultStopAfterMinutes,
        rules: [TypeRule] = [],
        routineCompletions: [RoutineCompletion] = [],
        routineOutcomes: [RoutineOutcome] = [],
        routineDelays: [RoutineDelay] = [],
        routineStops: [RoutineStop] = []
    ) {
        self.configured = configured
        self.timeZone = timeZone
        self.mutedUntil = mutedUntil
        self.lastFetchAt = lastFetchAt
        self.lastFetchError = lastFetchError
        self.lastSuccessAt = lastSuccessAt
        self.calendarWrite = calendarWrite
        self.alerts = alerts
        self.routines = routines
        self.countdowns = countdowns
        self.phone = phone
        self.routineRings = routineRings
        self.stopAfterMinutes = stopAfterMinutes
        self.rules = rules
        self.routineCompletions = routineCompletions
        self.routineOutcomes = routineOutcomes
        self.routineDelays = routineDelays
        self.routineStops = routineStops
        attachDelays()
    }

    enum CodingKeys: String, CodingKey {
        case configured, timeZone, mutedUntil, lastFetchAt, lastFetchError, lastSuccessAt, calendarWrite, alerts,
            routines, countdowns, phone, settings, routineRings, stopAfterMinutes, rules, routineCompletions,
            routineOutcomes, routineDelays, routineStops, horizon
    }

    private struct ServerSettings: Decodable {
        var stopAfterMinutes: Int?
    }

    /// The server's `settings` object. Its `sound` is the Pushover sound and
    /// says nothing about the phone. The phone's are `phoneSound` and
    /// `phoneSnoozeMinutes`.
    private struct ServerPhoneSettings: Decodable {
        var phoneSound: String?
        var phoneSnoozeMinutes: Int?
        var leaveBufferMinutes: Int?
        var travelMode: String?
        var homeAddress: String?
        var arrivalBufferMinutes: Int?
        var getReadyMinutes: Int?
        var phone: PhoneSettings {
            PhoneSettings(
                checked: phoneSound, snoozeMinutes: phoneSnoozeMinutes, leaveBufferMinutes: leaveBufferMinutes,
                travelMode: travelMode, homeAddress: homeAddress, arrivalBufferMinutes: arrivalBufferMinutes,
                getReadyMinutes: getReadyMinutes)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(configured, forKey: .configured)
        try container.encodeIfPresent(timeZone, forKey: .timeZone)
        try container.encodeIfPresent(mutedUntil, forKey: .mutedUntil)
        try container.encodeIfPresent(lastFetchAt, forKey: .lastFetchAt)
        try container.encodeIfPresent(lastFetchError, forKey: .lastFetchError)
        try container.encodeIfPresent(lastSuccessAt, forKey: .lastSuccessAt)
        try container.encodeIfPresent(calendarWrite, forKey: .calendarWrite)
        try container.encode(alerts, forKey: .alerts)
        try container.encode(routines, forKey: .routines)
        try container.encode(countdowns, forKey: .countdowns)
        try container.encode(phone, forKey: .phone)
        try container.encode(routineRings, forKey: .routineRings)
        try container.encode(stopAfterMinutes, forKey: .stopAfterMinutes)
        try container.encode(rules, forKey: .rules)
        try container.encode(routineCompletions, forKey: .routineCompletions)
        try container.encode(routineOutcomes, forKey: .routineOutcomes)
        try container.encode(routineDelays, forKey: .routineDelays)
        try container.encode(routineStops, forKey: .routineStops)
        try container.encodeIfPresent(horizon, forKey: .horizon)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        configured = try container.decode(Bool.self, forKey: .configured)
        timeZone = try container.decodeIfPresent(String.self, forKey: .timeZone)
        mutedUntil = try container.decodeIfPresent(Date.self, forKey: .mutedUntil)
        lastFetchAt = try container.decodeIfPresent(Date.self, forKey: .lastFetchAt)
        lastFetchError = try container.decodeIfPresent(String.self, forKey: .lastFetchError)
        lastSuccessAt = try container.decodeIfPresent(Date.self, forKey: .lastSuccessAt)
        calendarWrite = try container.decodeIfPresent(String.self, forKey: .calendarWrite)
        alerts = try container.decodeIfPresent([PlannedAlert].self, forKey: .alerts) ?? []
        routines = try container.decodeIfPresent([Routine].self, forKey: .routines) ?? []
        countdowns = try container.decodeIfPresent([Countdown].self, forKey: .countdowns) ?? []
        // The server sends these inside `settings`. The phone keeps them as
        // `phone` in its own copy of the state.
        if let saved = try container.decodeIfPresent(PhoneSettings.self, forKey: .phone) {
            phone = saved
        } else {
            phone = try container.decodeIfPresent(ServerPhoneSettings.self, forKey: .settings)?.phone ?? PhoneSettings()
        }
        routineRings = try container.decodeIfPresent([RoutineRing].self, forKey: .routineRings) ?? []
        // The server sends the stop window inside `settings` too.
        let stop =
            try container.decodeIfPresent(Int.self, forKey: .stopAfterMinutes)
            ?? container.decodeIfPresent(ServerSettings.self, forKey: .settings)?.stopAfterMinutes
        stopAfterMinutes = stop.map { max(1, $0) } ?? Self.defaultStopAfterMinutes
        rules = try container.decodeIfPresent([TypeRule].self, forKey: .rules) ?? []
        routineCompletions =
            try container.decodeIfPresent([RoutineCompletion].self, forKey: .routineCompletions) ?? []
        routineOutcomes = try container.decodeIfPresent([RoutineOutcome].self, forKey: .routineOutcomes) ?? []
        routineDelays = try container.decodeIfPresent([RoutineDelay].self, forKey: .routineDelays) ?? []
        routineStops = try container.decodeIfPresent([RoutineStop].self, forKey: .routineStops) ?? []
        horizon = try container.decodeIfPresent(Date.self, forKey: .horizon)
        attachDelays()
    }
}

/// One occurrence of one event and when its alert goes off.
public struct PlannedAlert: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// The event's UID and this occurrence's start. Stable across reads.
    public var key: String
    public var title: String
    public var location: String?
    public var startsAt: Date
    public var alertAt: Date
    public var skipped: Bool
    public var muted: Bool
    /// "alarm", "notification" or "none". A server from before the type
    /// existed sends every alert as an alarm, so a missing type is "alarm".
    public var type: String
    /// Where the type came from: "set" on the page or phone, "critical"
    /// from the calendar, "default" from the settings.
    public var typeFrom: String?
    /// Part of a repeating series: an edit or a delete asks which.
    public var recurring: Bool
    /// Null when the feed gives no end.
    public var endsAt: Date?
    /// The event takes whole days. An older server sends none, and the day
    /// view then judges by its times.
    public var allDay: Bool
    public var acknowledged: Bool
    public var acknowledgedAt: Date?
    /// "phone", "browser" or "pushover".
    public var acknowledgedVia: String?
    enum CodingKeys: String, CodingKey {
        case key, title, location, startsAt, alertAt, skipped, muted, type, typeFrom, recurring, endsAt, allDay
        case acknowledged, acknowledgedAt, acknowledgedVia, notifications, mode, meetingLink, remindersSet
        case leaveByChoice = "leaveBy"
    }

    /// Each reminder of this occurrence, when the server sends them. An
    /// older server sends none, and `allNotifications` makes one of `alertAt`.
    public var notifications: [EventNotification]
    /// Ring the time to leave, as the owner chose it. Nil follows the mode:
    /// on for an event in person, off for a virtual one.
    public var leaveByChoice: Bool?
    /// In person or virtual, as the owner chose it. Nil follows the event:
    /// see `detectedMode`.
    public var mode: EventMode?
    /// The event's location or description holds a meeting link.
    public var meetingLink: Bool
    /// The owner set this event's reminders. Until then they follow the
    /// defaults for its mode. Neb set the defaults on 2026-12-17.
    public var remindersSet: Bool

    /// The phone rings the time to leave for this event.
    public var leaveBy: Bool {
        get { leaveByChoice ?? (effectiveMode == .inPerson) }
        set { leaveByChoice = newValue }
    }

    public var id: String { key }

    /// Minutes from start to end, when the feed gives an end.
    public var durationMinutes: Int? {
        endsAt.map { Int(($0.timeIntervalSince(startsAt) / 60).rounded()) }
    }

    /// Minutes from the alert to the start.
    public var leadMinutes: Int { max(0, Int((startsAt.timeIntervalSince(alertAt) / 60).rounded())) }

    public var isAlarm: Bool { type == AlertType.alarm }

    /// The event has started at `now`.
    public func hasStarted(at now: Date) -> Bool { startsAt <= now }

    /// The event is still listed at `now`: until its end, or until its
    /// start when the feed gives no end.
    public func isListed(at now: Date) -> Bool { (endsAt ?? startsAt) > now }

    public init(
        key: String,
        title: String,
        location: String? = nil,
        startsAt: Date,
        alertAt: Date,
        skipped: Bool = false,
        muted: Bool = false,
        type: String = AlertType.alarm,
        typeFrom: String? = nil,
        recurring: Bool = false,
        endsAt: Date? = nil,
        allDay: Bool = false,
        acknowledged: Bool = false,
        acknowledgedAt: Date? = nil,
        acknowledgedVia: String? = nil,
        notifications: [EventNotification] = [],
        leaveBy: Bool? = nil,
        mode: EventMode? = nil,
        meetingLink: Bool = false,
        remindersSet: Bool = true
    ) {
        self.notifications = notifications
        self.leaveByChoice = leaveBy
        self.mode = mode
        self.meetingLink = meetingLink
        self.remindersSet = remindersSet
        self.key = key
        self.title = title
        self.location = location
        self.startsAt = startsAt
        self.alertAt = alertAt
        self.skipped = skipped
        self.muted = muted
        self.type = type
        self.typeFrom = typeFrom
        self.recurring = recurring
        self.endsAt = endsAt
        self.allDay = allDay
        self.acknowledged = acknowledged
        self.acknowledgedAt = acknowledgedAt
        self.acknowledgedVia = acknowledgedVia
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        title = try container.decode(String.self, forKey: .title)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        startsAt = try container.decode(Date.self, forKey: .startsAt)
        alertAt = try container.decode(Date.self, forKey: .alertAt)
        skipped = try container.decodeIfPresent(Bool.self, forKey: .skipped) ?? false
        muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? AlertType.alarm
        typeFrom = try container.decodeIfPresent(String.self, forKey: .typeFrom)
        recurring = try container.decodeIfPresent(Bool.self, forKey: .recurring) ?? false
        endsAt = try container.decodeIfPresent(Date.self, forKey: .endsAt)
        allDay = try container.decodeIfPresent(Bool.self, forKey: .allDay) ?? false
        acknowledged = try container.decodeIfPresent(Bool.self, forKey: .acknowledged) ?? false
        acknowledgedAt = try container.decodeIfPresent(Date.self, forKey: .acknowledgedAt)
        acknowledgedVia = try container.decodeIfPresent(String.self, forKey: .acknowledgedVia)
        notifications = try container.decodeIfPresent([EventNotification].self, forKey: .notifications) ?? []
        leaveByChoice = try container.decodeIfPresent(Bool.self, forKey: .leaveByChoice)
        mode = try? container.decodeIfPresent(EventMode.self, forKey: .mode)
        meetingLink = try container.decodeIfPresent(Bool.self, forKey: .meetingLink) ?? false
        // An older server sets no field: its reminders are the event's own.
        remindersSet = try container.decodeIfPresent(Bool.self, forKey: .remindersSet) ?? true
    }
}

/// Where an alarm was acknowledged, as the screen says it.
public enum Acknowledgement {
    public static func text(via: String?) -> String {
        switch via {
        case "browser": "Acknowledged in a browser"
        case "pushover": "Acknowledged in Pushover"
        default: "Acknowledged on a phone"
        }
    }
}

/// The sound every alarm on the phone plays, and how long Snooze waits on a
/// calendar alarm. Saved on abera.tech, set from the page or the phone.
public struct PhoneSettings: Codable, Equatable, Hashable, Sendable {
    public var sound: String
    public var snoozeMinutes: Int
    /// How long before the time to leave the morning routine should end.
    public var leaveBufferMinutes: Int
    /// "driving", "walking" or "transit".
    public var travelMode: String
    /// Where the trip to the first event starts when the phone may not read its location.
    public var homeAddress: String?
    /// How early to arrive at an event in person. Neb's rule, 2026-12-17: 15 minutes.
    public var arrivalBufferMinutes: Int
    /// How long before the time to leave the get-ready alarm rings. Neb's rule, 2026-12-17: 30 minutes.
    public var getReadyMinutes: Int

    public static let travelModes: [(value: String, label: String)] = [
        ("driving", "Driving"), ("walking", "Walking"), ("transit", "Transit"),
    ]
    public static let maxLeaveBufferMinutes = 240
    public static let maxArrivalBufferMinutes = 120
    public static let maxGetReadyMinutes = 240

    /// "default", as abera.tech names the choice no one has changed.
    public static let defaultSound = "default"

    /// The sounds the app bundles, as the server names them, with their
    /// labels. "default" plays Siren (`AlarmSound`).
    public static let sounds: [(value: String, label: String)] = [
        ("default", "Default (Siren)"), ("pulse", "Pulse"), ("chime", "Chime"), ("rise", "Rise"), ("siren", "Siren"),
        ("beacon", "Beacon"),
    ]

    public init(
        sound: String = "default", snoozeMinutes: Int = 9, leaveBufferMinutes: Int = 10, travelMode: String = "driving",
        homeAddress: String? = nil, arrivalBufferMinutes: Int = 15, getReadyMinutes: Int = 30
    ) {
        self.arrivalBufferMinutes = arrivalBufferMinutes
        self.getReadyMinutes = getReadyMinutes
        self.sound = sound
        self.snoozeMinutes = snoozeMinutes
        self.leaveBufferMinutes = leaveBufferMinutes
        self.travelMode = travelMode
        self.homeAddress = homeAddress
    }

    enum CodingKeys: String, CodingKey {
        case sound, snoozeMinutes, leaveBufferMinutes, travelMode, homeAddress
        case arrivalBufferMinutes, getReadyMinutes
    }

    /// A sound this build does not bundle plays Siren (`AlarmSound`). Snooze
    /// stays within 1 to 30 minutes. An older server sends none of the
    /// last five: arrive 15 minutes early and get ready 30 minutes before
    /// leaving (Neb, 2026-12-17).
    init(
        checked sound: String?, snoozeMinutes: Int?, leaveBufferMinutes: Int? = nil, travelMode: String? = nil,
        homeAddress: String? = nil, arrivalBufferMinutes: Int? = nil, getReadyMinutes: Int? = nil
    ) {
        self.arrivalBufferMinutes = min(Self.maxArrivalBufferMinutes, max(0, arrivalBufferMinutes ?? 15))
        self.getReadyMinutes = min(Self.maxGetReadyMinutes, max(0, getReadyMinutes ?? 30))
        let sound = sound ?? "default"
        self.sound = Self.sounds.contains { $0.value == sound } ? sound : "default"
        self.snoozeMinutes = min(30, max(1, snoozeMinutes ?? 9))
        self.leaveBufferMinutes = min(Self.maxLeaveBufferMinutes, max(0, leaveBufferMinutes ?? 10))
        let mode = travelMode ?? "driving"
        self.travelMode = Self.travelModes.contains { $0.value == mode } ? mode : "driving"
        self.homeAddress = homeAddress
    }

    /// Reads the phone's own copy ({sound, snoozeMinutes}). The server's
    /// settings object is read by `AlertsState`, which takes only its
    /// `phoneSound` and `phoneSnoozeMinutes`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            checked: try container.decodeIfPresent(String.self, forKey: .sound),
            snoozeMinutes: try container.decodeIfPresent(Int.self, forKey: .snoozeMinutes),
            leaveBufferMinutes: try container.decodeIfPresent(Int.self, forKey: .leaveBufferMinutes),
            travelMode: try container.decodeIfPresent(String.self, forKey: .travelMode),
            homeAddress: try container.decodeIfPresent(String.self, forKey: .homeAddress),
            arrivalBufferMinutes: try container.decodeIfPresent(Int.self, forKey: .arrivalBufferMinutes),
            getReadyMinutes: try container.decodeIfPresent(Int.self, forKey: .getReadyMinutes))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sound, forKey: .sound)
        try container.encode(snoozeMinutes, forKey: .snoozeMinutes)
        try container.encode(leaveBufferMinutes, forKey: .leaveBufferMinutes)
        try container.encode(travelMode, forKey: .travelMode)
        try container.encodeIfPresent(homeAddress, forKey: .homeAddress)
        try container.encode(arrivalBufferMinutes, forKey: .arrivalBufferMinutes)
        try container.encode(getReadyMinutes, forKey: .getReadyMinutes)
    }

    /// The body PUT /api/alerts/phone-settings takes. A blank home address clears it.
    var body: [String: AnyCodableValue] {
        [
            "sound": .string(sound), "snoozeMinutes": .int(snoozeMinutes),
            "leaveBufferMinutes": .int(leaveBufferMinutes),
            "travelMode": .string(travelMode), "homeAddress": .string(homeAddress ?? ""),
            "arrivalBufferMinutes": .int(arrivalBufferMinutes), "getReadyMinutes": .int(getReadyMinutes),
        ]
    }
}

extension AlertsState {
    /// The state without what no screen shows, so a sync that brings
    /// nothing new to see redraws nothing. The two sync times move on every
    /// sync. The Agenda shows the horizon to the minute. abera.tech's id for
    /// a check-off reads its photo, and one with no photo needs none.
    public var onScreen: AlertsState {
        var shown = self
        shown.lastFetchAt = nil
        shown.lastSuccessAt = nil
        shown.horizon = horizon.map(AppClock.minute(of:))
        for index in shown.routineCompletions.indices where !shown.routineCompletions[index].hasPhoto {
            shown.routineCompletions[index].id = nil
        }
        return shown
    }
}

/// A string or an integer in a JSON body.
enum AnyCodableValue: Encodable, Sendable {
    case string(String)
    case int(Int)

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        }
    }
}

public enum AlertType {
    public static let alarm = "alarm"
    public static let notification = "notification"
    public static let none = "none"
    /// Sent to drop a choice, so the event follows #critical and the default again.
    public static let `default` = "default"
}

/// The server's dates: ISO 8601 with an offset, with or without fractional
/// seconds. .NET writes up to seven digits of fraction and `+00:00`.
public enum ServerDates {
    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parse(text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Not an ISO 8601 date with an offset.")
            }
            return date
        }
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            // The format cuts to the millisecond, and a Date sits a hair to
            // either side of one. Half a millisecond more makes the cut land
            // on the nearest, so a date read back equals the date saved.
            try container.encode(date.addingTimeInterval(0.0005).formatted(withFraction))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let withoutFraction = Date.ISO8601FormatStyle()

    public static func parse(_ text: String) -> Date? {
        // A date is short. Past this it is not one, and the parser is not
        // asked to find out.
        guard text.utf8.count <= 40 else { return nil }
        guard let dot = text.firstIndex(of: ".") else { return try? withoutFraction.parse(text) }

        // Milliseconds are all a phone alarm needs, and the parser's handling
        // of seven digits differs between Foundation builds. Keep three.
        let digits = text[text.index(after: dot)...].prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }
        let rest = text[digits.endIndex...]
        let millis = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        return try? withFraction.parse(text[..<dot] + "." + millis + rest)
    }
}
