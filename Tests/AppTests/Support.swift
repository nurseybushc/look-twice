import Dispatch
import LookTwiceFake
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// Whether something comes by itself. This gives up long before the test's own time is over, so the test can still let
/// go of what it holds.
func comes(_ isSo: () throws -> Bool) async throws -> Bool {
    let end = ContinuousClock.now + .seconds(60)
    while true {
        let start = ContinuousClock.now
        if try isSo() { return true }
        if start > end { return false }
        // A look at a picture takes a while, and the app needs the same thread for what is still to come.
        try await Task.sleep(for: max(.milliseconds(2), .now - start))
    }
}

func until(_ location: SourceLocation = #_sourceLocation, _ isSo: () throws -> Bool) async throws {
    try #require(await comes(isSo), "This did not come in time.", sourceLocation: location)
}

extension AppModel {
    /// The app on this one session of the user's own library.
    convenience init(_ session: Session) {
        self.init(own: OwnLibrary { session } askForAccess: {} chooseMore: {}, container: nil)
    }
}

extension Session {
    /// A session on a library in memory, with the pictures of the sample photos.
    convenience init(_ parts: ReviewEngine.Parts, on library: FakeLibrary) async throws {
        self.init(engine: try await ReviewEngine(parts), media: SampleMedia(library: library, manifest: try .load()))
    }

    /// Asks Photos to delete these. There is never an answer.
    func send(
        _ items: ItemID..., from library: FakeLibrary, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        library.onPrompt { _ in .noAnswer(removing: false) }
        let opening = await engine.openReview(of: items)
        guard case .opened(let list, _) = opening else { throw NoReview(opening: opening) }
        var refusal: SendRefusal?
        Task { if case .notSent(let why) = await engine.queue.confirm(list.id) { refusal = why } }
        try await until(sourceLocation) {
            try #require(refusal == nil, "Photos was not asked.", sourceLocation: sourceLocation)
            return engine.queue.updates.value.unresolved != nil
        }
    }

    /// Keeps the queue at work until the test lets it go, as a large batch does for a while. It does one thing after
    /// the other, so all that is asked of it meanwhile has to wait.
    func holdQueue() async -> DispatchSemaphore {
        let end = DispatchSemaphore(value: 0)
        await withCheckedContinuation { begun in Task { await engine.queue.work(until: end, begun) } }
        return end
    }

    private struct NoReview: Error { let opening: ReviewOpening }

    /// The sample photos, in an app that has read them.
    static func read() async throws -> Session {
        let session = try await OwnLibrary.inMemory(.full).open()
        await session.start()
        await session.engine.finishWork()
        try await until { session.hasWholeLibrary }
        return session
    }
}

extension DeleteQueue {
    fileprivate func work(until end: DispatchSemaphore, _ begun: CheckedContinuation<Void, Never>) {
        begun.resume()
        end.wait()
    }
}
