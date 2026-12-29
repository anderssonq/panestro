/// Decides when what is on screen has really changed: a new state counts once it lasts `settle` seconds.
public struct ChangeWatch<State: Equatable> {
    public enum Answer: Equatable { case same, wait, changed }

    /// The last state that counted; nil when the next one must count as a change.
    public private(set) var last: State?
    private var candidate: (state: State, since: Double)?
    private let settle: Double

    public init(settle: Double) {
        self.settle = settle
    }

    /// Nothing is waiting to be confirmed or looked at again.
    public var isSettled: Bool { last != nil && candidate == nil }

    public mutating func look(_ state: State, now: Double) -> Answer {
        if state == last {
            candidate = nil // what appeared for a moment is gone
            return .same
        }
        guard let candidate, candidate.state == state else {
            candidate = (state, now)
            return .wait
        }
        guard now - candidate.since >= settle else { return .wait }
        last = state
        self.candidate = nil
        return .changed
    }

    /// The next look counts as a change.
    public mutating func forget() {
        last = nil
    }
}
