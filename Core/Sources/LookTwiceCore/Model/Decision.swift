import Foundation

/// The user's decision to delete one item. An item holds at most one.
public struct Decision: Identifiable, Hashable, Codable, Sendable {
    public enum Scope: Hashable, Codable, Sendable {
        /// Made on this item by itself, on any screen.
        case photo
        /// Made by Queue the others. It rests on the group's keeper.
        case group(keeper: Support)
    }

    public let item: ItemID
    public var scope: Scope
    /// The copy this original was queued as replaced by, if it was. The decision rests on it.
    public var replacedBy: Support?
    /// The item when it was decided, moved on past changes the app saw and knows were not edits.
    public var state: ItemState
    public var source: DecisionSource
    /// The protections that applied when the user overrode them on this item.
    public var overridden: Set<Protection>
    public var decidedAt: Date
    /// The user left it out of the next batch. It stays queued, and a new decision on this item is back in.
    public var isLeftOut = false
    /// Once set, only a new decision on this item or removing it clears this.
    public var stale: StaleReason?

    public init(
        item: ItemID, scope: Scope = .photo, replacedBy: Support? = nil, state: ItemState, source: DecisionSource,
        overridden: Set<Protection> = [], decidedAt: Date, stale: StaleReason? = nil
    ) {
        self.item = item
        self.scope = scope
        self.replacedBy = replacedBy
        self.state = state
        self.source = source
        self.overridden = overridden
        self.decidedAt = decidedAt
        self.stale = stale
    }

    public var id: ItemID { item }

    /// The keeper or copy that has to stay for this delete to be sent.
    public var restsOn: Support? {
        if case .group(let keeper) = scope { keeper } else { replacedBy }
    }

    public var isGroupDecision: Bool {
        if case .group = scope { true } else { false }
    }
}

/// A keeper or a copy that a delete rests on, as it was when that was decided.
public struct Support: Hashable, Codable, Sendable {
    public let item: ItemID
    public var state: ItemState

    public init(item: ItemID, state: ItemState) {
        self.item = item
        self.state = state
    }
}

/// The screen a decision was made on. The delete queue groups by it.
public enum DecisionSource: String, Codable, Sendable, CaseIterable {
    case groups, compare, videos, screenRecordings, screenshots, livePhotos, utility, months, copies
}

/// Why a decision needs another look.
public enum StaleReason: String, Codable, Sendable, CaseIterable {
    /// The item was edited, reverted, or changed in a way the app cannot classify.
    case edited
    case favorited
    /// A protection applied after the decision.
    case becameProtected
    /// The user overrode a mark that anyone can take off and put on again, and the photo has changed since. The app
    /// cannot tell whether it is still the same mark.
    case changedWhileProtected
    case becameLocked
    /// The keeper it was decided against can no longer be fetched.
    case keeperUnavailable
    case keeperEdited
    case keeperQueued
    /// The keeper turned out to be a copy of this item.
    case keeperIsItsCopy
    /// The item is no longer grouped with the keeper it was decided against.
    case regrouped
    /// Every photo of the group is queued, so this one is held back.
    case lastOfGroup
    case copyUnavailable
    /// The copy was edited, or its file no longer has the checked digest.
    case copyChanged
}
