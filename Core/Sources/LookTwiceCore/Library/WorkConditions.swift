/// Whether a scan or an export may run now. Both pause in Low Power Mode, at a serious thermal state, and
/// when the app leaves the foreground.
public protocol WorkConditions: Sendable {
    var allowsWork: Bool { get }
    /// The current value, then every change. It never ends by itself.
    func updates() -> AsyncStream<Bool>
}

extension WorkConditions {
    /// Returns once work may run.
    public func waitUntilAllowed() async throws {
        if allowsWork { return }
        for await allowed in updates() where allowed { return }
        try Task.checkCancellation()
    }
}

/// Work may always run, as in the sample tour.
public struct AlwaysAllowed: WorkConditions {
    public init() {}
    public var allowsWork: Bool { true }
    public func updates() -> AsyncStream<Bool> {
        AsyncStream { $0.yield(true) }
    }
}
