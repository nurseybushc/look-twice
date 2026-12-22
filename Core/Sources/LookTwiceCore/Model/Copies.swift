import Foundation

/// The smaller item a copy job makes.
public enum CopyKind: String, Codable, Sendable, CaseIterable {
    /// A video re-encoded as HEVC at 1080p.
    case video1080
    /// A video re-encoded as HEVC at its own size.
    case videoOwnSize
    /// A Live Photo's still, byte for byte.
    case still

    public var isVideo: Bool { self != .still }
}

/// One copy job and the pair it made, folded from the copy journal.
public struct CopyRecord: Identifiable, Hashable, Codable, Sendable {
    /// The file that passed the check before saving.
    public struct CheckedFile: Hashable, Codable, Sendable {
        public var name: String
        public var length: Int64
        public var digest: String

        public init(name: String, length: Int64, digest: String) {
            self.name = name
            self.length = length
            self.digest = digest
        }
    }

    /// How the library check after saving came out.
    public enum Check: Hashable, Codable, Sendable {
        case passed
        case failed([CopyFault])
        /// Nothing was found wrong, but its file could not be read. The record still ties the two together, and the
        /// user can check the copy again.
        case unread
    }

    /// Why a job ended with nothing saved, as far as the app could see.
    public enum End: Hashable, Codable, Sendable {
        case interrupted
        case cancelled
        case failed([CopyFault])
    }

    public let id: UUID
    public let original: ItemID
    public let kind: CopyKind
    public let startedAt: Date
    /// The original when the job started, moved on past changes the app saw and knows were not edits.
    public var originalState: ItemState
    public var originalLength: Int64?
    public var file: CheckedFile?
    /// The new item. Its identifier is written before the save commits.
    public var copy: ItemID?
    public var check: Check?
    /// The copy when its file last had the checked digest.
    public var copyState: ItemState?
    /// The copy when it was last found edited or with another digest.
    public var copyChangedAt: ItemState?
    /// The original was edited or reverted after the job started, so the copy shows an earlier version.
    public var originalMovedOn = false
    public var end: End?

    public init(
        id: UUID, original: ItemID, kind: CopyKind, startedAt: Date, originalState: ItemState,
        originalLength: Int64? = nil
    ) {
        self.id = id
        self.original = original
        self.kind = kind
        self.startedAt = startedAt
        self.originalState = originalState
        self.originalLength = originalLength
    }

    /// The job still holds its original's lock.
    public var isRunning: Bool { end == nil && check == nil }
    /// The new item, unless the job ended without finding it.
    public var pairedCopy: ItemID? { end == nil ? copy : nil }

    /// Whether the original was edited or reverted since the job started, as far as the app can tell.
    func showsEarlierVersion(of original: LibraryItem) -> Bool {
        originalMovedOn || originalState.contentChanged(by: ItemState(original), kind: nil)
    }

    /// How the copy stands toward its original, as the library shows the two now.
    public func standing(original: ItemState, copy: ItemState) -> CopyStanding {
        switch check {
        case nil: return isRunning ? .unfinished : .notChecked
        case .unread: return .notChecked
        case .failed: return .failed
        case .passed: break
        }
        if originalMovedOn || originalState.contentChanged(by: original, kind: nil) { return .fromEarlierVersion }
        if copy.isEdited || copy == copyChangedAt { return .changed }
        return copy.modifiedAt == copyState?.modifiedAt ? .replacement : .awaitingDigest
    }
}

/// A property a copy did not keep, or a step that failed.
public enum CopyFault: String, Codable, Sendable, CaseIterable {
    // On the file, before anything is saved.
    case notDownloaded, logOrRAW, unreadable, exportFailed, noSpace, originalUnread
    case notSmaller, duration, pixelSize, frameRate, hdr, audio, cameraTags, stillBytes
    // While saving.
    case originalUnavailable, journalWriteFailed, saveFailed
    // In the library, after saving.
    case date, place, favorite, albums, stillSize, stillFlags, fileName, content, originalChanged
}

/// How a copy stands toward the original it names.
public enum CopyStanding: String, Codable, Sendable {
    /// It passed both checks, and neither it nor its original has changed since.
    case replacement
    /// Its modification date moved, so its file has to be read again before anything can rest on it.
    case awaitingDigest
    /// It has no check result: the pair was rebuilt from the file name, or after the save the copy was out of view or
    /// its file could not be read.
    case notChecked
    case failed
    /// It was edited, or its file no longer has the checked digest.
    case changed
    /// The original was edited later.
    case fromEarlierVersion
    /// The job is still running.
    case unfinished
}
