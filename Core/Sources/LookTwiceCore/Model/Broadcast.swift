import Foundation
import Synchronization

/// The latest value of something, and a stream of it for each reader. A slow reader skips to the newest.
public final class Broadcast<Value: Sendable>: Sendable {
    private struct State {
        var value: Value
        var readers: [UUID: AsyncStream<Value>.Continuation] = [:]
    }

    private let state: Mutex<State>

    public init(_ value: Value) { state = Mutex(State(value: value)) }

    public var value: Value { state.withLock { $0.value } }

    public func send(_ value: Value) {
        state.withLock {
            $0.value = value
            // A reader that has ended is found here and does not take itself out. It ends under a lock of its task,
            // which a value on its way to it waits for, so taking the lock of this state there could hang both.
            for (id, reader) in $0.readers {
                if case .terminated = reader.yield(value) { $0.readers[id] = nil }
            }
        }
    }

    /// The current value, then every change.
    public func values() -> AsyncStream<Value> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { reader in
            state.withLock {
                $0.readers[UUID()] = reader
                reader.yield($0.value)
            }
        }
    }
}
