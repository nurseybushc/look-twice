import Foundation

/// The other module that changes the library. It can add an item and nothing else.
public protocol CopySaver: Sendable {
    /// Saves one file as a new item with its original's date, place, favorite mark and albums.
    ///
    /// `willSave` runs inside the change request, before it commits, with the identifier the new item
    /// will have. If it throws, the request is given no file to save. If the original can no longer be
    /// fetched, nothing is saved and `willSave` is not called.
    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer
    /// Where each item was taken and which albums hold it. Albums are out of reach at limited access.
    func placements(of items: Set<ItemID>) -> [ItemID: Placement]
}

public struct CopyToSave: Hashable, Sendable {
    public var original: ItemID
    public var kind: CopyKind
    public var file: URL
    public var fileName: String

    public init(original: ItemID, kind: CopyKind, file: URL, fileName: String) {
        self.original = original
        self.kind = kind
        self.file = file
        self.fileName = fileName
    }
}

public enum SaveAnswer: Hashable, Sendable {
    case saved
    case originalUnavailable
    case journalWriteFailed
    case noSpace
    case failed(String)
}

public struct Placement: Hashable, Sendable {
    public struct Place: Hashable, Sendable {
        public var latitude: Double
        public var longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public struct Album: Hashable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var acceptsAdditions: Bool

        public init(id: String, title: String, acceptsAdditions: Bool) {
            self.id = id
            self.title = title
            self.acceptsAdditions = acceptsAdditions
        }
    }

    public var place: Place?
    public var albums: Set<Album>

    public init(place: Place? = nil, albums: Set<Album> = []) {
        self.place = place
        self.albums = albums
    }
}

/// Reads an original and writes a copy to a temporary file.
public protocol CopyExporter: Sendable {
    /// What an item's file holds, if that is on this device: this never downloads.
    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts
    /// Writes the copy, and reports the download and the export on the way. This is one of the two reads that may
    /// make iOS download from iCloud, because the user asked for it. Throws `CancellationError` when its task is
    /// cancelled, `ExportInterrupted` when iOS cut it short, and else an `ItemFileError`.
    func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws
    /// What the written file holds.
    func facts(ofFile file: URL) async throws -> MediaFacts
    /// The length and digest of the written file.
    func digest(ofFile file: URL) async throws -> FileDigest
}

/// iOS ended an export that had not failed, as it does when the app leaves the foreground.
public struct ExportInterrupted: Error {
    public init() {}
}

/// The properties a copy has to keep.
public struct MediaFacts: Hashable, Codable, Sendable {
    public enum DynamicRange: String, Codable, Sendable {
        case standard, hlg, hdr10, dolbyVision
        /// Footage that a smaller copy cannot hold. An export marks Log with other colors than it has.
        case log, raw

        public var canBeCopied: Bool { self != .log && self != .raw }
    }

    public var duration: TimeInterval
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var frameRate: Double
    public var dynamicRange: DynamicRange
    public var isHEVC: Bool
    /// The channel count of each audio track, in track order.
    public var audioChannels: [Int]
    /// Camera and lens tags, by name.
    public var cameraTags: [String: String]
    /// The sample bytes of every track, or nil when any track reports none. The file is always larger.
    public var trackLength: Int64?

    public init(
        duration: TimeInterval = 0, pixelWidth: Int = 0, pixelHeight: Int = 0, frameRate: Double = 0,
        dynamicRange: DynamicRange = .standard, isHEVC: Bool = false, audioChannels: [Int] = [],
        cameraTags: [String: String] = [:], trackLength: Int64? = nil
    ) {
        self.duration = duration
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.frameRate = frameRate
        self.dynamicRange = dynamicRange
        self.isHEVC = isHEVC
        self.audioChannels = audioChannels
        self.cameraTags = cameraTags
        self.trackLength = trackLength
    }
}

public struct FileDigest: Hashable, Codable, Sendable {
    public var length: Int64
    /// SHA-256, in hexadecimal.
    public var digest: String

    public init(length: Int64, digest: String) {
        self.length = length
        self.digest = digest
    }
}

/// Reads files that are already on the device. Nothing here downloads.
public protocol ItemFiles: Sendable {
    /// The digest of a saved copy's one file.
    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest
    /// The digest of a Live Photo's own still, which a still copy has to match byte for byte.
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest
    /// Streams every file of the item and counts its bytes, keeping none of them.
    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64
    /// The sample bytes of every track of a video, from the video's own index. nil when any track reports none.
    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64?
}

public enum ItemFileError: Error, Hashable, Sendable {
    /// The file is only in iCloud, and Photos may not download it for this read or could not.
    case notOnDevice
    case unavailable
    /// A copy that Photos now holds as more than one file.
    case notOneFile
    case noSpace
    /// A smaller copy cannot hold Log or RAW footage.
    case logOrRAW
    /// A video that is here, and still the app cannot tell what a copy of it has to keep.
    case unreadable
    case failed(String)
}

extension AnalysisSkip {
    /// Why there is no picture to compare. A photo that left the library meanwhile, or whose request was cancelled, is
    /// not called unreadable.
    public init(_ error: any Error) {
        if case .failed = error as? ItemFileError { self = .failed } else { self = .noLocalPreview }
    }
}
