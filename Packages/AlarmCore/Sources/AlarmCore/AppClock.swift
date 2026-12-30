import Foundation
import Synchronization

/// The app's "now". In a release build it is the device's clock and
/// nothing else: the offset below is compiled out. In a debug build
/// launched with `-demo -demo-now 2026-12-23T10:00`, every screen reads a
/// clock moved to that local time at launch, which then runs on, so
/// countdowns still tick. The UI tests launch that way, so a test no
/// longer passes or fails by the hour or weekday CI happens to run it.
/// Five tests failed that way in one week (CI, 2026-12-19 to 2026-12-25).
///
/// Everything handed to iOS, AlarmKit above all, goes through `real(_:)`:
/// iOS rings by its own clock.
public enum AppClock {
    #if DEBUG
        private static let offset = Mutex<TimeInterval>(0)
    #endif

    /// The time the app shows and plans by.
    public static var now: Date {
        #if DEBUG
            Date().addingTimeInterval(offset.withLock { $0 })
        #else
            Date()
        #endif
    }

    /// The start of the minute the app is in.
    public static var minute: Date { minute(of: now) }

    public static func minute(of time: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (time.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// The time of a tap, to the whole second. abera.tech keeps
    /// milliseconds and the device's clock is finer, so its answer to a tap
    /// differed from the tap and the Agenda drew again.
    public static func second(of time: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: time.timeIntervalSinceReferenceDate.rounded(.down))
    }

    /// A time from the device's clock, such as a TimelineView's, as the
    /// app shows it.
    public static func shown(_ real: Date) -> Date {
        #if DEBUG
            real.addingTimeInterval(offset.withLock { $0 })
        #else
            real
        #endif
    }

    /// A time the app planned, as the device's clock reads it: for
    /// AlarmKit, notifications, and anything else iOS fires.
    public static func real(_ shown: Date) -> Date {
        #if DEBUG
            shown.addingTimeInterval(-offset.withLock { $0 })
        #else
            shown
        #endif
    }

    #if DEBUG
        /// Moves the clock so that `real` reads as `shown`. Debug builds only.
        public static func set(shown: Date, at real: Date = Date()) {
            offset.withLock { $0 = shown.timeIntervalSince(real) }
        }

        /// Puts the device's clock back.
        public static func reset() {
            offset.withLock { $0 = 0 }
        }

        /// Reads `-demo-now yyyy-MM-ddTHH:mm` from launch arguments, in
        /// `calendar`'s zone, and moves the clock to it. Only with `-demo`.
        /// Returns the time set, or nil when there is none or it is not a
        /// time.
        @discardableResult
        public static func set(
            fromArguments arguments: [String], at real: Date = Date(), calendar: Calendar = .current
        ) -> Date? {
            guard arguments.contains("-demo"), let index = arguments.firstIndex(of: "-demo-now"),
                arguments.indices.contains(index + 1),
                let shown = parse(arguments[index + 1], calendar: calendar)
            else { return nil }
            set(shown: shown, at: real)
            return shown
        }

        /// "2026-12-23T10:00" as a local time in `calendar`'s zone.
        public static func parse(_ text: String, calendar: Calendar) -> Date? {
            let parts = text.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
            guard parts.count == 5, text.count == 16 else { return nil }
            let components = DateComponents(
                year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4])
            guard let date = calendar.date(from: components),
                calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date) == components
            else { return nil }
            return date
        }
    #endif
}
