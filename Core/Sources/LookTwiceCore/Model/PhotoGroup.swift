import CryptoKit
import Foundation

/// Photos shown together with one suggested keeper: look-alikes, or the photos of one burst.
public struct PhotoGroup: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: Hashable, Codable, Sendable {
        case lookAlike(GroupingLevel)
        case burst(String)
    }

    /// Names the exact set of members, so a chosen keeper and a reviewed mark last while that set does.
    public struct ID: Hashable, Codable, Sendable, RawRepresentable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(members: some Sequence<ItemID>) {
            var hash = SHA256()
            for member in members.sorted() {
                hash.update(data: Data(member.rawValue.utf8))
                hash.update(data: Data([0]))
            }
            rawValue = hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    public let id: ID
    public let kind: Kind
    /// In capture order.
    public let members: [ItemID]
    /// Best first, by the keeper rules.
    public let ranking: [ItemID]
    /// For each member, the first field in which the top-ranked photo beats it. The top photo has none.
    public let lostOn: [ItemID: RankField]
    public internal(set) var keeper: ItemID
    /// The user picked the keeper. It lasts while the members stay the same.
    public internal(set) var keeperWasChosen: Bool
    /// The user kept the whole group. It decides where the group is listed and nothing else.
    public internal(set) var isReviewed: Bool
    /// The feature-print revision and threshold behind a look-alike group.
    public let revision: Int?
    public let threshold: Double?
    /// Names what the ranking was worked out from. While it stays the same the photos need no new scores,
    /// which matters after a relaunch, because the scores themselves are never stored.
    public let basis: String?

    /// - Parameter ranking: best first, and holding exactly the members.
    public init(
        kind: Kind, members: [ItemID], ranking: [ItemID], lostOn: [ItemID: RankField], revision: Int? = nil,
        threshold: Double? = nil, basis: String? = nil
    ) {
        precondition(members.count > 1 && Set(members) == Set(ranking) && ranking.count == members.count)
        id = ID(members: members)
        self.kind = kind
        self.members = members
        self.ranking = ranking
        self.lostOn = lostOn
        keeper = ranking[0]
        keeperWasChosen = false
        isReviewed = false
        self.revision = revision
        self.threshold = threshold
        self.basis = basis
    }

    public var isBurst: Bool {
        if case .burst = kind { true } else { false }
    }

    /// Why the keeper is the keeper.
    public var reason: Reason {
        keeperWasChosen ? .chosenByUser : .field(lostOn[ranking[1]] ?? .identifier)
    }

    /// Why the keeper beat this photo. nil for the keeper itself.
    public func reason(for member: ItemID) -> Reason? {
        guard member != keeper, members.contains(member) else { return nil }
        return keeperWasChosen ? .chosenByUser : .field(lostOn[member] ?? .identifier)
    }

    public enum Reason: Hashable, Sendable {
        case chosenByUser
        case field(RankField)
    }
}

/// The fields of the keeper sort key, in order.
public enum RankField: String, Codable, Sendable, CaseIterable {
    /// A favorite, or a photo the user picked inside its burst.
    case marked
    case edited
    case faces
    case aesthetics
    case pixels
    case captureTime
    case identifier

    /// The last two fields only break ties, so a line about them says the photos rank the same.
    public var isTieBreak: Bool { self == .captureTime || self == .identifier }
}
