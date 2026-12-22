import Foundation

/// The exact list one final review showed. It is used once, and it does not outlive the app.
public struct Snapshot: Identifiable, Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public let decision: Decision
        public let item: LibraryItem
        /// The smaller copies of this item in view, and how each one stands toward it.
        public let copies: [ItemID: CopyStanding]
        /// A smaller copy this app made, with no original in view.
        public let isOnlyVersion: Bool
    }

    public let id: UUID
    public let createdAt: Date
    /// In the order shown.
    public let entries: [Entry]
    /// Each keeper or copy that a delete in the list rests on, as it was when the list was frozen.
    public let supports: [ItemID: LibraryItem]
    /// Confirm waits for the Shared Library statement to be ticked.
    public let needsSharedLibraryTick: Bool
    public internal(set) var isUsed = false

    public var items: [ItemID] { entries.map(\.decision.item) }
    /// Every item whose change makes the list out of date.
    var concerned: Set<ItemID> { Set(items).union(supports.keys) }
}

/// One delete request, written to the journal before iOS is asked.
public struct Attempt: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let snapshot: UUID
    public let startedAt: Date
    public let items: [ItemID]
    /// The other half of each copy pair in the batch. Locked until the attempt is closed.
    public let otherHalves: Set<ItemID>
    /// The keepers and copies the batch rested on.
    public let supports: Set<ItemID>
}

/// What is left of an attempt once it is closed: counts and times, and no photo it tried to delete.
public struct AttemptSummary: Identifiable, Hashable, Codable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case removed
        case refused
        case failed
        /// No answer came, and the next launch closed it.
        case unanswered
        /// Photos access was cut while it was open.
        case accessReduced
        /// Every identifier the app knew stopped working.
        case libraryReplaced
    }

    public let id: UUID
    public let startedAt: Date
    public let closedAt: Date
    public let outcome: Outcome
    /// Gone after a success answer. Nothing else counts as a removal.
    public let removed: Int
    public let present: Int
    /// Could not be fetched, with no success answer. It may be deleted, hidden or out of the selection.
    public let notCheckable: Int
    /// Keepers and copies the batch rested on that were already missing when Photos said it was done.
    public let missingSupports: Int

    public var count: Int { removed + present + notCheckable }
}

/// The kept photos of one batch, watched for 30 days after it was removed or could not be checked.
public struct Watch: Identifiable, Hashable, Codable, Sendable {
    /// The attempt it follows.
    public let id: UUID
    public let sentAt: Date
    public let count: Int
    public let endsAt: Date
    /// Those not reported missing yet.
    public var supports: Set<ItemID>
    /// How many were.
    public var missing: Int
}

/// Something the app has to tell the user once, on the next screen or on Home.
public enum Notice: Hashable, Codable, Sendable {
    /// An attempt that ended without an answer from Photos. It holds no photos at all when the app could not read
    /// what it had written down about it.
    case attemptSettled(AttemptSummary)
    /// Photos or copies that a batch rested on can no longer be fetched. `missing` counts all of them so far.
    case keptItemMissing(batch: UUID, sentAt: Date, count: Int, missing: Int)
    /// Access was cut during a copy job, so a copy may have been saved.
    case copyMayBeSaved
    /// The library is a different one, so everything stored about the old one was erased.
    case libraryReplaced
}

extension Notice: Identifiable {
    /// What it is about. A later notice about the same thing takes the place of the earlier one.
    public enum ID: Hashable, Sendable {
        case attempt(UUID), keptItems(batch: UUID), copy, library
    }

    public var id: ID {
        switch self {
        case .attemptSettled(let summary): .attempt(summary.id)
        case .keptItemMissing(let batch, _, _, _): .keptItems(batch: batch)
        case .copyMayBeSaved: .copy
        case .libraryReplaced: .library
        }
    }
}

extension [Notice] {
    mutating func put(_ notice: Notice) {
        if let index = firstIndex(where: { $0.id == notice.id }) { self[index] = notice } else { append(notice) }
    }
}
