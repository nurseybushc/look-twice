import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import Testing

@testable import LookTwice

/// In both bundles, because a person can run either alone.
@Suite struct LibraryTests {
    /// When this fails, every test that needs the library is left out, so that one mistake does not look like many.
    @Test func theLibraryHoldsFixturesAndNothingElse() {
        if let objection = Fixtures.objection { Issue.record("\(objection)") }
    }
}

/// The library in front of the tests.
enum Fixtures {
    static let photos = PhotoKitLibrary()

    /// Why the tests can't run here. The library is looked at once, and what they add are copies of fixtures.
    static let objection: String? =
        TestRun.objection()
        ?? (items().contains { $0.fileName?.hasPrefix("fixture-") == true }
            ? nil
            : """
            There is no fixture in this library. How to get them there is in CONTRIBUTING.md for a simulator, and in \
            Tests/DeviceTests/README.md for a device.
            """)

    static func everything() -> [ItemID: LibraryItem] { photos.items(Set(photos.identifiers())) }

    /// Everything in view but the smaller copies that earlier runs left, and a simulator's own photos. The oldest comes
    /// first, so that every run looks at the same ones.
    static func items() -> [LibraryItem] {
        let found = everything().values.filter { item in
            guard let name = item.fileName, CopyName(name) == nil else { return false }
            #if targetEnvironment(simulator)
            return name.hasPrefix("fixture-")
            #else
            return true
            #endif
        }
        return found.sorted { ($0.capturedAt ?? .distantPast, $0.id) < ($1.capturedAt ?? .distantPast, $1.id) }
    }

    /// The fixture made from this picture or film of the sample library.
    static func item(from sample: ItemID) -> LibraryItem? {
        items().first { ($0.fileName as NSString?)?.deletingPathExtension == "fixture-\(sample)" && !$0.isRAW }
    }

    /// The files a simulator was seeded with, by name. They are on the Mac it runs on.
    static func files() throws -> [String: URL] {
        guard let folder = ProcessInfo.processInfo.environment["FIXTURE_FOLDER"] else {
            try Test.cancel("FIXTURE_FOLDER does not say where the files are that this library was filled from.")
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: URL(filePath: folder, directoryHint: .isDirectory), includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles)
        return Dictionary(uniqueKeysWithValues: files.map { ($0.lastPathComponent, $0) })
    }
}

/// Keeps what a test has found with its results. CI and the commands for a device print every text among those.
func report(_ title: String, _ lines: [String], as name: String, sourceLocation: SourceLocation = #_sourceLocation) {
    Attachment.record(TestRun.report(title, lines), named: name + ".txt", sourceLocation: sourceLocation)
}

/// The kinds of items that Photos treats in ways of their own.
enum Kind: String, CaseIterable, CustomTestStringConvertible {
    case photo, screenshot, panorama
    case live = "Live Photo"
    case portrait = "photo with depth"
    case hdr = "HDR photo"
    case editedPhoto = "edited photo"
    case raw = "RAW photo"
    case pair = "RAW and JPEG pair"
    case burst = "photo of a burst"
    case video
    case recording = "screen recording"
    case slowMotion = "slow-motion video"
    case cinematic = "cinematic video"
    case spatial = "spatial photo or video"
    case editedVideo = "edited video"

    var testDescription: String { rawValue }

    func all() -> [LibraryItem] { Fixtures.items().filter(isOne) }

    func find() throws -> LibraryItem {
        guard let item = all().first else { try Test.cancel("There is no \(rawValue) here.") }
        return item
    }

    private func isOne(_ item: LibraryItem) -> Bool {
        switch self {
        case .photo:
            item.media == .photo && item.traits.isEmpty && !item.isRAW && !item.isEdited && item.burst == nil
        case .screenshot: item.traits.contains(.screenshot)
        case .panorama: item.traits.contains(.panorama)
        case .live: item.isLive
        case .portrait: item.traits.contains(.depth)
        case .hdr: item.traits.contains(.hdr)
        case .editedPhoto: item.media == .photo && item.isEdited && !item.isRAW && item.burst == nil
        case .raw: item.isRAW && !Kind.pair.isOne(item)
        case .pair: item.isRAW && item.files.contains { !$0.isRAW && [.photo, .alternatePhoto].contains($0.role) }
        case .burst: item.burst != nil
        case .video: item.media == .video && item.traits.isEmpty && !item.isEdited
        case .recording: item.traits.contains(.screenRecording)
        case .slowMotion: item.traits.contains(.slowMotion)
        case .cinematic: item.traits.contains(.cinematic)
        case .spatial: item.traits.contains(.spatial)
        case .editedVideo: item.media == .video && item.isEdited
        }
    }
}

extension ReviewEngine.Parts {
    /// The app's own parts for this library. They know nothing from earlier and keep nothing on disk. What a test has of
    /// its own it sets afterwards.
    static func onThisLibrary() -> Self {
        Self(
            library: PhotoKitLibrary(), deleter: nil, saver: PhotoKitCopySaver(), exporter: MediaExporter(),
            files: PhotoKitFiles(), analyzer: VisionAnalyzer(), store: MemoryStore(), attemptJournal: MemoryJournal(),
            copyJournal: MemoryJournal(), gates: Gates(),
            workspace: .temporaryDirectory.appending(component: UUID().uuidString))
    }
}
