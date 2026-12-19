import Foundation

/// An edit as the screen shows it on the tap, before abera.tech answers.
/// Each one is abera.tech's own change, made to the state the phone holds.
/// abera.tech's answer replaces it when the request returns, and a refusal
/// or no connection puts the state back. Until 2026-12-14 an event's Save,
/// Add, and Delete, and the rules, sound, countdown, and mute edits, each
/// waited for abera.tech before the screen changed. Neb could see the wait.
public enum ShownEdit {
    /// The key of an event added on the phone that abera.tech has not answered.
    public static let pendingPrefix = "pending-"

    /// An event edit, made to one event or to its series as abera.tech
    /// makes it. A new type, when given, goes on every event in the series,
    /// as the type menu sets it.
    public static func edited(_ state: AlertsState, _ edit: EventEdit, type: String?) -> AlertsState {
        var state = state
        guard let at = state.alerts.firstIndex(where: { $0.key == edit.key }) else { return state }
        let listed = state.alerts[at]
        let event = Self.event(of: edit.key)
        let lead = Double(edit.leadMinutes ?? listed.leadMinutes) * 60
        let shift = edit.startsAt.timeIntervalSince(listed.startsAt)
        for index in state.alerts.indices where Self.event(of: state.alerts[index].key) == event {
            if let type {
                state.alerts[index].type = type
                state.alerts[index].typeFrom = "set"
            }
            guard edit.scope == .series || index == at else { continue }
            let start = state.alerts[index].startsAt.addingTimeInterval(shift)
            state.alerts[index].title = edit.title
            state.alerts[index].location = edit.location
            state.alerts[index].startsAt = start
            state.alerts[index].alertAt = start.addingTimeInterval(-lead)
            if let minutes = edit.durationMinutes {
                state.alerts[index].endsAt = start.addingTimeInterval(Double(minutes) * 60)
            }
        }
        return state
    }

    /// A new event, listed under a key of its own until abera.tech gives it one.
    public static func created(_ state: AlertsState, _ event: NewEvent, id: UUID) -> AlertsState {
        var state = state
        let lead = Double(event.leadMinutes ?? 0) * 60
        state.alerts.append(
            PlannedAlert(
                key: pendingPrefix + id.uuidString, title: event.title, location: event.location,
                startsAt: event.startsAt, alertAt: event.startsAt.addingTimeInterval(-lead), type: event.type,
                typeFrom: "set", endsAt: event.startsAt.addingTimeInterval(Double(event.durationMinutes) * 60)))
        return state
    }

    /// The event gone, or every event in its series.
    public static func deleted(_ state: AlertsState, key: String, scope: EditScope) -> AlertsState {
        var state = state
        let event = Self.event(of: key)
        state.alerts.removeAll { scope == .series ? Self.event(of: $0.key) == event : $0.key == key }
        return state
    }

    /// Muted until `until`, or unmuted when it is nil. An event whose alert
    /// falls in the mute is muted.
    public static func muted(_ state: AlertsState, until: Date?) -> AlertsState {
        var state = state
        state.mutedUntil = until
        for index in state.alerts.indices {
            state.alerts[index].muted = until.map { state.alerts[index].alertAt < $0 } ?? false
        }
        return state
    }

    /// When a mute ends: an hour from now, or the next 06:00, as abera.tech sets it.
    public static func muteEnd(_ length: AlertsClient.MuteLength, now: Date, calendar: Calendar) -> Date {
        switch length {
        case .hour:
            return now.addingTimeInterval(3600)
        case .morning:
            return calendar.nextDate(
                after: now, matching: DateComponents(hour: 6, minute: 0, second: 0), matchingPolicy: .nextTime)
                ?? now.addingTimeInterval(12 * 3600)
        }
    }

    /// The countdown changed, or added under `newId` when `id` is nil. A new
    /// one is not on the calendar until abera.tech puts it there.
    public static func savedCountdown(_ state: AlertsState, id: UUID?, _ draft: CountdownDraft, newId: UUID)
        -> AlertsState
    {
        var state = state
        if let id {
            guard let at = state.countdowns.firstIndex(where: { $0.id == id }) else { return state }
            state.countdowns[at].label = draft.sentLabel
            state.countdowns[at].targetAt = draft.targetAt
            state.countdowns[at].timeZone = draft.timeZone
            state.countdowns[at].alarm = draft.alarm
            state.countdowns[at].repeats = draft.repeats
            state.countdowns[at].repeatEvery = draft.repeatEvery
        } else {
            state.countdowns.append(
                Countdown(
                    id: newId, label: draft.sentLabel, targetAt: draft.targetAt, timeZone: draft.timeZone,
                    alarm: draft.alarm, onCalendar: false, repeats: draft.repeats, repeatEvery: draft.repeatEvery))
        }
        state.countdowns.sort { ($0.targetAt, $0.label) < ($1.targetAt, $1.label) }
        return state
    }

    public static func deletedCountdown(_ state: AlertsState, id: UUID) -> AlertsState {
        var state = state
        state.countdowns.removeAll { $0.id == id }
        return state
    }

    /// The event's UID: the part of a key before the occurrence's start.
    static func event(of key: String) -> Substring {
        key.split(separator: "|", maxSplits: 1).first ?? Substring(key)
    }
}

extension PlannedAlert {
    /// Added on this phone, and abera.tech has not answered yet.
    public var isPending: Bool { key.hasPrefix(ShownEdit.pendingPrefix) }
}
