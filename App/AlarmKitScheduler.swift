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

    func schedule(_ alarm: DesiredAlarm) async throws {
        // Only ring once and weekdays every week fit AlarmKit's own repeat.
        // The sync holds any other routine ring by ring, with no schedule
        // here. One that came with a schedule all the same rings once, at
        // its time, and never weekly on days it does not have.
        if let routine = alarm.routine, routine.fitsSystemRepeat {
            try await scheduleRoutine(alarm, routine)
            return
        }
        let snoozeMinutes = alarm.snoozeMinutes ?? 9
        // A step or one ring of an alarm rings under its own label. An event names its start too.
        let title = alarm.key.hasPrefix(DesiredAlarm.routinePrefix) ? alarm.title : AlarmText.title(for: alarm)
        let alert = AlarmPresentation.Alert(
            title: "\(title)", secondaryButton: Self.snoozeButton, secondaryButtonBehavior: .countdown)
        let countdown = AlarmPresentation.Countdown(title: "\(alarm.title), snoozing", pauseButton: nil)
        let attributes = AlarmAttributes<AlarmInfo>(
            presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: nil),
            metadata: AlarmInfo(key: alarm.key),
            tintColor: .accentColor)
        // Snooze rings again after the countdown. Only Stop acknowledges.
        let configuration = AlarmManager.AlarmConfiguration<AlarmInfo>(
            countdownDuration: .init(preAlert: nil, postAlert: TimeInterval(snoozeMinutes * 60)),
            schedule: .fixed(alarm.fireAt),
            attributes: attributes,
            stopIntent: AcknowledgeAlarmIntent(key: alarm.key),
            secondaryIntent: nil,
            sound: Self.sound(alarm.sound))
        _ = try await AlarmManager.shared.schedule(id: alarm.id, configuration: configuration)
    }

    static let snoozeButton = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")

    /// A bundled sound, always. "default" plays Siren: AlarmKit's own
    /// default made no sound Neb heard in his car (`AlarmSound`).
    static func sound(_ name: String) -> AlertConfiguration.AlertSound {
        #if targetEnvironment(simulator)
            let simulator = true
        #else
            let simulator = false
        #endif
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        guard AlarmSound.playsFile(simulator: simulator, iosMajor: major) else {
            return .default  // simulator-only: SpringBoard there aborts on a file
        }
        return .named(AlarmSound.file(name))
    }

    /// A Clock-style alarm: the time of day, the weekdays it repeats on, and
    /// Snooze, which counts down on the Lock Screen and rings again.
    private func scheduleRoutine(_ alarm: DesiredAlarm, _ routine: RoutineSchedule) async throws {
        let alert = AlarmPresentation.Alert(
            title: "\(alarm.title)", secondaryButton: Self.snoozeButton, secondaryButtonBehavior: .countdown)
        let countdown = AlarmPresentation.Countdown(title: "\(alarm.title), snoozing", pauseButton: nil)
        let attributes = AlarmAttributes<AlarmInfo>(
            presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: nil),
            metadata: AlarmInfo(key: alarm.key),
            tintColor: .accentColor)
        let repeats: Alarm.Schedule.Relative.Recurrence =
            routine.ringsOnce ? .never : .weekly(routine.days.compactMap(Self.weekday))
        let schedule = Alarm.Schedule.relative(
            .init(time: .init(hour: routine.hour, minute: routine.minute), repeats: repeats))
        let configuration = AlarmManager.AlarmConfiguration<AlarmInfo>(
            countdownDuration: .init(preAlert: nil, postAlert: TimeInterval(routine.snoozeMinutes * 60)),
            schedule: schedule,
            attributes: attributes,
            stopIntent: AcknowledgeRoutineIntent(routineID: alarm.id.uuidString),
            secondaryIntent: nil,
            sound: Self.sound(alarm.sound))
        _ = try await AlarmManager.shared.schedule(id: alarm.id, configuration: configuration)
    }

    /// ISO weekday, Monday 1 to Sunday 7.
    static func weekday(_ iso: Int) -> Locale.Weekday? {
        switch iso {
        case 1: .monday
        case 2: .tuesday
        case 3: .wednesday
        case 4: .thursday
        case 5: .friday
        case 6: .saturday
        case 7: .sunday
        default: nil
        }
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

    /// `work`'s answer, with the same time asked of iOS.
    static func run<Answer: Sendable>(_ name: String, _ work: () async -> Answer) async -> Answer {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: name) { time.end() }
        let answer = await work()
        time.end()
        return answer
    }

    private func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
