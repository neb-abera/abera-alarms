import Foundation
import Testing

@testable import AlarmCore

/// A step reads Rang, Coming, or Done. Neb asked on 2026-11-23.
@Suite struct StepStatusTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aStepIsRangComingOrDone() {
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(-60), done: false, now: now) == .rang)
        #expect(StepStatus.of(ringAt: now, done: false, now: now) == .rang)
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(60), done: false, now: now) == .coming)
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(60), done: true, now: now) == .done)
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(-60), done: true, now: now) == .done)
        #expect(StepStatus.rang.rawValue == "Rang")
    }

    /// An open step under a ring marked Done or Skipped reads Not done,
    /// before its time or after it. A checked-off one stays Done. Neb's
    /// iPhone on 24 Dec 2026 read Coming under a Done night routine.
    @Test func anOpenStepOfAMarkedRingIsNotDone() {
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(60), done: false, answered: true, now: now) == .notDone)
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(-60), done: false, answered: true, now: now) == .notDone)
        #expect(StepStatus.of(ringAt: now.addingTimeInterval(60), done: true, answered: true, now: now) == .done)
        #expect(StepStatus.notDone.rawValue == "Not done")
    }
}
