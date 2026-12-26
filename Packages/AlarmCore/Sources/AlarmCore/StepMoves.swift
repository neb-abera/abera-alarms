import Foundation

/// The one time rule for a step that moves, is copied, or goes. Neb asked
/// on 2026-12-21 to copy or move steps to other alarms with their times in
/// sequence, and picked on 2026-12-22 (1A 2A 3B 4A 5A):
///
/// - 3B: a step that lands in an alarm rings a gap after the item above
///   it. The gap starts as its own and can be changed before Move. The
///   steps after it keep their own gaps, so they ring that much later.
/// - 4A: when a step leaves, the steps after it close the gap.
///
/// Each step stores the minutes after the item above it, so both follow
/// from inserting and removing in the list. No step keeps a clock time
/// from its old place.
public enum StepMoves {
    public enum Kind: String, Sendable {
        case move = "Move"
        case copy = "Copy"
    }

    /// The two alarms' steps after a move or copy. Within one alarm both
    /// lists are the same.
    public struct Plan: Equatable, Sendable {
        public var source: [RoutineStep]
        public var target: [RoutineStep]
        /// The step as it now sits in the target: the moved step, or the copy.
        public var placed: RoutineStep
    }

    /// The steps with one gone. The steps after it close its gap (4A).
    public static func leaving(_ id: UUID, from steps: [RoutineStep]) -> [RoutineStep] {
        steps.filter { $0.id != id }
    }

    /// Moves or copies step `stepID` of `source` to sit right after the item
    /// `anchor` names in `target` (nil: right after the alarm's own ring),
    /// `gap` minutes after it. Pass the same alarm as both for a move within
    /// it. A copy is its own step with a new id: editing one leaves the
    /// other as it was.
    public static func place(
        _ stepID: UUID, _ kind: Kind, from source: Routine, to target: Routine, after anchor: UUID?, gap: Int
    ) -> Result<Plan, RoutineChaining.Refusal> {
        guard let step = source.steps.first(where: { $0.id == stepID }) else { return .failure(.noSuchStep) }
        let same = source.id == target.id
        if same, kind == .move, anchor == stepID { return .failure(.noSuchStep) }
        var placed = step
        placed.offsetMinutes = gap
        if kind == .copy { placed.id = UUID() }
        let sourceSteps = kind == .move ? leaving(stepID, from: source.steps) : source.steps
        var targetSteps = same ? sourceSteps : target.steps
        let index: Int
        if let anchor {
            guard let at = targetSteps.firstIndex(where: { $0.id == anchor }) else { return .failure(.noSuchStep) }
            index = at + 1
        } else {
            index = 0
        }
        targetSteps.insert(placed, at: index)
        guard targetSteps.count <= RoutineStep.maxSteps else { return .failure(.tooManySteps) }
        guard (0...RoutineStep.maxOffsetMinutes).contains(gap),
            targetSteps.reduce(0, { $0 + $1.offsetMinutes }) <= RoutineStep.maxOffsetMinutes
        else { return .failure(.tooLate) }
        return .success(Plan(source: same ? targetSteps : sourceSteps, target: targetSteps, placed: placed))
    }

    /// The places a step can go in `target`: after the alarm's own ring
    /// (nil), then after each step, leaving out the step itself when it
    /// moves within its own alarm.
    public static func anchors(for stepID: UUID, _ kind: Kind, from source: Routine, in target: Routine) -> [UUID?] {
        let skip = source.id == target.id && kind == .move ? stepID : nil
        return [nil] + target.steps.map(\.id).filter { $0 != skip }.map { Optional($0) }
    }

    /// The anchor that keeps a step where it is in its own alarm: the item
    /// above it. Nil when it is first.
    public static func currentAnchor(of stepID: UUID, in routine: Routine) -> UUID? {
        guard let at = routine.steps.firstIndex(where: { $0.id == stepID }), at > 0 else { return nil }
        return routine.steps[at - 1].id
    }
}
