/// Moves one step a place up or down in its alarm's list. The alarm editor
/// shows a Move Up and a Move Down button on each step. Neb asked on
/// 2026-12-03 to put steps in any order.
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
}
