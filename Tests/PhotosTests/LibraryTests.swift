import Foundation
import LookTwiceCore
import LookTwicePhotos
import Testing

@testable import LookTwice

/// What only a real Photos library can show. CI runs these on a simulator with a seeded library, and a person on
/// a test device whose library holds nothing but fixture photos.
@Suite struct LibraryTests {
    @Test func theLibraryIsNotOneOfAMac() {
        #expect(!ProcessInfo.processInfo.isiOSAppOnMac, "A Mac's photo library is a real one.")
    }

    /// When this fails, every test that needs the library is left out, so that one mistake does not look like many.
    @Test func theLibraryHoldsFixturesAndNothingElse() {
        if let objection = Fixtures.objection { Issue.record("\(objection)") }
    }
}

/// One test at a time, because some of them add items that another would count.
@Suite(.serialized, .enabled("The library is not one of fixtures.") { Fixtures.objection == nil })
struct OnFixtures {
    /// Each test takes whatever kinds of items are there. This one says which are not.
    @Test func whatIsHere() {
        let here = Kind.allCases.filter { !$0.all().isEmpty }
        let missing = Set(Kind.allCases).subtracting(here).map(\.rawValue).sorted().joined(separator: ", ")
        let lines = here.map { "\($0.rawValue): \($0.all().compactMap(\.fileName).sorted().joined(separator: ", "))" }
        Attachment.record(TestRun.report("Kinds of items", lines + ["missing: \(missing)"]), named: "kinds.txt")
        if !missing.isEmpty { Issue.record("Not tested, because there is none here: \(missing).", severity: .warning) }
    }
}

/// The library in front of the tests.
enum Fixtures {
    static let photos = PhotoKitLibrary()

    /// Why the tests can't run here. The library is looked at once, and what they add are copies of fixtures.
    static let objection: String? =
        TestRun.objection()
        ?? (items().contains { $0.fileName?.hasPrefix("fixture-") == true }
            ? nil : "There is no fixture in this library. Tests/DeviceTests/README.md says how to get them there.")

    /// Everything in view but the smaller copies that earlier runs left, and a simulator's own photos.
    static func items() -> [LibraryItem] {
        photos.items(Set(photos.identifiers())).values.filter { item in
            guard let name = item.fileName, CopyName(name) == nil else { return false }
            #if targetEnvironment(simulator)
            return name.hasPrefix("fixture-")
            #else
            return true
            #endif
        }
    }

    /// The fixture made from this picture or film of the sample library.
    static func item(from sample: ItemID) -> LibraryItem? {
        items().first { ($0.fileName as NSString?)?.deletingPathExtension == "fixture-\(sample)" && !$0.isRAW }
    }

    /// The files a simulator was seeded with, by name. They are on the Mac it runs on, and CI says where.
    static func files() throws -> [String: URL] {
        guard let folder = ProcessInfo.processInfo.environment["FIXTURE_FOLDER"] else {
            try Test.cancel("This compares the library with the files it was filled from, which only CI has.")
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: URL(filePath: folder, directoryHint: .isDirectory), includingPropertiesForKeys: nil)
        return Dictionary(uniqueKeysWithValues: files.map { ($0.lastPathComponent, $0) })
    }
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
        case .editedPhoto: item.media == .photo && item.isEdited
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
