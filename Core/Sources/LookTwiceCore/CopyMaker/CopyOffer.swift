import Foundation

/// What a copy job could do with one item, and what the user has to know first.
public struct CopyOffer: Hashable, Sendable {
    /// Empty when the item is left out.
    public var kinds: [CopyKind] = []
    public var exclusion: CopyExclusion?
    /// The exclusion is `.noSaving` only because the video is not on this device, so the app could not look into it.
    public var isUnread = false
    /// What will not carry over, to say before the job starts.
    public var losses: [CopyLoss] = []
    /// The video is edited, and the copy makes its edits permanent.
    public var needsOverride = false

    public init() {}
}

/// Why an item is left out of copy jobs.
public enum CopyExclusion: String, Error, Codable, Sendable, CaseIterable {
    /// Neither a video nor a Live Photo.
    case noSmallerKind
    case slowMotion, cinematic, spatial
    /// A Live Photo set to loop, bounce or long exposure.
    case liveEffect
    /// No single file holds both its edit and everything its original carries.
    case editedLivePhoto
    /// Log or RAW video.
    case logOrRAW
    /// The video is on this device and cannot be read, so no copy of it could be checked.
    case unreadable
    case locked
    /// It is no larger than 1080p, and it is HEVC already or the app cannot see that it is not.
    case noSaving
    /// Photos gives no file name for it, or one too long to mark, so a copy could not name it.
    case unnamed
}

public enum CopyLoss: Hashable, Sendable {
    case motionAndSound
    /// Albums that do not accept additions.
    case albums([String])
    /// The app does not read or write what the user added in Photos, so it cannot tell whether there is any.
    case captionAndKeywords
}

extension CopyOffer {
    /// - Parameter facts: what a video's file holds, or why it could not be read. nil for a photo.
    init(
        _ item: LibraryItem, facts: Result<MediaFacts, ItemFileError>?, albums: Set<Placement.Album>, locks: Set<Lock>
    ) {
        exclusion = Self.exclusion(item, facts: facts, locks: locks)
        guard exclusion == nil else { return }
        if item.media == .video {
            if max(item.pixelWidth, item.pixelHeight) > FixedValues.hdLongEdge
                || min(item.pixelWidth, item.pixelHeight) > FixedValues.hdShortEdge
            {
                kinds.append(.video1080)
            }
            if case .success(let facts)? = facts, !facts.isHEVC { kinds.append(.videoOwnSize) }
        } else {
            kinds = [.still]
            losses.append(.motionAndSound)
        }
        guard !kinds.isEmpty else {
            exclusion = .noSaving
            isUnread = facts == .failure(.notOnDevice)
            return
        }
        needsOverride = item.isEdited
        let closed = albums.filter { !$0.acceptsAdditions }.map(\.title).sorted()
        if !closed.isEmpty { losses.append(.albums(closed)) }
        losses.append(.captionAndKeywords)
    }

    private static func exclusion(
        _ item: LibraryItem, facts: Result<MediaFacts, ItemFileError>?, locks: Set<Lock>
    ) -> CopyExclusion? {
        if item.media == .photo && !item.isLive { return .noSmallerKind }
        if item.traits.contains(.slowMotion) { return .slowMotion }
        if item.traits.contains(.cinematic) { return .cinematic }
        if item.traits.contains(.spatial) { return .spatial }
        if item.traits.contains(.liveEffect) { return .liveEffect }
        if item.isLive && item.isEdited { return .editedLivePhoto }
        if case .success(let facts)? = facts, !facts.dynamicRange.canBeCopied { return .logOrRAW }
        if case .failure(let error)? = facts, error != .notOnDevice { return .unreadable }
        if !locks.isEmpty { return .locked }
        if CopyName.make(for: item) == nil { return .unnamed }
        return nil
    }
}

extension CopyName {
    /// The name a copy of this item is saved under.
    /// - Parameter mayShowEdit: the item carries no edit now, and the copy may still show one.
    static func make(for item: LibraryItem, mayShowEdit: Bool = false) -> String? {
        guard let name = item.fileName else { return nil }
        let ownExtension = (name as NSString).pathExtension.lowercased()
        let ext = item.media == .video ? "mov" : (ownExtension.isEmpty ? "heic" : ownExtension)
        return make(original: name, isEdited: item.isEdited || mayShowEdit, extension: ext)
    }
}
