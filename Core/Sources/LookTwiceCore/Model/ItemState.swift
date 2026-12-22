import Foundation

/// An item's dates and flags at the moment something was decided about it.
public struct ItemState: Hashable, Codable, Sendable {
    public var modifiedAt: Date?
    public var contentChangedAt: Date?
    public var capturedAt: Date?
    public var isFavorite: Bool
    public var isEdited: Bool
    public var isRAW: Bool
    public var isBurstPick: Bool

    public init(
        modifiedAt: Date?, contentChangedAt: Date? = nil, capturedAt: Date? = nil, isFavorite: Bool = false,
        isEdited: Bool = false, isRAW: Bool = false, isBurstPick: Bool = false
    ) {
        self.modifiedAt = modifiedAt
        self.contentChangedAt = contentChangedAt
        self.capturedAt = capturedAt
        self.isFavorite = isFavorite
        self.isEdited = isEdited
        self.isRAW = isRAW
        self.isBurstPick = isBurstPick
    }

    public init(_ item: LibraryItem) {
        self.init(
            modifiedAt: item.modifiedAt, contentChangedAt: item.contentChangedAt, capturedAt: item.capturedAt,
            isFavorite: item.isFavorite, isEdited: item.isEdited, isRAW: item.isRAW, isBurstPick: item.isBurstPick
        )
    }

    /// Whether the content was edited or reverted between this state and a later one.
    ///
    /// `kind` is what Photos said about the change while the app was running. A change nobody classified
    /// counts as an edit, which is always the case for one found at the next launch.
    public func contentChanged(by later: ItemState, kind: ChangeKind?) -> Bool {
        if isEdited != later.isEdited || contentChangedAt != later.contentChangedAt { return true }
        if modifiedAt == later.modifiedAt { return false }
        return kind != .metadata
    }

    /// Whether something changed that this state does not show. A caption would do that, and so would a mark that was
    /// taken off and put on again.
    func changedUnseen(by later: ItemState) -> Bool {
        var visible = later
        visible.modifiedAt = modifiedAt
        return modifiedAt != later.modifiedAt && visible == self
    }

    public var protections: Set<Protection> {
        var found: Set<Protection> = []
        if isFavorite { found.insert(.favorite) }
        if isEdited { found.insert(.edited) }
        if isRAW { found.insert(.raw) }
        if isBurstPick { found.insert(.burstPick) }
        return found
    }
}

/// What a change notice says about one item.
public enum ChangeKind: String, Codable, Sendable {
    /// The image or video itself changed.
    case content
    /// Only its favorite mark, date or another property changed.
    case metadata
}

/// Why an item is never suggested, and is queued only by an override on that item.
public enum Protection: String, Codable, Sendable, CaseIterable, Comparable {
    case favorite, edited, raw, burstPick

    public static func < (a: Protection, b: Protection) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// Why an item cannot be queued at all.
public enum Lock: String, Codable, Sendable, CaseIterable, Comparable {
    /// The device delete matrix has not passed for RAW photos on this iOS version.
    case rawUntested
    /// The device delete matrix has not passed for bursts on this iOS version.
    case burstUntested
    /// It is in a delete request whose outcome is unknown.
    case unresolvedAttempt
    /// Its copy, or the item it was copied from, is in such a request.
    case otherHalfUnresolved
    /// A copy of it is being made.
    case copyJob

    public static func < (a: Lock, b: Lock) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
}
