import Foundation

/// What the screens show of the delete queue.
public struct QueueState: Hashable, Sendable {
    public var decisions: [ItemID: Decision] = [:]
    /// Look-alike groups and bursts, with the keeper each one has now.
    public var groups: [PhotoGroup] = []
    public var pairs = CopyPairs()
    public var locks = Locks()
    /// The final review that can still be confirmed.
    public var openReview: Snapshot.ID?
    /// The request whose outcome is unknown. It is set while the iOS prompt is up.
    public var unresolved: Attempt?
    /// Decisions removed because their photo can no longer be fetched, since the user last saw the number.
    public var vanished = 0
    /// The last change is not on disk yet. The app tries again with the next one.
    public var isUnsaved = false

    public init() {}

    /// Oldest first.
    public var active: [Decision] { ordered.filter { $0.stale == nil } }
    /// What the queue lists under Needs another look.
    public var stale: [Decision] { ordered.filter { $0.stale != nil } }
    private var ordered: [Decision] {
        decisions.values.sorted { ($0.decidedAt, $0.item) < ($1.decidedAt, $1.item) }
    }
}

/// Why nothing was queued, kept or changed.
public enum DecisionRefusal: Error, Hashable, Sendable {
    /// Photos no longer returns it.
    case unavailable
    case locked(Set<Lock>)
    /// The user has to override these on this item.
    case needsOverride(Set<Protection>)
    /// The group's keeper holds a delete decision.
    case keeperQueued
    /// The group is no longer there. Its photos have been grouped again.
    case regrouped
    /// The copy has not passed both checks, or it or its original has changed since.
    case notAReplacement(CopyStanding)
}

/// What an action did besides the obvious, so the screen can say it.
public struct DecisionEffect: Hashable, Sendable {
    public var queued: Set<ItemID> = []
    /// Copies or originals whose own delete decision was removed, because their other half was queued.
    public var released: Set<ItemID> = []
    public var skippedProtected: Set<ItemID> = []
    public var skippedLocked: Set<ItemID> = []
    /// Decisions that need another look because of this action, with the reason: those that rested on the item,
    /// and the one that is held back once every photo of a group is queued.
    public var stale: [ItemID: StaleReason] = [:]
}

/// What came of opening the final review.
public enum ReviewOpening: Hashable, Sendable {
    /// - held: chosen items that are not in the list, with the reason.
    case opened(Snapshot, held: [ItemID: HoldReason])
    case refused(ReviewRefusal, held: [ItemID: HoldReason])
}

public enum HoldReason: Hashable, Sendable {
    case stale(StaleReason)
    case locked(Set<Lock>)
    /// The copy it is replaced by was touched, so its file has to be read again first.
    case copyBeingChecked
}

public enum ReviewRefusal: Hashable, Sendable {
    case nothingToSend
    /// RAW photos form a batch of their own.
    case mixesRAW
    /// RAW photos go last, and something else could still be sent.
    case rawGoesLast
}

/// What came of Confirm.
public enum Confirmation: Hashable, Sendable {
    case notSent(SendRefusal)
    /// Photos answered.
    case answered(AttemptSummary, failure: DeleteFailure?)
    /// Photos answered after the attempt had been closed because access was cut or the library replaced.
    case settledEarlier
}

public enum SendRefusal: Error, Hashable, Sendable {
    /// The list was voided, used or never opened.
    case noOpenReview
    case attemptUnresolved
    /// The user said they share a library and has not ticked that statement.
    case needsSharedLibraryTick
    /// The recheck found something, so the photos are back in the queue.
    case changed(RecheckFault)
    /// The attempt could not be written down, so nothing was asked of Photos.
    case journalFailed
    /// This build has no way to delete from the real library.
    case deletesSwitchedOff
}
