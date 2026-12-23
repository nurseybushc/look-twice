/// The last look before iOS is asked. It is handed what the library shows at this moment and compares it
/// with the list the user confirmed. One fault cancels the whole request.
///
/// The checks follow the safety contract and the table of what a delete rests on, in that order.
struct Recheck {
    let list: Snapshot
    /// Every photo, keeper and copy of the list, and every member of a group it touches, read just now.
    let items: [ItemID: LibraryItem]
    /// Pairs from the journal, the index, and the file names read just now.
    let pairs: CopyPairs
    let decisions: [ItemID: Decision]
    let groups: [PhotoGroup]
    let locks: Locks
    let copies: CopyJournal
    let rules: ContractRules

    /// nil when the list may be sent.
    var fault: RecheckFault? {
        for entry in list.entries {
            if let fault = photoFault(entry) ?? keeperFault(entry) ?? copyFault(entry) { return fault }
        }
        return batchFault
    }

    /// Rules 1, 2 and 5: the photo is as the user confirmed it, and may be sent.
    private func photoFault(_ entry: Snapshot.Entry) -> RecheckFault? {
        let decision = entry.decision
        guard let item = items[decision.item] else { return .photoUnavailable(decision.item) }
        // The list was read after the decision was validated, so it can hold a change the user has not decided on.
        guard ItemState(item) == ItemState(entry.item), ItemState(item) == decision.state,
            item.burst == entry.item.burst
        else { return .photoChanged(item.id) }
        guard decision.stale == nil, decisions[item.id] == decision else { return .decisionChanged(item.id) }
        if rules.hold(.locksAndProtections) {
            guard ItemState(item).protections.isSubset(of: decision.overridden) else { return .protected(item.id) }
            guard locks.on(item).isEmpty else { return .locked(item.id) }
        }
        return nil
    }

    /// Rule 4: a group decision is sent only while its keeper stays.
    private func keeperFault(_ entry: Snapshot.Entry) -> RecheckFault? {
        guard rules.hold(.keeperStays), case .group(let keeper) = entry.decision.scope else { return nil }
        guard let item = items[keeper.item], decisions[keeper.item] == nil, !list.items.contains(keeper.item),
            ItemState(item) == keeper.state, !pairs.isCopy(keeper.item, of: entry.decision.item)
        else { return .keeperGone(entry.decision.item) }
        return nil
    }

    /// Rule 7, first half: an original goes as replaced only while its copy is intact.
    private func copyFault(_ entry: Snapshot.Entry) -> RecheckFault? {
        guard rules.hold(.copyIntactAndPairsApart), let copy = entry.decision.replacedBy else { return nil }
        guard let record = copies.record(ofCopy: copy.item), record.original == entry.decision.item,
            let original = items[record.original], let item = items[copy.item], decisions[copy.item] == nil,
            record.standing(original: ItemState(original), copy: ItemState(item)) == .replacement
        else { return .copyNotIntact(entry.decision.item) }
        return nil
    }

    /// Rule 4 and rule 7, second halves: a group whose photos are all queued keeps its keeper, and no copy goes with its
    /// original.
    private var batchFault: RecheckFault? {
        let batch = Set(list.items)
        if rules.hold(.copyIntactAndPairsApart) {
            for item in list.items where !pairs.partners(of: item).isDisjoint(with: batch) { return .pairInBatch(item) }
        }
        if rules.hold(.keeperStays) {
            // The one photo that was not queued can have gone just now, before any notice.
            for group in groups {
                let keeper = group.heldBack(by: decisions) { items[$0] != nil }
                if let keeper, batch.contains(keeper) { return .groupEmptied(group.keeper) }
            }
        }
        let raw = list.items.filter { items[$0]?.isRAW == true }
        guard raw.isEmpty || raw.count == list.items.count else { return .mixesRAW }
        return nil
    }
}

/// What stopped a confirmed list, with the item it was found on.
public enum RecheckFault: Hashable, Sendable {
    case photoUnavailable(ItemID)
    case photoChanged(ItemID)
    case decisionChanged(ItemID)
    case protected(ItemID)
    case locked(ItemID)
    case keeperGone(ItemID)
    case copyNotIntact(ItemID)
    case pairInBatch(ItemID)
    case groupEmptied(ItemID)
    case mixesRAW
}
