import Foundation

/// What the app stores about one item. File names stay out, except the marked name of a copy.
public struct AssetRow: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var media: LibraryItem.Media
    public var traits: LibraryItem.Traits
    public var capturedAt: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var duration: TimeInterval
    public var state: ItemState
    public var burst: String?
    public var size: ItemSize
    /// The file name of a copy this app made, on this device or another.
    public var markedName: String?
    public var isUtility: Bool?
    /// The number of faces found, for a photo the keeper scorer has scored.
    public var faceCount: Int?
    public var analysis: Analysis

    public enum Analysis: Hashable, Codable, Sendable {
        /// Not compared yet, or its content changed since. Distances stored for it no longer count.
        case pending
        case analyzed
        case skipped(AnalysisSkip)
        /// A video. Only photos are compared.
        case notNeeded
    }

    public init(_ item: LibraryItem, size: ItemSize) {
        id = item.id
        media = item.media
        traits = item.traits
        capturedAt = item.capturedAt
        pixelWidth = item.pixelWidth
        pixelHeight = item.pixelHeight
        duration = item.duration
        state = ItemState(item)
        burst = item.burst
        self.size = size
        markedName = item.fileName.flatMap { CopyName($0) == nil ? nil : $0 }
        if item.media == .video {
            analysis = .notNeeded
        } else if item.traits.contains(.screenshot) || item.burst != nil || item.isRAW || item.capturedAt == nil {
            analysis = .skipped(.excludedType)
        } else {
            analysis = .pending
        }
    }

    /// Takes over what was found out about the same content earlier, which a favorite mark does not change.
    mutating func keepFindings(of earlier: AssetRow) {
        isUtility = earlier.isUtility
        faceCount = earlier.faceCount
        // What was left out for its kind, such as a photo without a date, is no longer of that kind.
        if analysis == .pending, earlier.analysis != .skipped(.excludedType) { analysis = earlier.analysis }
        if size.isEstimate && !(earlier.size.source == .estimate) { size = earlier.size }
    }
}

/// A size and where it came from, so a screen can never show an estimate as exact.
public struct ItemSize: Hashable, Codable, Sendable {
    public enum Source: String, Codable, Sendable {
        /// iOS reported the length of every file.
        case exact
        /// The app read the files and counted.
        case measured
        /// The sample bytes of a video's tracks. Shown as an estimate, because it leaves out the rest of the file.
        case tracks
        /// Worked out from pixel size, duration and media type.
        case estimate
    }

    public var bytes: Int64
    public var source: Source

    public init(bytes: Int64, source: Source) {
        self.bytes = bytes
        self.source = source
    }

    public var isEstimate: Bool { source == .tracks || source == .estimate }
}
