import Foundation

public protocol NeoifyClock: Sendable {
    func monotonicNow() -> ContinuousClock.Instant
    func wallNow() -> Date
    func sleep(for duration: Duration) async throws
}

public struct SystemNeoifyClock: NeoifyClock, Sendable {
    private let clock = ContinuousClock()

    public init() {}

    public func monotonicNow() -> ContinuousClock.Instant {
        clock.now
    }

    public func wallNow() -> Date {
        Date()
    }

    public func sleep(for duration: Duration) async throws {
        try await clock.sleep(for: duration)
    }
}

public extension Duration {
    var timeIntervalSeconds: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + (TimeInterval(attoseconds) / 1e18)
    }

    var millisecondsInt: Int {
        Int((timeIntervalSeconds * 1000.0).rounded())
    }
}
