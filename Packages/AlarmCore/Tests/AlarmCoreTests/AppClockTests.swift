import Foundation
import Testing

@testable import AlarmCore

/// The app's clock, moved for a demo launch so UI tests stop depending on
/// the hour and weekday CI runs them (2026-12-25).
@Suite(.serialized) struct AppClockTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    let real = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func withNoDemoNowTheClockIsTheDevicesOwn() {
        AppClock.reset()
        #expect(AppClock.set(fromArguments: ["-demo"], at: real, calendar: Self.calendar) == nil)
        #expect(AppClock.shown(real) == real)
        #expect(AppClock.real(real) == real)
        #expect(abs(AppClock.now.timeIntervalSinceNow) < 1)
    }

    @Test func demoNowMovesTheClockToThatLocalTimeAndItRunsOn() throws {
        defer { AppClock.reset() }
        let set = try #require(
            AppClock.set(fromArguments: ["-demo", "-demo-now", "2026-12-23T10:00"], at: real, calendar: Self.calendar))
        let parts = Self.calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: set)
        #expect(parts.year == 2026 && parts.month == 12 && parts.day == 23)
        #expect(parts.hour == 10 && parts.minute == 0)
        #expect(parts.weekday == 4, "a Wednesday")
        #expect(AppClock.shown(real) == set)
        // It runs on: a minute of the device's clock is a minute shown.
        #expect(AppClock.shown(real.addingTimeInterval(60)) == set.addingTimeInterval(60))
    }

    @Test func aPlannedTimeGoesToIOSOnTheDevicesClock() throws {
        defer { AppClock.reset() }
        let set = try #require(
            AppClock.set(fromArguments: ["-demo", "-demo-now", "2026-12-23T10:00"], at: real, calendar: Self.calendar))
        // An alarm planned 2 minutes after the shown now fires 2 minutes
        // after the device's now.
        #expect(AppClock.real(set.addingTimeInterval(120)) == real.addingTimeInterval(120))
        #expect(AppClock.real(AppClock.shown(real)) == real)
    }

    @Test func demoNowNeedsDemoAndATime() {
        defer { AppClock.reset() }
        #expect(
            AppClock.set(fromArguments: ["-demo-now", "2026-12-23T10:00"], at: real, calendar: Self.calendar) == nil)
        #expect(AppClock.set(fromArguments: ["-demo", "-demo-now"], at: real, calendar: Self.calendar) == nil)
        for bad in ["2026-12-23", "2026-13-01T10:00", "2026-02-30T10:00", "2026-12-23T25:00", "tomorrow"] {
            #expect(AppClock.parse(bad, calendar: Self.calendar) == nil, "\(bad)")
        }
        #expect(AppClock.shown(real) == real)
    }

    @Test func aMinuteStartsOnItsFirstSecondBeforeAndAfter2001() {
        let start = Date(timeIntervalSinceReferenceDate: 820_000_020)
        for time in [start, start.addingTimeInterval(-820_000_020), start.addingTimeInterval(-900_000_000)] {
            let parts = Self.calendar.dateComponents([.second, .nanosecond], from: time)
            #expect(parts.second == 0 && parts.nanosecond == 0)
            for offset in [0, 0.5, 59.9] {
                #expect(AppClock.minute(of: time.addingTimeInterval(offset)) == time)
            }
            #expect(AppClock.minute(of: time.addingTimeInterval(60)) == time.addingTimeInterval(60))
        }
    }
}
