import Foundation

/// What a copy job could do with one item, and what the user has to know first.
public struct CopyOffer: Hashable, Sendable {
    /// Empty when the item is left out.
    public var kinds: [CopyKind] = []
    public var exclusion: CopyExclusion?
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
}

extension CopyOffer {
    /// - Parameter facts: what the original's file holds, or nil when it is not on this device.
    init(_ item: LibraryItem, facts: MediaFacts?, albums: Set<Placement.Album>, locks: Set<Lock>) {
        exclusion = Self.exclusion(item, facts: facts, locks: locks)
        guard exclusion == nil else { return }
        if item.media == .video {
            if max(item.pixelWidth, item.pixelHeight) > FixedValues.hdLongEdge
                || min(item.pixelWidth, item.pixelHeight) > FixedValues.hdShortEdge
            {
                kinds.append(.video1080)
            }
            if let facts, !facts.isHEVC { kinds.append(.videoOwnSize) }
            needsOverride = item.isEdited
        } else {
            kinds = [.still]
            losses.append(.motionAndSound)
        }
        if kinds.isEmpty { exclusion = .noSaving }
        let closed = albums.filter { !$0.acceptsAdditions }.map(\.title).sorted()
        if !closed.isEmpty { losses.append(.albums(closed)) }
    }

    private static func exclusion(_ item: LibraryItem, facts: MediaFacts?, locks: Set<Lock>) -> CopyExclusion? {
        if item.media == .photo && !item.isLive { return .noSmallerKind }
        if item.traits.contains(.slowMotion) { return .slowMotion }
        if item.traits.contains(.cinematic) { return .cinematic }
        if item.traits.contains(.spatial) { return .spatial }
        if item.traits.contains(.liveEffect) { return .liveEffect }
        if item.isLive && item.isEdited { return .editedLivePhoto }
        if facts?.dynamicRange.canBeCopied == false { return .logOrRAW }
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
