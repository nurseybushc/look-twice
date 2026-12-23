/// Both face counts for a photo that shows more faces than its keeper. nil when its gate is closed or one of the
/// two photos was never counted. It makes the user look again, and the queue knows nothing of it.
public struct OnlyHere: Hashable, Sendable {
    public let faces: Int
    public let keeperFaces: Int

    /// For a photo of a group, against the keeper the group has now.
    public init?(_ photo: ItemID, in group: PhotoGroup, rows: [ItemID: AssetRow], gates: Gates) {
        self.init(photo, against: group.keeper, rows, gates)
    }

    /// For an entry of the final review. Only a group decision has a keeper to compare with.
    public init?(_ entry: Snapshot.Entry, rows: [ItemID: AssetRow], gates: Gates) {
        guard case .group(let keeper) = entry.decision.scope else { return nil }
        self.init(entry.decision.item, against: keeper.item, rows, gates)
    }

    private init?(_ photo: ItemID, against keeper: ItemID, _ rows: [ItemID: AssetRow], _ gates: Gates) {
        guard gates.onlyHere, let faces = rows[photo]?.faceCount, let keeperFaces = rows[keeper]?.faceCount,
            faces > keeperFaces
        else { return nil }
        self.faces = faces
        self.keeperFaces = keeperFaces
    }
}
