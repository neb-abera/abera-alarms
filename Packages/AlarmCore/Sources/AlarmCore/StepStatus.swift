import Foundation

/// Where a step stands in its ring: rung and not checked off, still to
/// ring, or checked off. On 2026-11-23 Neb asked for rung and coming steps
/// to look apart at a glance, by color or a status mark, after the time
/// text alone left him reading each line.
public enum StepStatus: String, Sendable {
    case rang = "Rang"
    case coming = "Coming"
    case done = "Done"
    /// Not checked off, under a ring marked Done or Skipped: it does not
    /// ring. Neb's iPhone on 24 Dec 2026 showed such a step as Coming,
    /// "Rings today at 23:34", under a Done night routine.
    case notDone = "Not done"

    /// `answered` is true when the step's ring is marked Done or Skipped.
    public static func of(ringAt: Date, done: Bool, answered: Bool = false, now: Date) -> StepStatus {
        if done { return .done }
        if answered { return .notDone }
        return ringAt > now ? .coming : .rang
    }
}
