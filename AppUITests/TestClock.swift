import Foundation

/// The time a UI test reads: the same moved clock as the app launched
/// with `-demo-now` (AppClock in AlarmCore), so a test's "today",
/// "tomorrow", and clock times match the app's whatever hour and weekday
/// CI runs it. Five tests failed by the hour or weekday in one week (CI,
/// 2026-12-19 to 2026-12-25).
///
/// Off until the app reads AppClock everywhere: `fixed` is false, so
/// `launchArguments` is empty and `now` is the device's clock. Tests that
/// set real iOS alarms keep the device's clock, as iOS rings by it.
enum TestClock {
    /// A Wednesday at 10:00, away from midnight and the weekend.
    static let demoNow = "2026-12-23T10:00"
    static let fixed = false

    /// Set when the app launches with `-demo-now`: the device's time then.
    nonisolated(unsafe) private static var launchedAt: Date?

    /// The arguments that move the app's clock, for `launch(...)`.
    static var launchArguments: [String] { fixed ? ["-demo-now", demoNow] : [] }

    static func launched(at real: Date = Date()) { launchedAt = fixed ? real : nil }

    /// What the app's clock reads now.
    static var now: Date {
        guard fixed, let launchedAt, let start = parse(demoNow) else { return Date() }
        return start.addingTimeInterval(Date().timeIntervalSince(launchedAt))
    }

    static func parse(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        guard parts.count == 5 else { return nil }
        return calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))
    }
}
