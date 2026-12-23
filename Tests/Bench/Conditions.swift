import LookTwiceCore

/// Whether work may run, in a test's hands.
public struct Conditions: WorkConditions {
    public let isOn = Broadcast(true)
    public init() {}
    public var allowsWork: Bool { isOn.value }
    public func updates() -> AsyncStream<Bool> { isOn.values() }
}
