import Foundation

/// Where a step stands in its ring: rung and not checked off, still to
/// ring, or checked off. On 2026-11-23 Neb asked for rung and coming steps
/// to look apart at a glance, by color or a status mark, after the time
/// text alone left him reading each line.
///
/// Skipped is a step set aside for this ring alone (Neb's pick 1A,
/// 2026-12-22). Like Done it does not ring.
public enum StepStatus: String, Sendable {
    case rang = "Rang"
    case coming = "Coming"
    case done = "Done"
    case skipped = "Skipped"
    /// Not checked off, under a ring marked Done or Skipped: it does not
    /// ring. Neb's iPhone on 24 Dec 2026 showed such a step as Coming,
    /// "Rings today at 23:34", under a Done night routine.
    case notDone = "Not done"

    /// `answered` is true when the step's ring is marked Done or Skipped.
    /// A step skipped on its own reads Skipped before Done or Not done.
    public static func of(
        ringAt: Date, done: Bool, skipped: Bool = false, answered: Bool = false, now: Date
    ) -> StepStatus {
        if skipped { return .skipped }
        if done { return .done }
        if answered { return .notDone }
        return ringAt > now ? .coming : .rang
    }

    /// The status of a step with its check-off, if any.
    public static func of(
        ringAt: Date, completion: RoutineCompletion?, answered: Bool = false, now: Date
    ) -> StepStatus {
        of(
            ringAt: ringAt, done: completion != nil, skipped: completion?.skipped == true, answered: answered,
            now: now)
    }
}
