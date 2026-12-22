import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import Testing

@testable import LookTwice

#if targetEnvironment(simulator)
#error("The device tests need a test device and a person. Use the scheme LookTwice for a simulator.")
#endif

/// What only a real device can settle. A person runs these, on a test device whose library holds nothing but
/// fixture photos. CI only compiles them.
@Suite struct DeviceTests {
    @Test func theDeviceIsNotAMac() {
        #expect(!ProcessInfo.processInfo.isiOSAppOnMac, "A Mac's photo library is a real one.")
    }

    /// When this fails, everything else is left out.
    @Test func theLibraryHoldsFixturesAndNothingElse() {
        if let objection = Fixtures.objection { Issue.record("\(objection)") }
    }
}

/// One test at a time, because each asks the same person.
@Suite(.serialized, .enabled("The library is not one of fixtures.") { Fixtures.objection == nil }) struct OnADevice {}

/// The library of this device.
enum Fixtures {
    static let photos = PhotoKitLibrary()

    /// Why the tests can't run here. The library is looked at once, and what they add are copies of fixtures.
    static let objection = TestRun.objection()

    static func everything() -> [ItemID: LibraryItem] { photos.items(Set(photos.identifiers())) }

    /// The items of one kind, oldest first. A kind that is not there leaves the test out.
    static func all(_ kind: String, where isOne: (LibraryItem) -> Bool) throws -> [LibraryItem] {
        let found = everything().values.filter(isOne)
        if found.isEmpty { try Test.cancel("There is no \(kind) here.") }
        return found.sorted { ($0.capturedAt ?? .distantPast, $0.id) < ($1.capturedAt ?? .distantPast, $1.id) }
    }

    /// Photos with nothing special about them, so that nothing but the test itself stands in the way.
    static func plainPhotos() throws -> [LibraryItem] {
        try all("plain photo") { item in
            item.media == .photo && item.traits.isEmpty && item.burst == nil && ItemState(item).protections.isEmpty
                && CopyName(item.fileName ?? "") == nil
        }
    }
}

extension ReviewEngine {
    /// The app's own engine on this library. It knows nothing from earlier and keeps nothing on disk.
    static func onThisDevice(
        _ gates: Gates = Gates(), deleter: (any PhotoDeleter)? = nil, exporter: any CopyExporter = MediaExporter()
    ) async throws -> ReviewEngine {
        let engine = try await ReviewEngine(
            Parts(
                library: PhotoKitLibrary(), deleter: deleter, saver: PhotoKitCopySaver(), exporter: exporter,
                files: PhotoKitFiles(), analyzer: VisionAnalyzer(), store: MemoryStore(),
                attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(), gates: gates,
                workspace: .temporaryDirectory.appending(component: UUID().uuidString)))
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
