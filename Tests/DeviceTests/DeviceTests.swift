import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import Testing

@testable import LookTwice

#if targetEnvironment(simulator)
#error("The device tests need a test device and a person. Use the scheme LookTwice for a simulator.")
#endif

/// What only a real device can settle. A person runs these, on a test device whose library holds nothing but fixture
/// photos. CI only compiles them. One test at a time, because each asks the same person.
@Suite(.serialized, .enabled("The library is not one of fixtures.") { Fixtures.objection == nil }) struct OnADevice {}

extension Fixtures {
    /// Photos with nothing special about them, so that nothing but the test itself stands in the way. Oldest first.
    static func plainPhotos() throws -> [LibraryItem] {
        let found = Kind.photo.all().filter { ItemState($0).protections.isEmpty }
        if found.isEmpty { try Test.cancel("There is no plain photo here.") }
        return found
    }
}

extension ReviewEngine {
    /// The app's own engine on this library. It knows nothing from earlier and keeps nothing on disk.
    static func onThisDevice(
        _ gates: Gates = Gates(), deleter: (any PhotoDeleter)? = nil, exporter: any CopyExporter = MediaExporter()
    ) async throws -> ReviewEngine {
        var parts = Parts.onThisLibrary()
        (parts.gates, parts.deleter, parts.exporter) = (gates, deleter, exporter)
        let engine = try await ReviewEngine(parts)
        await engine.start()
        await engine.finishWork()
        return engine
    }

    /// The final review of everything that is queued. None of it may be held back.
    func reviewQueue() async throws -> Snapshot {
        let queued = queue.updates.value.decisions.keys.sorted()
        let opening = await openReview(of: queued)
        guard case .opened(let list, held: [:]) = opening else { throw NoReview(opening: opening) }
        return list
    }

    struct NoReview: Error { let opening: ReviewOpening }
}
