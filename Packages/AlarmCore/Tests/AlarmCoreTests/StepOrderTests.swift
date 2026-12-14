import Testing

@testable import AlarmCore

/// Move Up and Move Down on each step in the alarm editor.
@Suite struct StepOrderTests {
    @Test func aStepMovesUpOnePlace() {
        var steps = ["Medication", "Shower", "Dress"]
        #expect(StepOrder.move(&steps, at: 2, .up))
        #expect(steps == ["Medication", "Dress", "Shower"])
    }

    @Test func aStepMovesDownOnePlace() {
        var steps = ["Medication", "Shower", "Dress"]
        #expect(StepOrder.move(&steps, at: 0, .down))
        #expect(steps == ["Shower", "Medication", "Dress"])
    }

    @Test func theEndsDoNotMovePastTheList() {
        var steps = ["Medication", "Shower"]
        #expect(!StepOrder.move(&steps, at: 0, .up))
        #expect(!StepOrder.move(&steps, at: 1, .down))
        #expect(!StepOrder.move(&steps, at: 5, .up))
        #expect(!StepOrder.move(&steps, at: -1, .down))
        #expect(steps == ["Medication", "Shower"])
    }

    @Test func aButtonIsOnlyOfferedWhereTheStepCanGo() {
        #expect(!StepOrder.canMove(at: 0, .up, count: 3))
        #expect(StepOrder.canMove(at: 0, .down, count: 3))
        #expect(StepOrder.canMove(at: 2, .up, count: 3))
        #expect(!StepOrder.canMove(at: 2, .down, count: 3))
        #expect(!StepOrder.canMove(at: 0, .up, count: 1))
        #expect(!StepOrder.canMove(at: 0, .down, count: 1))
    }

    /// Each step keeps its own time after the item above it, so the order
    /// can change without retyping a time.
    @Test func aMovedStepKeepsItsOwnOffset() {
        var steps = [
            RoutineStep(label: "Medication", offsetMinutes: 5),
            RoutineStep(label: "Shower", offsetMinutes: 10),
        ]
        #expect(StepOrder.move(&steps, at: 1, .up))
        #expect(steps.map(\.label) == ["Shower", "Medication"])
        #expect(steps.map(\.offsetMinutes) == [10, 5])
    }

    /// A drag reports the place before which the step lands.
    @Test func aDraggedStepLandsBeforeTheStepItIsDroppedOn() {
        var steps = ["Medication", "Shower", "Dress", "Coffee"]
        #expect(StepOrder.move(&steps, from: 3, to: 1))
        #expect(steps == ["Medication", "Coffee", "Shower", "Dress"])
        #expect(StepOrder.move(&steps, from: 0, to: 4))
        #expect(steps == ["Coffee", "Shower", "Dress", "Medication"])
        #expect(StepOrder.move(&steps, from: 1, to: 3))
        #expect(steps == ["Coffee", "Dress", "Shower", "Medication"])
    }

    @Test func aDragThatEndsWhereItStartedChangesNothing() {
        var steps = ["Medication", "Shower", "Dress"]
        #expect(!StepOrder.move(&steps, from: 1, to: 1))
        #expect(!StepOrder.move(&steps, from: 1, to: 2))
        #expect(!StepOrder.move(&steps, from: 3, to: 0))
        #expect(!StepOrder.move(&steps, from: 0, to: 4))
        #expect(!StepOrder.move(&steps, from: 0, to: -1))
        #expect(steps == ["Medication", "Shower", "Dress"])
    }
}
