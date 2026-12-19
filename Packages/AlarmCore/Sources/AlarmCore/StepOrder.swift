import Foundation

/// Moves a step in its alarm's list: a place up or down from a button, or
/// to any place by a drag. Neb asked on 2026-12-03 to put steps in any
/// order, and on 2026-12-13 to drag a step by holding it.
public enum StepOrder {
    public enum Direction: Sendable {
        case up, down
    }

    public static func canMove(at index: Int, _ direction: Direction, count: Int) -> Bool {
        guard index >= 0, index < count else { return false }
        switch direction {
        case .up: return index > 0
        case .down: return index < count - 1
        }
    }

    /// False, and the list unchanged, when the step is already at that end.
    @discardableResult
    public static func move<Item>(_ items: inout [Item], at index: Int, _ direction: Direction) -> Bool {
        guard canMove(at: index, direction, count: items.count) else { return false }
        items.swapAt(index, direction == .up ? index - 1 : index + 1)
        return true
    }

    /// Moves the step at `source` to sit before the step now at
    /// `destination`, as a list's drag reports it. A destination of the
    /// count puts it last. False, and the list unchanged, when the step
    /// lands where it was or either place is outside the list.
    @discardableResult
    public static func move<Item>(_ items: inout [Item], from source: Int, to destination: Int) -> Bool {
        guard items.indices.contains(source), destination >= 0, destination <= items.count else { return false }
        let target = destination > source ? destination - 1 : destination
        guard target != source else { return false }
        items.insert(items.remove(at: source), at: target)
        return true
    }
}

/// A step renamed in place on its row. Neb asked on 2026-12-19, when a tap
/// on a step opened its check-off sheet, which has no name field.
public enum StepRename {
    /// The steps with step `id` named `name`, trimmed and cut to
    /// `RoutineStep.maxLabelLength`. Nil when the name is blank, unchanged,
    /// or no step has that id: the row keeps the old name and nothing is sent.
    public static func renamed(_ steps: [RoutineStep], id: UUID, to name: String) -> [RoutineStep]? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RoutineStep.maxLabelLength))
        guard !trimmed.isEmpty, let at = steps.firstIndex(where: { $0.id == id }), steps[at].label != trimmed
        else { return nil }
        var steps = steps
        steps[at].label = trimmed
        return steps
    }
}
