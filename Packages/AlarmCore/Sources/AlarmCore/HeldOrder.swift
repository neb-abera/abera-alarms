import Foundation

/// The Alarms tab holds its order after Done, Skip, Undo, or a switch, so
/// the row stays under the finger, until the next sync.
public enum HeldOrder {
    /// The alarms in `ordered`, with the held ones kept in `held`'s order.
    /// An alarm the held order does not know, such as one just added, goes
    /// right after the alarm before it in `ordered`, or first when none is.
    /// In build 470 it went last, and a one-time alarm for 09:34 sat after
    /// tomorrow's 07:30 (2026-12-21).
    public static func apply(_ ordered: [Routine], held: [UUID]) -> [Routine] {
        let present = Set(ordered.map(\.id))
        let byID = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        var shown = held.filter { present.contains($0) && seen.insert($0).inserted }.compactMap { byID[$0] }
        var previous: UUID?
        for routine in ordered {
            defer { previous = routine.id }
            guard !seen.contains(routine.id) else { continue }
            let at = previous.flatMap { id in shown.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
            shown.insert(routine, at: at)
            seen.insert(routine.id)
        }
        return shown
    }
}
