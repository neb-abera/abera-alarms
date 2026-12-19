import Foundation
import Testing

@testable import AlarmCore

/// A step renamed in place on its row (Neb, 2026-12-19).
@Suite struct StepRenameTests {
    let step = RoutineStep(id: UUID(), label: "Step", offsetMinutes: 5)
    let medication = RoutineStep(id: UUID(), label: "medication", offsetMinutes: 2)

    @Test func theNameChangesAndEverythingElseStays() throws {
        let renamed = try #require(StepRename.renamed([step, medication], id: step.id, to: "  Floss "))
        #expect(renamed.map(\.label) == ["Floss", "medication"])
        #expect(renamed[0].id == step.id)
        #expect(renamed[0].offsetMinutes == 5)
        #expect(renamed[1] == medication)
    }

    @Test func aBlankOrUnchangedNameSendsNothing() {
        #expect(StepRename.renamed([step], id: step.id, to: "   ") == nil)
        #expect(StepRename.renamed([step], id: step.id, to: "Step") == nil)
        #expect(StepRename.renamed([step], id: UUID(), to: "Floss") == nil)
    }

    @Test func aLongNameIsCutToTheLimit() throws {
        let long = String(repeating: "a", count: RoutineStep.maxLabelLength + 10)
        let renamed = try #require(StepRename.renamed([step], id: step.id, to: long))
        #expect(renamed[0].label.count == RoutineStep.maxLabelLength)
    }
}
