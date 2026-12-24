import Foundation
import Testing

@testable import AlarmCore

/// The Agenda plans today and the 7 days after it: with an alarm that rings
/// every minute, 10,678 rings. On 2026-12-21 the Agenda held the app at full
/// CPU for about 30 s at launch and again each minute, and the planner, from
/// 2 days back and stopping at 2,000 rings, listed none of that alarm's rings
/// on the day itself. The app keeps each plan until its alarms change, so a
/// full plan runs at launch and after a change, never on the minute.
@Suite struct AgendaPlanTimeTests {
    @Test func eightDaysOfARingEveryMinuteListEveryRingInUnderTwoSeconds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 14, minute: 0))!
        let water = Routine(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000008")!, label: "Water", hour: 14, minute: 2,
            days: [], repeatMode: .interval, every: 1, unit: .minutes, startsOn: "2026-12-21")
        let state = AlertsState(routines: [water])
        let today = CivilDate(now, in: calendar.timeZone)
        var rings: [Int] = []
        let took = ContinuousClock().measure {
            for offset in 0..<8 {
                let day = today.adding(days: offset)!
                rings.append(DayTimeline.plan(state: state, day: day, now: now, calendar: calendar).items.count)
            }
        }
        // 14:02 to 23:59 today, then every minute of 7 days.
        #expect(rings == [598] + Array(repeating: 1440, count: 7), "\(rings)")
        // 0.74 s on the MacBook's simulator build.
        #expect(took < .seconds(2), "\(took)")
    }
}
