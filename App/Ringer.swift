import ActivityKit
import AlarmCore
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

/// The one way any alarm reaches AlarmKit. Every kind of ring is a `Ring`,
/// and this builds its alert, its countdown, its sound, and its Stop from
/// that value alone. `scripts/check-one-ring-path.sh` fails when AlarmKit's
/// schedule, presentation, or sound types appear in any other file.
enum Ringer {
    static let snoozeButton = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")

    /// Sets the ring in AlarmKit under background time, so a phone locked
    /// right after the tap does not suspend the app first (Delay, 3 of 3
    /// simulator runs on 2026-12-19).
    @MainActor static func schedule(_ ring: Ring) async throws {
        let time = BackgroundTime.begin("Set a ring")
        defer { time.finish() }
        _ = try await AlarmManager.shared.schedule(id: ring.id, configuration: configuration(ring))
    }

    /// What AlarmKit gets for a ring. Separate from `schedule` so a test can
    /// read it without ringing anything.
    static func configuration(_ ring: Ring) -> AlarmManager.AlarmConfiguration<AlarmInfo> {
        let alert = AlarmPresentation.Alert(
            title: "\(ring.title)",
            secondaryButton: ring.snoozeMinutes == nil ? nil : snoozeButton,
            secondaryButtonBehavior: ring.snoozeMinutes == nil ? nil : .countdown)
        let countdown = ring.countdownTitle.map { AlarmPresentation.Countdown(title: "\($0)", pauseButton: nil) }
        let attributes = AlarmAttributes<AlarmInfo>(
            presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: nil),
            metadata: AlarmInfo(key: ring.key),
            tintColor: .accentColor)
        return AlarmManager.AlarmConfiguration<AlarmInfo>(
            countdownDuration: countdownDuration(ring),
            schedule: schedule(ring.when),
            attributes: attributes,
            stopIntent: stopIntent(ring.stop),
            secondaryIntent: nil,
            sound: Self.sound(ring.soundFile))
    }

    private static func countdownDuration(_ ring: Ring) -> Alarm.CountdownDuration? {
        switch ring.when {
        case .after(let seconds): .init(preAlert: TimeInterval(seconds), postAlert: nil)
        case .at, .clock: ring.snoozeMinutes.map { .init(preAlert: nil, postAlert: TimeInterval($0 * 60)) }
        }
    }

    private static func schedule(_ when: Ring.When) -> Alarm.Schedule? {
        switch when {
        case .at(let date): .fixed(date)
        case .clock(let hour, let minute, let weekdays):
            .relative(
                .init(
                    time: .init(hour: hour, minute: minute),
                    repeats: weekdays.isEmpty ? .never : .weekly(weekdays.compactMap(weekday))))
        case .after: nil
        }
    }

    private static func stopIntent(_ stop: Ring.Stop) -> (any LiveActivityIntent)? {
        switch stop {
        case .nothing: nil
        case .acknowledge(let key): AcknowledgeAlarmIntent(key: key)
        case .acknowledgeRoutine(let id): AcknowledgeRoutineIntent(routineID: id.uuidString)
        }
    }

    /// The bundled file, always. "default" plays Siren: AlarmKit's own
    /// default made no sound Neb heard in his car (`AlarmSound`).
    static func sound(_ file: String) -> AlertConfiguration.AlertSound {
        #if targetEnvironment(simulator)
            let simulator = true
        #else
            let simulator = false
        #endif
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        guard AlarmSound.playsFile(simulator: simulator, iosMajor: major) else {
            return .default  // simulator-only: SpringBoard there aborts on a file
        }
        return .named(file)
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
}
