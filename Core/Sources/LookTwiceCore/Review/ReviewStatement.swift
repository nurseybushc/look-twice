/// One thing the final review says about deleting its list. The wording is the app's.
public enum ReviewStatement: Hashable, Sendable {
    /// iCloud Photos carries the delete to all of the account's devices.
    case everyDevice
    /// How long Recently Deleted usually keeps the photos, and that it may not keep them at all.
    case recentlyDeleted
    /// In a Shared Library the photos go for everyone. Confirm waits for a tick when the user shares one.
    case sharedLibrary(needsTick: Bool)
    /// A Live Photo goes together with its video.
    case livePhotos
    /// A RAW photo goes together with any JPEG beside it.
    case rawPhotos
    /// A smaller copy does not bring back an original's quality.
    /// - untested: the copies that are no tested replacement, each to be named.
    /// - mentionsPersonalLibrary: the user shares a library, and copies are never in the shared one.
    case originalsWithCopy(untested: [UntestedCopy], mentionsPersonalLibrary: Bool)
    /// No original of these copies is in view, so each is the only version left of its photo or video.
    case onlyVersions([ItemID])
    /// What a delete rests on may have been deleted elsewhere, before this device has heard of it.
    case supportMayBeGone

    public struct UntestedCopy: Hashable, Sendable {
        /// The item on the list.
        public let original: ItemID
        public let copy: ItemID
    }

    /// The statements for a list, in the order they are shown.
    ///
    /// A list stays as it was frozen while the library moves on. When the original of a listed copy goes out of
    /// view, the list is not void, and its copy has become the only version. So work the statements out again
    /// whenever the rows, the pairs or the records change, and compare: once they differ from the ones on screen, the
    /// user has not read what now holds.
    /// - Parameter records: every copy job on record.
    public static func all(
        for list: Snapshot, rows: [ItemID: AssetRow], pairs: CopyPairs, records: [CopyRecord]
    ) -> [ReviewStatement] {
        var hasCopies = false
        var untested: [UntestedCopy] = []
        var onlyVersions: [ItemID] = []
        for entry in list.entries {
            let item = entry.decision.item
            for copy in pairs.copies(of: item).sorted() {
                hasCopies = true
                if !isTested(copy, for: entry, rows, records) {
                    untested.append(UntestedCopy(original: item, copy: copy))
                }
            }
            if isOnlyVersion(entry, rows, pairs) { onlyVersions.append(item) }
        }

        var statements: [ReviewStatement] = [
            .everyDevice, .recentlyDeleted, .sharedLibrary(needsTick: list.needsSharedLibraryTick),
        ]
        if list.entries.contains(where: \.item.isLive) { statements.append(.livePhotos) }
        if list.entries.contains(where: \.item.isRAW) { statements.append(.rawPhotos) }
        if hasCopies {
            statements.append(
                .originalsWithCopy(untested: untested, mentionsPersonalLibrary: list.needsSharedLibraryTick))
        }
        if !onlyVersions.isEmpty { statements.append(.onlyVersions(onlyVersions)) }
        if list.entries.contains(where: { $0.decision.restsOn != nil }) { statements.append(.supportMayBeGone) }
        return statements
    }

    /// Any change to a copy that the delete rests on voids the list, so that one is as it was found. Another copy was
    /// a replacement when the list was frozen, and has to be one still.
    private static func isTested(
        _ copy: ItemID, for entry: Snapshot.Entry, _ rows: [ItemID: AssetRow], _ records: [CopyRecord]
    ) -> Bool {
        if copy == entry.decision.replacedBy?.item { return true }
        guard entry.copies[copy] == .replacement, let row = rows[copy],
            let record = records.first(where: { $0.pairedCopy == copy })
        else { return false }
        return switch record.standing(original: ItemState(entry.item), copy: row.state) {
        // A row can be a moment behind the record. A file that did change is found when it is read again.
        case .replacement, .awaitingDigest: true
        case .notChecked, .failed, .changed, .fromEarlierVersion, .unfinished: false
        }
    }

    /// The list was read from the library itself and the index can be a moment behind, so what the list found
    /// stands, and the index can only add to it.
    private static func isOnlyVersion(_ entry: Snapshot.Entry, _ rows: [ItemID: AssetRow], _ pairs: CopyPairs) -> Bool {
        if entry.isOnlyVersion { return true }
        guard let name = entry.item.fileName, CopyName(name) != nil else { return false }
        return pairs.originals(of: entry.decision.item).allSatisfy { rows[$0] == nil }
    }
}
