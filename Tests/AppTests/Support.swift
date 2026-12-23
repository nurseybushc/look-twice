import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// Waits for what happens by itself, and gives up long before the test's own time is over. So the test can still let
/// go of what it holds.
func until(_ location: SourceLocation = #_sourceLocation, _ isSo: () throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(60)
    while try !isSo() {
        try #require(ContinuousClock.now < end, "This did not come in time.", sourceLocation: location)
        try await Task.sleep(for: .milliseconds(2))
    }
}

extension Session {
    /// The sample photos, in an app that has read them.
    static func read() async throws -> Session {
        let session = try await OwnLibrary.inMemory(.full).open()
        await session.start()
        await session.engine.finishWork()
        try await until { session.hasWholeLibrary }
        return session
    }
}
