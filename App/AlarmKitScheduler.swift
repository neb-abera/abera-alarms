import ActivityKit
import AlarmCore
import AlarmKit
import AppIntents
import Foundation
import SwiftUI
import UIKit

/// The phone's alarm system: AlarmKit. An alarm scheduled here rings at its
/// time through the silent switch and Focus, with or without a connection.
struct AlarmKitScheduler: AlarmScheduling {
    /// The rest timer's alarm is the Timer tab's, not the sync's, so the
    /// sync never sees it to cancel.
    func scheduledIDs() async throws -> Set<UUID> {
        Set(try AlarmManager.shared.alarms.map(\.id)).subtracting([
            RestModel.alarmID, SystemDevice.testAlarmID, SystemDevice.timerID,
        ])
    }

    /// Every kind of synced alarm, built by `Ringer` alone. A step or one
    /// ring of an alarm rings under its own label. An event names its start
    /// too.
    func schedule(_ alarm: DesiredAlarm) async throws {
        let title = alarm.key.hasPrefix(DesiredAlarm.routinePrefix) ? alarm.title : AlarmText.title(for: alarm)
        try await Ringer.schedule(Ring.synced(alarm, title: title))
    }

    func cancel(_ id: UUID) async throws {
        try AlarmManager.shared.cancel(id: id)
    }

    func ringingIDs() async throws -> Set<UUID> {
        Set(
            try AlarmManager.shared.alarms.filter { alarm in
                switch alarm.state {
                case .alerting, .countdown, .paused: true
                case .scheduled: false
                @unknown default: false
                }
            }
            .map(\.id)
        ).subtracting([RestModel.alarmID, SystemDevice.testAlarmID, SystemDevice.timerID])
    }

    /// A repeating alarm is set again for its next time. A one-time alarm is removed.
    func stop(_ id: UUID) async throws {
        try AlarmManager.shared.stop(id: id)
    }
}

/// Whether the owner let this app ring alarms.
struct AlarmKitPermissions: AlarmPermissions {
    func current() async -> AlarmPermission {
        Self.map(AlarmManager.shared.authorizationState)
    }

    func request() async -> AlarmPermission {
        guard let state = try? await AlarmManager.shared.requestAuthorization() else { return .denied }
        return Self.map(state)
    }

    private static func map(_ state: AlarmManager.AuthorizationState) -> AlarmPermission {
        switch state {
        case .authorized: .allowed
        case .denied: .denied
        case .notDetermined: .notAsked
        @unknown default: .denied
        }
    }
}

/// The Stop button on a ringing alarm. The system runs it in the app's
/// process, woken in the background if it was not running.
struct AcknowledgeAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Acknowledge alarm"
    static let isDiscoverable = false

    @Parameter(title: "Occurrence")
    var key: String

    init() {}

    init(key: String) {
        self.key = key
    }

    func perform() async throws -> some IntentResult {
        let key = key
        await BackgroundTime.run("Acknowledge alarm") {
            _ = await Dependencies.shared.sync.acknowledge(key: key)
            await WidgetFeed.publish()
        }
        return .result()
    }
}

/// The Stop button on a ringing routine alarm. The ring stopped is worked
/// out in AlarmCore from the routine and the time, and acknowledged on
/// abera.tech so the browser and Pushover stop too.
struct AcknowledgeRoutineIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Acknowledge routine alarm"
    static let isDiscoverable = false

    @Parameter(title: "Routine")
    var routineID: String

    init() {}

    init(routineID: String) {
        self.routineID = routineID
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: routineID) {
            await BackgroundTime.run("Acknowledge routine alarm") {
                _ = await Dependencies.shared.sync.acknowledgeRoutine(id: id)
                await WidgetFeed.publish()
            }
        }
        return .result()
    }
}

/// Asks iOS for time to finish Stop's work before it suspends the app. The
/// background upload covers what this time does not.
@MainActor final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    static func run(_ name: String, _ work: @Sendable () async -> Void) async {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: name) { time.end() }
        await work()
        time.end()
    }

    /// Asks iOS for time until `finish()`.
    static func begin(_ name: String) -> BackgroundTime {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: name) { time.end() }
        return time
    }

    func finish() { end() }

    private func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
