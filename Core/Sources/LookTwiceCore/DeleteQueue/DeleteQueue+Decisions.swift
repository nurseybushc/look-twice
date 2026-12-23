import Foundation

/// What the user does to photos, on any screen.
///
/// | Earlier | Later | Result |
/// | --- | --- | --- |
/// | none | Delete | a photo decision |
/// | none | Queue the others | a group decision |
/// | photo decision | Queue the others | unchanged |
/// | group decision | Delete | a photo decision |
/// | photo decision | Delete | unchanged, and an original queued as replaced stays tied to its copy |
/// | either | Keep, or made the keeper | none |
/// | either | its copy or its original is queued | none |
///
/// A stale decision counts as made again when the user acts on that photo again.
extension DeleteQueue {
    /// Queues one item for deletion.
    /// - Parameter overridden: the protections of this item that the user was shown and has just overridden. One
    ///   that has come up since then is asked about again.
    @discardableResult
    public func delete(_ id: ItemID, from source: DecisionSource, overriding overridden: Set<Protection> = [])
        throws(DecisionRefusal) -> DecisionEffect
    {
        try change { () throws(DecisionRefusal) in
            try decide(id, from: source, overriding: overridden, replacedBy: nil)
        }
    }

    /// Queues an original as replaced by its copy, so it is sent only while that copy is intact.
    @discardableResult
    public func deleteOriginal(replacedBy copy: ItemID, overriding overridden: Set<Protection> = [])
        throws(DecisionRefusal) -> DecisionEffect
    {
        let seen = look(at: [copy])
        guard let item = seen.items[copy] else { throw .unavailable }
        guard let original = copies.record(ofCopy: copy)?.original ?? seen.pairs.originals(of: copy).min() else {
            throw .unavailable
        }
        guard let originalItem = read([original])[original] else { throw .unavailable }
        let standing = standing(of: item, toward: originalItem)
        guard standing == .replacement else { throw .notAReplacement(standing) }
        let support = Support(item: copy, state: ItemState(item))
        return try change { () throws(DecisionRefusal) in
            try decide(original, from: .copies, overriding: overridden, replacedBy: support)
        }
    }

    /// How a copy stands toward an original it names, as the library shows both now. (Copy rule 4)
    func standing(of copy: LibraryItem, toward original: LibraryItem) -> CopyStanding {
        guard rules.hold(.replacementPassedBothChecks) else { return .replacement }
        guard let record = copies.record(ofCopy: copy.id), record.original == original.id else { return .notChecked }
        return record.standing(original: ItemState(original), copy: ItemState(copy))
    }

    private func decide(
        _ id: ItemID, from source: DecisionSource, overriding overridden: Set<Protection>, replacedBy: Support?
    ) throws(DecisionRefusal) -> DecisionEffect {
        let seen = look(at: Set([id] + (group(of: id)?.members ?? [])))
        voidReview(of: [id])
        guard let item = seen.items[id] else {
            forget(id)
            throw .unavailable
        }
        let state = ItemState(item)
        if rules.hold(.locksAndProtections) {
            let locks = locks.on(item)
            guard locks.isEmpty else { throw .locked(locks) }
        }
        if let earlier = decisions[id], earlier.stale == nil, !earlier.isGroupDecision {
            return DecisionEffect()
        }
        if rules.hold(.locksAndProtections), !state.protections.isSubset(of: overridden) {
            throw .needsOverride(state.protections)
        }
        var effect = DecisionEffect()
        let tie = replacedBy.map { ($0, nil) } ?? tie(of: decisions[id], to: item)
        record(
            Decision(
                item: id, replacedBy: tie?.copy, state: state, source: source,
                overridden: state.protections.intersection(overridden), decidedAt: now(), stale: tie?.stale),
            seen.pairs, &effect)
        return effect
    }

    /// An original queued as replaced stays tied to its copy when it is decided on again. Only a user who has been told
    /// that the copy is gone or changed decides on the original alone. One who has not, because the decision waited for
    /// another reason, is told now.
    private func tie(of earlier: Decision?, to original: LibraryItem) -> (copy: Support, stale: StaleReason?)? {
        guard let earlier, let support = earlier.replacedBy else { return nil }
        let wasTold = earlier.stale == .copyUnavailable || earlier.stale == .copyChanged
        guard let copy = read([support.item])[support.item] else { return wasTold ? nil : (support, .copyUnavailable) }
        switch standing(of: copy, toward: original) {
        case .replacement: break
        case .awaitingDigest where !wasTold: break
        // The final review names a copy that is there and is no tested replacement.
        default: return nil
        }
        return (Support(item: copy.id, state: ItemState(copy)), nil)
    }

    /// Queues every photo of a group except its keeper, against that keeper.
    /// - Parameter shown: the keeper the user was shown. A group can get another one just before a tap, and that tap
    ///   was not about it.
    @discardableResult
    public func queueOthers(
        in id: PhotoGroup.ID, keeping shown: ItemID? = nil
    ) throws(DecisionRefusal) -> DecisionEffect {
        guard let group = groups[id], shown == nil || shown == group.keeper else { throw .regrouped }
        return try change { () throws(DecisionRefusal) in try decideOthers(of: group) }
    }

    private func decideOthers(of group: PhotoGroup) throws(DecisionRefusal) -> DecisionEffect {
        let seen = look(at: Set(group.members))
        voidReview(of: group.members)
        guard let keeper = seen.items[group.keeper] else { throw .unavailable }
        guard decisions[keeper.id] == nil || !rules.hold(.keeperStays) else { throw .keeperQueued }
        let support = Support(item: keeper.id, state: ItemState(keeper))
        let locks = locks
        var effect = DecisionEffect()
        for member in group.members where member != keeper.id {
            guard let item = seen.items[member] else {
                forget(member)
                continue
            }
            // A decision made on the photo by itself is not replaced by one made on its group.
            if let earlier = decisions[member], !earlier.isGroupDecision { continue }
            let state = ItemState(item)
            if rules.hold(.locksAndProtections) {
                guard locks.on(item).isEmpty else {
                    effect.skippedLocked.insert(member)
                    continue
                }
                guard state.protections.isEmpty else {
                    effect.skippedProtected.insert(member)
                    continue
                }
            }
            if rules.hold(.keeperStays), seen.pairs.isCopy(keeper.id, of: member) { continue }
            record(
                Decision(item: member, scope: .group(keeper: support), state: state, source: .groups, decidedAt: now()),
                seen.pairs, &effect)
        }
        return effect
    }

    /// Leaves queued items out of the next batch, or takes them back in. The screens propose a list from this, and
    /// `openReview` freezes what they ask for.
    public func leaveOut(_ isLeftOut: Bool, _ ids: some Sequence<ItemID>) {
        for id in ids { decisions[id]?.isLeftOut = isLeftOut }
        settle()
    }

    /// Takes an item out of the queue. A Keep is not stored: it removes a decision and nothing more.
    public func keep(_ id: ItemID) throws(DecisionRefusal) {
        try refuseIfUnresolved([id])
        voidReview(of: [id])
        decisions[id] = nil
        settle()
    }

    /// Makes a photo its group's keeper. The group's group decisions were made against another one, so
    /// they go.
    public func makeKeeper(_ id: ItemID, in groupID: PhotoGroup.ID) throws(DecisionRefusal) {
        guard var group = groups[groupID], group.members.contains(id) else { throw .regrouped }
        try refuseIfUnresolved([id])
        defer { settle() }
        voidReview(of: group.members)
        guard read([id])[id] != nil else {
            forget(id)
            throw .unavailable
        }
        decisions[id] = nil
        guard group.keeper != id else { return }
        for member in group.members where decisions[member]?.isGroupDecision == true { decisions[member] = nil }
        group.keeper = id
        group.keeperWasChosen = true
        groups[groupID] = group
    }

    /// Keeps every photo of a group and lists it as reviewed.
    public func keepAll(in groupID: PhotoGroup.ID) throws(DecisionRefusal) {
        guard let group = groups[groupID] else { throw .regrouped }
        try refuseIfUnresolved(group.members)
        voidReview(of: group.members)
        for member in group.members { decisions[member] = nil }
        groups[groupID]?.isReviewed = true
        settle()
    }

    /// The mark decides where a group is listed. It protects no photo and blocks no action.
    public func setReviewed(_ isReviewed: Bool, _ groupID: PhotoGroup.ID) throws(DecisionRefusal) {
        guard groups[groupID] != nil else { throw .regrouped }
        groups[groupID]?.isReviewed = isReviewed
        settle()
    }

    /// The user has seen how many decisions were removed because their photos are gone.
    /// - Parameter count: the number they saw. More can have gone since.
    public func acknowledgeVanished(_ count: Int) {
        vanished = max(0, vanished - count)
        settle()
    }

    // MARK: Steps

    /// Runs a change and ends it, also when it was refused.
    private func change(
        _ work: () throws(DecisionRefusal) -> DecisionEffect
    ) throws(DecisionRefusal) -> DecisionEffect {
        let before = decisions
        let result = Result(catching: work)
        settle()
        var effect = try result.get()
        // About what is in an open request there is nothing to decide before the answer.
        let unresolved = locks.unresolved
        effect.stale = decisions.compactMapValues(\.stale).filter {
            !unresolved.contains($0.key) && (effect.queued.contains($0.key) || before[$0.key]?.stale == nil)
        }
        return effect
    }

    /// Stores a decision and takes away the one its other half held. (Copy rule 5)
    private func record(_ decision: Decision, _ pairs: CopyPairs, _ effect: inout DecisionEffect) {
        if rules.hold(.pairNeverBothQueued) {
            for partner in pairs.partners(of: decision.item) where decisions[partner] != nil {
                decisions[partner] = nil
                effect.released.insert(partner)
                effect.queued.remove(partner)
            }
        }
        decisions[decision.item] = decision
        effect.queued.insert(decision.item)
    }

    /// A photo in a request that has not been answered may be gone already, so it cannot be kept.
    private func refuseIfUnresolved(_ ids: [ItemID]) throws(DecisionRefusal) {
        guard rules.hold(.locksAndProtections), let attempt = attempts.open else { return }
        if !Set(attempt.items).isDisjoint(with: ids) { throw .locked([.unresolvedAttempt]) }
    }

    /// Whatever happens to a photo of the open list, or to something it rests on, voids that list.
    func voidReview(of ids: some Sequence<ItemID>) {
        if let list = snapshot, !list.isUsed, !list.concerned.isDisjoint(with: ids) { snapshot = nil }
    }

    /// Removes the decision of a photo that can no longer be fetched, and counts it for the queue to say.
    /// A photo in an open request is counted when the request is closed.
    func forget(_ id: ItemID) {
        guard decisions.removeValue(forKey: id) != nil else { return }
        if attempts.open?.items.contains(id) != true { vanished += 1 }
    }
}
