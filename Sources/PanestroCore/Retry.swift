/// When to ask again an app that does not answer. Each question can hold the main thread for a second, so
/// the wait grows, but only when the app was really asked and was late again.
public struct Retry: Equatable, Sendable {
    private static let patience = 3 // late answers before it counts as an app that refuses
    private static let longest = 16.0 // seconds

    private var tries = 0
    private var next = 0.0

    public init() {}

    public var hasGivenUp: Bool { tries > Self.patience }

    public func isDue(_ now: Double) -> Bool { now >= next }

    public mutating func wasLate(_ now: Double) {
        guard isDue(now) else { return }
        next = now + min(Double(1 << min(tries, 10)), Self.longest)
        tries += 1
    }
}
