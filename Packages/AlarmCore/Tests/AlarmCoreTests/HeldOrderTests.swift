import Foundation
import Testing

@testable import AlarmCore

@Suite struct HeldOrderTests {
    func alarm(_ label: String, _ hour: Int) -> Routine {
        Routine(id: UUID(), label: label, hour: hour, minute: 0, days: [])
    }

    /// In build 470 on 2026-12-21 a one-time alarm saved at 09:27 for 09:34
    /// was listed after tomorrow's 07:30. A Skip and Undo a few minutes
    /// before held the order, and an alarm the held order did not know went
    /// last. A new alarm takes its place by its next ring among the held ones.
    @Test func aNewAlarmTakesItsPlaceAmongTheHeldOnes() {
        let soon = alarm("Pass test", 9)
        let evening = alarm("Water", 20)
        let tomorrow = alarm("Wake up", 7)
        let shown = HeldOrder.apply([soon, evening, tomorrow], held: [evening.id, tomorrow.id])
        #expect(shown.map(\.label) == ["Pass test", "Water", "Wake up"])
    }

    @Test func aNewAlarmBetweenTwoHeldOnesSitsBetweenThem() {
        let a = alarm("A", 8)
        let b = alarm("B", 9)
        let c = alarm("C", 10)
        #expect(HeldOrder.apply([a, b, c], held: [a.id, c.id]).map(\.label) == ["A", "B", "C"])
    }

    /// The held order wins for the alarms it holds: a switched-off alarm
    /// stays where it was tapped.
    @Test func theHeldOnesKeepTheirHeldOrder() {
        let a = alarm("A", 8)
        let b = alarm("B", 9)
        let c = alarm("C", 10)
        // B was switched off, so the fresh order puts it last.
        let shown = HeldOrder.apply([a, c, b], held: [a.id, b.id, c.id])
        #expect(shown.map(\.label) == ["A", "B", "C"])
    }

    @Test func aDeletedHeldAlarmLeavesNoGap() {
        let a = alarm("A", 8)
        let c = alarm("C", 10)
        #expect(HeldOrder.apply([a, c], held: [a.id, UUID(), c.id]).map(\.label) == ["A", "C"])
    }
}
