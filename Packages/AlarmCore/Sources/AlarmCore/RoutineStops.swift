import Foundation

/// When a ring of a routine or one of its steps was stopped, and where:
/// "phone", "browser" or "pushover". A stop on the phone, the lock screen
/// included, is one. abera.tech lists the stops of the last two days, so a
/// ring that has left `routineRings` still says "Heard at 06:51". It is a
/// fact, never a status or a choice: Done, Skip, and Delay stay the only
/// decisions, and the history counts do not read it. Neb chose this on
/// 2026-12-22 ("I accept your recommendation for A"), after a swipe on the
/// lock screen left a Skip on Monday's ring he never made.
public struct RoutineStop: Codable, Equatable, Hashable, Sendable {
    public var key: String
    public var at: Date
    public var via: String

    public init(key: String, at: Date, via: String) {
        self.key = key
        self.at = at
        self.via = via
    }

    /// The stops with the phone's own not yet sent laid over them. abera.tech
    /// keeps the first stop of a ring, and so does this.
    public static func laid(_ unsent: [String: Date], over stops: [RoutineStop]) -> [RoutineStop] {
        let known = Set(stops.map(\.key))
        let added = unsent.filter { !known.contains($0.key) && $0.key.hasPrefix(DesiredAlarm.routinePrefix) }
            .map { RoutineStop(key: $0.key, at: $0.value, via: AcknowledgedVia.phone.rawValue) }
        return (stops + added).sorted { ($0.at, $0.key) < ($1.at, $1.key) }
    }
}

extension AlertsState {
    /// When the ring with `key` was stopped, or nil.
    public func stop(of key: String) -> RoutineStop? {
        routineStops.first { $0.key == key }
    }
}

extension RoutineCycle {
    /// What the ring line says of this ring once it has rung: "Heard at
    /// 06:51" when someone stopped it, anywhere, and "Rang unheard at
    /// 06:45" once its stop window has ended with no stop and no Done or
    /// Skip. Nil before it rings and while it still rings.
    public func heardText(in state: AlertsState, now: Date, calendar: Calendar) -> String? {
        if let stop = state.stop(of: key) { return "Heard at \(RingDay.clock(stop.at, calendar: calendar))" }
        // Done or Skip ahead keeps the ring from ringing, and either after it
        // is his answer: neither rang unheard.
        guard outcome(in: state) == nil,
            at.addingTimeInterval(TimeInterval(state.stopAfterMinutes * 60)) <= now
        else { return nil }
        return "Rang unheard at \(RingDay.clock(at, calendar: calendar))"
    }
}
