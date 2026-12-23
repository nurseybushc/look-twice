import Foundation
import LookTwiceFake
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The user's own library, with the sample photos in it, and what the app has stored about them. One launch after
/// another can open it.
struct OwnPhotos {
    let library: FakeLibrary
    let store = MemoryStore()
    let attempts = MemoryJournal()
    let copies = MemoryJournal()
    var gates = Gates.allClosed
    /// In place of the looks that the sample library has for its photos.
    var analyzer: (any ImageAnalyzer)?

    init(_ access: PhotosAccess = .full) async throws {
        let sample = try await OwnLibrary.inMemory(access).open()
        library = try #require(sample.pictures.media as? SampleMedia).library
    }

    /// The next launch.
    /// - Parameter reader: what stands between the app and the library.
    func session(through reader: (any PhotoLibrary)? = nil) async throws -> Session {
        let manifest = try SampleManifest.load()
        let looks = FakeAnalyzer()
        for item in manifest.items { if let look = item.look { looks.set(look: look, for: item.id) } }
        var parts = ReviewEngine.Parts(inMemory: library, analyzer: analyzer ?? looks, gates: gates)
        if let reader { parts.library = reader }
        (parts.store, parts.attemptJournal, parts.copyJournal) = (store, attempts, copies)
        return try await Session(parts, on: library)
    }

    /// The whole app at its next launch.
    /// - Parameter askForAccess: stands in for iOS.
    func app(
        through reader: (any PhotoLibrary)? = nil, askForAccess: @escaping () async -> Void = {}
    ) -> AppModel {
        let own = OwnLibrary {
            try await session(through: reader)
        } askForAccess: {
            await askForAccess()
        } chooseMore: {}
        let model = AppModel(own: own, container: nil)
        model.skipWelcome()
        return model
    }

    /// An earlier launch that read everything and was closed. The app hears of nothing that happens after it.
    func readBefore() async throws {
        let session = try await session()
        await session.start()
        await session.stop()
        try #require(store.rows().count == library.entries.count)
        library.holdNotices()
    }
}

extension AppModel {
    /// As if the user had closed the welcome. The app stores that, and nothing may be left of it: the UI tests start
    /// the same app after these.
    func skipWelcome() {
        showsWelcome = false
        UserDefaults.standard.removeObject(forKey: "hasSeenWelcome")
    }
}
