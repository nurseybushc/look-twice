import Foundation
import Synchronization

/// A clock that moves one second with every reading, so no two events share a time.
public final class TestClock: Sendable {
    private let time = Mutex(Date(timeIntervalSinceReferenceDate: 800_000_000))
    public init() {}
    public var now: Date {
        time.withLock {
            $0 += 1
            return $0
        }
    }
    public func advance(by interval: TimeInterval) { time.withLock { $0 += interval } }
}
