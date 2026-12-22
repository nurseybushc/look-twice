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
            for reader in $0.readers.values { reader.yield(value) }
        }
    }

    /// The current value, then every change.
    public func values() -> AsyncStream<Value> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { reader in
            let id = UUID()
            state.withLock {
                $0.readers[id] = reader
                reader.yield($0.value)
            }
            reader.onTermination = { [weak self] _ in
                self?.state.withLock { $0.readers[id] = nil }
            }
        }
    }
}
