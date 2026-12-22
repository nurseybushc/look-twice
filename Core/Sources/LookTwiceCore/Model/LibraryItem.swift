import Foundation

/// What Photos reports about one item at one moment. It is read when it is needed and never stored:
/// `AssetRow` and `ItemState` are the parts the app keeps.
public struct LibraryItem: Identifiable, Hashable, Sendable {
    public enum Media: String, Codable, Sendable { case photo, video }

    public struct Traits: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let screenshot = Traits(rawValue: 1 << 0)
        public static let screenRecording = Traits(rawValue: 1 << 1)
        public static let live = Traits(rawValue: 1 << 2)
        public static let hdr = Traits(rawValue: 1 << 3)
        public static let depth = Traits(rawValue: 1 << 4)
        public static let panorama = Traits(rawValue: 1 << 5)
        public static let animated = Traits(rawValue: 1 << 6)
        public static let slowMotion = Traits(rawValue: 1 << 7)
        public static let timelapse = Traits(rawValue: 1 << 8)
        public static let cinematic = Traits(rawValue: 1 << 9)
        public static let spatial = Traits(rawValue: 1 << 10)
        /// A Live Photo set to loop, bounce or long exposure.
        public static let liveEffect = Traits(rawValue: 1 << 11)
    }

    public let id: ItemID
    public var media: Media
    public var traits: Traits
    public var capturedAt: Date?
    /// Moves on any change to the item, including its favorite mark and its date.
    public var modifiedAt: Date?
    /// Moves only when the content is edited or reverted.
    public var contentChangedAt: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var duration: TimeInterval
    public var isFavorite: Bool
    public var isEdited: Bool
    public var burst: String?
    /// The user picked this photo inside its burst.
    public var isBurstPick: Bool
    public var files: [LibraryFile]

    public init(
        id: ItemID, media: Media = .photo, traits: Traits = [], capturedAt: Date? = nil, modifiedAt: Date? = nil,
        contentChangedAt: Date? = nil, pixelWidth: Int = 0, pixelHeight: Int = 0, duration: TimeInterval = 0,
        isFavorite: Bool = false, isEdited: Bool = false, burst: String? = nil, isBurstPick: Bool = false,
        files: [LibraryFile] = []
    ) {
        self.id = id
        self.media = media
        self.traits = traits
        self.capturedAt = capturedAt
        self.modifiedAt = modifiedAt
        self.contentChangedAt = contentChangedAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.isFavorite = isFavorite
        self.isEdited = isEdited
        self.burst = burst
        self.isBurstPick = isBurstPick
        self.files = files
    }

    public var isLive: Bool { traits.contains(.live) }
    public var isRAW: Bool { files.contains(where: \.isRAW) }

    /// The name of the original file, which is where a copy carries its pairing.
    public var fileName: String? {
        files.first { $0.role == (media == .video ? .video : .photo) }?.name
    }
}

/// One file inside an item. A Live Photo holds a still and a video, and a photo can hold RAW and JPEG.
public struct LibraryFile: Hashable, Codable, Sendable {
    public enum Role: String, Codable, Sendable {
        case photo, video, audio, alternatePhoto, pairedVideo
        case fullSizePhoto, fullSizeVideo, fullSizePairedVideo
        case adjustmentData, adjustmentBasePhoto, adjustmentBaseVideo, adjustmentBasePairedVideo
        case photoProxy, other
    }

    public var role: Role
    public var name: String?
    /// The uniform type identifier.
    public var type: String
    public var isRAW: Bool
    /// The length iOS reports. nil means it reports none, not that the file is empty.
    public var byteCount: Int64?

    public init(role: Role, name: String?, type: String, isRAW: Bool = false, byteCount: Int64? = nil) {
        self.role = role
        self.name = name
        self.type = type
        self.isRAW = isRAW
        self.byteCount = byteCount
    }
}
