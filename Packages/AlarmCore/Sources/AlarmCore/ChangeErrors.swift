/// The errors the app has to say, and the one its message bar shows: the
/// last change that was not saved, or else the last sync's.
///
/// A change that fails is also the last sync's error, so the bar and a row
/// at the top of the list each said it, and Dismiss cleared one of the two
/// (code review, 2026-12-30).
public struct ChangeErrors: Equatable, Sendable {
    public enum Kind: Sendable {
        case event, alarm, countdown
    }

    public struct Failure: Equatable, Sendable {
        public var kind: Kind
        public var text: String
        /// The error its sync reported. Nil when the app refused the change
        /// itself.
        public var cause: APIError?
    }

    public enum Message: Equatable, Sendable {
        case change(Failure)
        case sync(APIError)
    }

    /// At most one of each kind, the newest last.
    private var failures: [Failure] = []
    private var dismissed: APIError?

    public init() {}

    /// Why the last change of this kind was not saved.
    public subscript(kind: Kind) -> Failure? { failures.first { $0.kind == kind } }

    public mutating func fail(_ kind: Kind, _ text: String, cause: APIError?) {
        failures.removeAll { $0.kind == kind }
        failures.append(Failure(kind: kind, text: text, cause: cause))
    }

    /// Forgets the last failure of this kind, and `sync` with it when that
    /// is the same error.
    public mutating func clear(_ kind: Kind, sync: APIError?) {
        guard let failure = self[kind] else { return }
        failures.removeAll { $0.kind == kind }
        if let sync, sync == failure.cause { dismissed = sync }
    }

    /// What the bar says when the last sync ended with `sync`.
    public func shown(sync: APIError?) -> Message? {
        if let failure = failures.last { return .change(failure) }
        guard let sync, sync != dismissed else { return nil }
        return .sync(sync)
    }

    /// Takes the message shown off the screen, and nothing that was not
    /// shown.
    public mutating func dismiss(sync: APIError?) {
        switch shown(sync: sync) {
        case .change(let failure)?: clear(failure.kind, sync: sync)
        case .sync(let error)?: dismissed = error
        case nil: break
        }
    }

    /// A sync error dismissed before this is shown when it happens again.
    public mutating func showSyncErrorsAgain() { dismissed = nil }
}
