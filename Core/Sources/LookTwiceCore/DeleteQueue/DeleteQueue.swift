import Foundation

/// Every delete decision, and the only code that asks Photos to delete.
///
/// A step that has to be whole is a plain function with no suspension point, so nothing else happens on
/// this actor until it returns. That is what makes "recheck, journal, lock" one step.
public actor DeleteQueue {
    /// What the screens show. It is sent after every change, also while the iOS prompt is up.
    public nonisolated let updates = Broadcast(QueueState())

    let library: any PhotoLibrary
    /// nil in a build whose real-delete gate is closed.
    let deleter: (any PhotoDeleter)?
    let copies: CopyJournal
    let gates: Gates
    let rules: ContractRules
    let now: @Sendable () -> Date
    private let store: any Store

    var attempts: AttemptJournal
    var decisions: [ItemID: Decision]
    var groups: [PhotoGroup.ID: PhotoGroup]
    var groupOf: [ItemID: PhotoGroup.ID] = [:]
    /// Group members the library no longer returns, until their run is grouped again.
    var gone: Set<ItemID> = []
    /// Pairs read from file names, by the index and by every look at the library since.
    var namedPairs = CopyPairs()
    var snapshot: Snapshot?
    var vanished = 0

    private var savedDecisions: [ItemID: Decision]
    private var savedGroups: [PhotoGroup.ID: PhotoGroup]

    /// Locks from an attempt that never got an answer hold from here on, before anything is reconciled.
    public init(
        library: any PhotoLibrary, deleter: (any PhotoDeleter)?, store: any Store, journal: any JournalStorage,
        copies: CopyJournal, gates: Gates, rules: ContractRules = ContractRules(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) async throws {
        self.library = library
        self.deleter = deleter
        self.store = store
        self.copies = copies
        self.gates = gates
        self.rules = rules
        self.now = now
        attempts = try AttemptJournal(journal)
        decisions = Dictionary(uniqueKeysWithValues: try store.decisions().map { ($0.item, $0) })
        groups = Dictionary(uniqueKeysWithValues: try store.groups().map { ($0.id, $0) })
        savedDecisions = decisions
        savedGroups = groups
        for group in groups.values { for member in group.members { groupOf[member] = group.id } }
        updates.send(state())
    }

    // MARK: Looking at the library

    struct Look {
        var items: [ItemID: LibraryItem]
        var pairs: CopyPairs
    }

    /// Reads items as they are now, with every copy pair they are part of. The pairs come from file names
    /// in the library as well as from the journal, so this finds one that the store does not know.
    func look(at ids: Set<ItemID>) -> Look {
        let items = read(ids)
        let sameDate = library.items(capturedNear: Set(items.values.compactMap(\.capturedAt)))
        namedPairs.add(CopyPairs(namedIn: Array(items.values) + sameDate))
        return Look(items: items, pairs: pairs)
    }

    func read(_ ids: Set<ItemID>) -> [ItemID: LibraryItem] {
        let items = library.items(ids)
        for id in ids where groupOf[id] != nil {
            if items[id] == nil { gone.insert(id) } else { gone.remove(id) }
        }
        return items
    }

    /// Every pair the app knows.
    var pairs: CopyPairs {
        var pairs = copies.pairs
        pairs.add(namedPairs)
        return pairs
    }

    var locks: Locks {
        var locks = Locks()
        locks.allowsRAW = gates.rawQueueing
        locks.allowsBursts = gates.burstQueueing
        locks.copying = copies.running?.original
        if let attempt = attempts.open {
            locks.unresolved = Set(attempt.items)
            if rules.hold(.pairNeverBothQueued) {
                locks.otherHalves = attempt.otherHalves.union(pairs.partners(of: attempt.items))
                    .subtracting(attempt.items)
            }
        }
        return locks
    }

    func group(of item: ItemID) -> PhotoGroup? { groupOf[item].flatMap { groups[$0] } }

    /// The groups that hold at least one of these items.
    func groups(touching items: some Sequence<ItemID>) -> [PhotoGroup] {
        Set(items.compactMap { groupOf[$0] }).compactMap { groups[$0] }
    }

    // MARK: Ending a change

    /// Ends every change: applies the rules that tie decisions to each other, voids a list that no longer
    /// matches them, then saves and shows the result.
    func settle() {
        separatePairs()
        if rules.hold(.keeperStays) {
            markDecisionsWithoutKeeper()
            holdBackKeepers()
        }
        if let list = snapshot, list.entries.contains(where: { decisions[$0.decision.item] != $0.decision }) {
            snapshot = nil
        }
        save()
        updates.send(state())
    }

    /// A copy and its original never both hold a decision. When two queued items turn out to be a pair,
    /// the later decision stands, as it would have if the pair had been known. (Copy rule 5)
    private func separatePairs() {
        guard rules.hold(.pairNeverBothQueued) else { return }
        let pairs = pairs, inFlight = Set(attempts.open?.items ?? [])
        // Each decision removes what it would have removed when it was made, so they go in that order.
        let queued = decisions.values
            .filter { decision in pairs.partners(of: decision.item).contains { decisions[$0] != nil } }
            .sorted { ($0.decidedAt, $0.item) < ($1.decidedAt, $1.item) }.map(\.item)
        var earlier: Set<ItemID> = []
        // A photo in an open request keeps its decision until the request is closed, so those go last.
        for item in queued.filter({ !inFlight.contains($0) }) + queued.filter(inFlight.contains) {
            for partner in pairs.partners(of: item).intersection(earlier) { decisions[partner] = nil }
            earlier.insert(item)
        }
    }

    /// A group decision goes stale when its keeper is queued, or turns out to be a copy of its photo. (Rule 4)
    private func markDecisionsWithoutKeeper() {
        let pairs = pairs
        for (id, decision) in decisions where decision.stale == nil {
            guard case .group(let keeper) = decision.scope else { continue }
            if decisions[keeper.item] != nil {
                decisions[id]?.stale = .keeperQueued
            } else if pairs.isCopy(keeper.item, of: id) {
                decisions[id]?.stale = .keeperIsItsCopy
            }
        }
    }

    /// When every photo of a group holds a decision, sendable or stale, its keeper is held back. (Rule 4)
    private func holdBackKeepers() {
        for group in groups(touching: decisions.keys) {
            guard let keeper = group.heldBack(by: decisions, inView: { !gone.contains($0) }) else { continue }
            if decisions[keeper]?.stale == nil { decisions[keeper]?.stale = .lastOfGroup }
        }
    }

    // MARK: Storage

    private var isUnsaved: Bool { decisions != savedDecisions || groups != savedGroups || attempts.isUnsaved }

    /// Writes what differs from the store. If a write fails, the difference is still there next time.
    private func save() {
        if attempts.isUnsaved { attempts.save() }
        if decisions != savedDecisions {
            let changed = decisions.values.filter { savedDecisions[$0.item] != $0 }
            let removed = Set(savedDecisions.keys).subtracting(decisions.keys)
            do {
                if !removed.isEmpty { try store.remove(decisions: removed) }
                if !changed.isEmpty { try store.save(decisions: changed) }
                savedDecisions = decisions
            } catch {}
        }
        if groups != savedGroups {
            let changed = groups.values.filter { savedGroups[$0.id] != $0 }
            let removed = Set(savedGroups.keys).subtracting(groups.keys)
            do {
                if !removed.isEmpty { try store.remove(groups: removed) }
                if !changed.isEmpty { try store.save(groups: changed) }
                savedGroups = groups
            } catch {}
        }
    }

    /// Forgets what is in memory.
    /// - Parameter isStoreErased: if not, what is still in the store goes with the next change.
    func forgetEverything(isStoreErased: Bool) {
        decisions = [:]
        groups = [:]
        groupOf = [:]
        gone = []
        namedPairs = CopyPairs()
        snapshot = nil
        vanished = 0
        if isStoreErased {
            savedDecisions = [:]
            savedGroups = [:]
        }
        updates.send(state())
    }

    func state() -> QueueState {
        var state = QueueState()
        state.decisions = decisions
        state.groups = groups.values.sorted { ($0.members[0], $0.id.rawValue) < ($1.members[0], $1.id.rawValue) }
        state.pairs = pairs
        state.locks = locks
        state.openReview = snapshot.flatMap { $0.isUsed ? nil : $0.id }
        state.unresolved = attempts.open
        state.vanished = vanished
        state.isUnsaved = isUnsaved
        return state
    }
}

extension PhotoGroup {
    /// The photo that is held back once every photo of the group in view holds a decision: the keeper, or without it
    /// the best one left. nil while another one stays. (Rule 4)
    public func heldBack(by decisions: [ItemID: Decision], inView isInView: (ItemID) -> Bool) -> ItemID? {
        let inView = ranking.filter(isInView)
        guard inView.count > 1, inView.allSatisfy({ decisions[$0] != nil }) else { return nil }
        return inView.contains(keeper) ? keeper : inView[0]
    }
}
