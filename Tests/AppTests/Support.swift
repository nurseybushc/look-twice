@testable import LookTwice
@testable import LookTwiceCore

/// Gives up when the time limit cancels the test.
func until(_ isSo: () throws -> Bool) async throws {
    while try !isSo() {
        try Task.checkCancellation()
        await Task.yield()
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
