import Foundation

/// How the queue follows the library, the index and Photos access.
extension DeleteQueue {
    /// The library changed while the app was running. An open list that holds something the change
    /// touched is void at once.
    public func libraryChanged(_ notice: LibraryNotice) {
        if let list = snapshot, !list.isUsed,
            !notice.isComplete || !notice.touched.isDisjoint(with: list.concerned)
        {
            snapshot = nil
        }
        validate(notice.isComplete ? notice.touched : nil, kinds: notice.kinds)
    }

    /// The app came back, and these items changed while it was away. An open list that holds one of them is
    /// void, and a decision whose photo is gone is removed. What kind of change the rest had comes with
    /// the notice Photos sends next. If none comes, the next validation counts it as an edit.
    /// - Parameter touched: nil when Photos cannot say what changed.
    public func libraryChangedWhileAway(_ touched: Set<ItemID>?) {
        // At limited access Photos never says, but the notice still comes.
        guard touched != nil || library.access() == .limited else { return validate() }
        if let touched, let list = snapshot, !list.isUsed, !touched.isDisjoint(with: list.concerned) { snapshot = nil }
        let known = touched ?? knownItems
        let found = library.items(known)
        validate(known.filter { found[$0] == nil })
    }

    /// Compares decisions and copy records with the library, and marks what no longer stands.
    /// - Parameters:
    ///   - touched: the items that may have changed, or nil for all of them.
    ///   - kinds: what Photos said about each change. A change without a kind counts as an edit, which is
    ///     every change found at launch.
    public func validate(_ touched: Set<ItemID>? = nil, kinds: [ItemID: ChangeKind] = [:]) {
        var concerned: Set<ItemID> = []
        func include(_ items: [ItemID]) {
            if touched.map({ !$0.isDisjoint(with: items) }) ?? true { concerned.formUnion(items) }
        }
        for decision in decisions.values { include([decision.item] + (decision.restsOn.map { [$0.item] } ?? [])) }
        for record in copies.records { include(record.halves) }
        for group in groups(touching: decisions.keys) { include(group.members) }

        let found = read(concerned)
        followCopies(concerned, found, kinds)
        for id in decisions.keys where concerned.contains(id) && found[id] == nil { forget(id) }
        let locks = locks
        // A photo can be read on account of another one. What its own delete rests on was not read then, and that
        // is not the same as gone.
        for (id, decision) in decisions
        where decision.stale == nil && concerned.contains(id)
            && decision.restsOn.map({ concerned.contains($0.item) }) ?? true
        {
            decisions[id] = validated(decision, found, kinds, locks)
        }
        // One that waits for another reason says so when what it rested on has gone since. Otherwise the user would
        // decide again without knowing it.
        for (id, decision) in decisions where decision.stale != nil && concerned.contains(id) {
            guard let support = decision.restsOn, concerned.contains(support.item), found[support.item] == nil else {
                continue
            }
            decisions[id]?.stale = decision.isGroupDecision ? .keeperUnavailable : .copyUnavailable
        }
        settle()
    }

    /// The decision as it stands now: stale with the first reason that applies, or moved on to the present
    /// state when all that changed was a favorite mark taken off, a date or the like.
    private func validated(
        _ earlier: Decision, _ found: [ItemID: LibraryItem], _ kinds: [ItemID: ChangeKind], _ locks: Locks
    ) -> Decision {
        guard let item = found[earlier.item] else { return earlier }
        var decision = earlier
        func stale(_ reason: StaleReason) -> Decision {
            var decision = earlier
            decision.stale = reason
            return decision
        }

        let state = ItemState(item)
        if decision.state.contentChanged(by: state, kind: kinds[item.id]) { return stale(.edited) }
        if rules.hold(.locksAndProtections) {
            let added = state.protections.subtracting(decision.overridden)
            if added.contains(.favorite) { return stale(.favorited) }
            if !added.isEmpty { return stale(.becameProtected) }
            // A mark that is still on may have been taken off and put back since the user overrode it, and then it
            // counts anew. Whatever else changed says nothing about that. (Rule 5)
            let marks = state.protections.intersection([.favorite, .burstPick])
            if decision.state.modifiedAt != state.modifiedAt, !marks.isEmpty { return stale(.changedWhileProtected) }
            // Its own open request locks a photo without changing what was decided about it.
            if !locks.on(item).subtracting([.unresolvedAttempt]).isEmpty { return stale(.becameLocked) }
        }
        decision.state = state
        // An override counts only for a protection that stays. If the mark comes back, it is asked for again.
        decision.overridden.formIntersection(state.protections)

        if rules.hold(.keeperStays), case .group(let keeper) = decision.scope {
            guard let item = found[keeper.item] else { return stale(.keeperUnavailable) }
            let state = ItemState(item)
            if keeper.state.contentChanged(by: state, kind: kinds[item.id]) { return stale(.keeperEdited) }
            decision.scope = .group(keeper: Support(item: item.id, state: state))
        }
        if rules.hold(.copyIntactAndPairsApart), let support = decision.replacedBy {
            guard let copy = found[support.item] else { return stale(.copyUnavailable) }
            switch standing(of: copy, toward: item) {
            case .replacement: decision.replacedBy = Support(item: copy.id, state: ItemState(copy))
            case .awaitingDigest: break
            case .fromEarlierVersion: return stale(.edited)
            case .notChecked, .failed, .changed, .unfinished: return stale(.copyChanged)
            }
        }
        return decision
    }

    /// Keeps the copy records true to the library. A check result holds only while both halves of the
    /// pair are in view and the original has not been edited since.
    private func followCopies(_ read: Set<ItemID>, _ found: [ItemID: LibraryItem], _ kinds: [ItemID: ChangeKind]) {
        var lost: Set<UUID> = []
        for record in copies.records where read.isSuperset(of: record.halves) {
            if !record.isRunning, record.halves.contains(where: { found[$0] == nil }) {
                lost.insert(record.id)
            } else if let original = found[record.original] {
                let state = ItemState(original)
                copies.note(record.id) {
                    if $0.originalState.contentChanged(by: state, kind: kinds[original.id]) {
                        $0.originalMovedOn = true
                    } else if !$0.originalMovedOn {
                        $0.originalState = state
                    }
                }
            }
        }
        copies.drop(lost)
    }

    // MARK: Groups and pairs

    /// Takes over the groups as they are after a regroup.
    ///
    /// A chosen keeper and a reviewed mark last while a group's members stay the same. A group decision
    /// lasts while its photo is grouped with the same keeper. Photo decisions are not touched.
    /// - Parameter levelChanged: look-alike groups were made at another level, so their group decisions go.
    public func update(groups new: [PhotoGroup], levelChanged: Bool = false) {
        let old = groups
        groups = [:]
        groupOf = [:]
        for var group in new {
            if let earlier = old[group.id] {
                if earlier.keeperWasChosen {
                    group.keeper = earlier.keeper
                    group.keeperWasChosen = true
                }
                group.isReviewed = earlier.isReviewed
            }
            groups[group.id] = group
            for member in group.members { groupOf[member] = group.id }
        }
        gone.formIntersection(groupOf.keys)

        let grouped = decisions.values.filter(\.isGroupDecision)
        let bursts = levelChanged ? library.items(Set(grouped.map(\.item))).filter { $0.value.burst != nil } : [:]
        for decision in grouped {
            guard case .group(let keeper) = decision.scope else { continue }
            if levelChanged, bursts[decision.item] == nil {
                decisions[decision.item] = nil
            } else if decision.stale == nil, rules.hold(.keeperStays), group(of: decision.item)?.keeper != keeper.item {
                decisions[decision.item]?.stale = .regrouped
            }
        }
        settle()
    }

    /// Takes over the pairs the index read from file names.
    public func update(pairs: CopyPairs) {
        namedPairs = pairs
        settle()
    }

    // MARK: Access

    /// After access shrank: forgets everything about items that can no longer be fetched. Unfinished work
    /// has been closed before this.
    public func forgetUnreachable() {
        validate()
        let found = library.items(Set(groupOf.keys).union(attempts.remains.watches.flatMap(\.supports)))
        for group in groups.values where group.members.contains(where: { found[$0] == nil }) {
            groups[group.id] = nil
            for member in group.members { groupOf[member] = nil }
        }
        gone = []
        attempts.change { remains in
            for index in remains.watches.indices { remains.watches[index].supports.formIntersection(found.keys) }
            remains.watches.removeAll(where: \.supports.isEmpty)
        }
        settle()
    }

    /// Every identifier the queue holds, to tell a different library from an emptied one.
    public var knownItems: Set<ItemID> {
        var known = Set(decisions.keys).union(groupOf.keys).union(attempts.remains.watches.flatMap(\.supports))
        for record in copies.records { known.formUnion(record.halves) }
        if let attempt = attempts.open { known.formUnion(attempt.items) }
        return known
    }

    /// Forgets everything. The counts of closed attempts stay when only access was lost.
    /// - Parameter isStoreErased: whether the caller could erase the store.
    /// - Returns: whether nothing is left in the attempt journal.
    func erase(keepingCounts: Bool, isStoreErased: Bool) -> Bool {
        attempts.erase(keepingCounts: keepingCounts)
        forgetEverything(isStoreErased: isStoreErased)
        return !attempts.isUnsaved
    }

    // MARK: What the user has to be told

    /// What came of work that was cut short. It stays in the journal until `told` says that the app state holds it,
    /// so neither a kill nor erasing the store can lose it.
    var untold: [Notice] { attempts.remains.untold }

    func tell(_ notice: Notice) { attempts.change { $0.untold.put(notice) } }

    func told(_ notices: [Notice]) { attempts.change { $0.untold.removeAll(where: notices.contains) } }

    // MARK: The watch on earlier batches

    /// The keepers and copies of earlier batches that can no longer be fetched. For 30 days after a batch
    /// this is the only way the app learns that a delete elsewhere took the photo it kept.
    ///
    /// Call `reported` once the notices are stored, so each is shown once.
    public func missingSupports() -> [Notice] {
        let now = now()
        attempts.change { $0.watches.removeAll { $0.endsAt <= now } }
        let watches = attempts.remains.watches
        let found = library.items(Set(watches.flatMap(\.supports)))
        return watches.compactMap { watch in
            let missing = watch.supports.count { found[$0] == nil }
            guard missing > 0 else { return nil }
            return .keptItemMissing(
                batch: watch.id, sentAt: watch.sentAt, count: watch.count, missing: watch.missing + missing)
        }
    }

    public func reported(_ notices: [Notice]) {
        guard !notices.isEmpty else { return }
        let found = library.items(Set(attempts.remains.watches.flatMap(\.supports)))
        attempts.change { remains in
            for case .keptItemMissing(let batch, _, _, let missing) in notices {
                guard let index = remains.watches.firstIndex(where: { $0.id == batch }) else { continue }
                var watch = remains.watches[index]
                watch.missing += watch.supports.count { found[$0] == nil }
                watch.supports.formIntersection(found.keys)
                // Should more have gone missing since the notice was made, the next look has to say so.
                if watch.missing == missing { remains.watches[index] = watch }
            }
            remains.watches.removeAll(where: \.supports.isEmpty)
        }
    }
}
