import Foundation

/// The three gates between a decision and a delete: the final review, the recheck, and the iOS prompt.
extension DeleteQueue {
    // MARK: Final review

    /// Compares the queue with the library, then freezes the chosen items that can be sent. It replaces
    /// any list that was open.
    /// - Parameter sharesLibrary: the user said they share a library, so Confirm needs that statement ticked.
    public func openReview(of chosen: [ItemID], sharesLibrary: Bool = false) -> ReviewOpening {
        snapshot = nil
        _ = look(at: Set(chosen))
        validate()

        let locks = locks
        var held: [ItemID: HoldReason] = [:]
        var sendable: [Decision] = []
        var listed: Set<ItemID> = []
        for id in chosen where listed.insert(id).inserted {
            guard let decision = decisions[id] else { continue }
            if let reason = holdReason(decision, locks) { held[id] = reason } else { sendable.append(decision) }
        }
        guard !sendable.isEmpty else { return .refused(.nothingToSend, held: held) }
        let raw = sendable.filter(\.state.isRAW)
        guard raw.isEmpty || raw.count == sendable.count else { return .refused(.mixesRAW, held: held) }
        if !raw.isEmpty, decisions.values.contains(where: { !$0.state.isRAW && holdReason($0, locks) == nil }) {
            return .refused(.rawGoesLast, held: held)
        }
        guard let list = freeze(sendable, needsTick: sharesLibrary) else {
            return .refused(.nothingToSend, held: held)
        }
        snapshot = list
        settle()
        return .opened(list, held: held)
    }

    /// Why a decision cannot be sent now, once it has been validated. nil when it can.
    private func holdReason(_ decision: Decision, _ locks: Locks) -> HoldReason? {
        if let reason = decision.stale { return .stale(reason) }
        if rules.hold(.locksAndProtections) {
            // A burst lock comes with the build, so validating has already made such a decision stale.
            let locks = locks.on(decision.item, isRAW: decision.state.isRAW, isBurst: false)
            if !locks.isEmpty { return .locked(locks) }
        }
        if rules.hold(.copyIntactAndPairsApart), let copy = decision.replacedBy {
            let found = read([decision.item, copy.item])
            guard let original = found[decision.item], let copy = found[copy.item],
                standing(of: copy, toward: original) == .replacement
            else { return .copyBeingChecked }
        }
        return nil
    }

    private func freeze(_ decisions: [Decision], needsTick: Bool) -> Snapshot? {
        let supports = Set(decisions.compactMap { $0.restsOn?.item })
        let seen = look(at: Set(decisions.map(\.item)).union(supports))
        let partners = read(seen.pairs.partners(of: decisions.map(\.item)))
        let entries: [Snapshot.Entry] = decisions.compactMap { decision in
            guard let item = seen.items[decision.item] else { return nil }
            let copies = seen.pairs.copies(of: item.id).reduce(into: [ItemID: CopyStanding]()) {
                if let copy = partners[$1] { $0[$1] = standing(of: copy, toward: item) }
            }
            let isCopy = item.fileName.flatMap { CopyName($0) } != nil
            return Snapshot.Entry(
                decision: decision, item: item, copies: copies,
                isOnlyVersion: isCopy && seen.pairs.originals(of: item.id).allSatisfy { partners[$0] == nil })
        }
        guard !entries.isEmpty else { return nil }
        return Snapshot(
            id: UUID(), createdAt: now(), entries: entries, supports: seen.items.filter { supports.contains($0.key) },
            needsSharedLibraryTick: needsTick)
    }

    /// The user left this final review without confirming. A later one stays open.
    public func closeReview(_ id: Snapshot.ID) {
        guard snapshot?.id == id, snapshot?.isUsed == false else { return }
        snapshot = nil
        settle()
    }

    // MARK: Confirm

    /// Sends the list the user confirmed, once. It returns when Photos answers, which can be never: until
    /// then the attempt is unresolved, its photos are locked and nothing else is sent.
    public func confirm(_ id: Snapshot.ID, sharedLibraryTicked: Bool = false) async -> Confirmation {
        switch begin(id, sharedLibraryTicked) {
        case .failure(let refusal):
            return .notSent(refusal)
        case .success(let request):
            let answer = await request.deleter.delete(request.attempt.items)
            return finish(request.attempt, answer)
        }
    }

    private struct Request {
        let attempt: Attempt
        let deleter: any PhotoDeleter
    }

    private enum Step {
        case success(Request)
        case failure(SendRefusal)
    }

    /// Rechecks the list, writes the attempt to disk, marks the list used and locks its photos. All of it
    /// is one step on this actor, so no decision can change in between.
    private func begin(_ id: Snapshot.ID, _ sharedLibraryTicked: Bool) -> Step {
        guard let deleter else { return .failure(.deletesSwitchedOff) }
        guard var list = snapshot, list.id == id, !list.isUsed || !rules.hold(.snapshotUsedOnce) else {
            return .failure(.noOpenReview)
        }
        guard attempts.open == nil || !rules.hold(.oneAttemptAtATime) else { return .failure(.attemptUnresolved) }
        guard !list.needsSharedLibraryTick || sharedLibraryTicked else { return .failure(.needsSharedLibraryTick) }
        if !rules.hold(.confirmedSnapshotOnly) {
            let everything = decisions.values.filter { holdReason($0, locks) == nil }.sorted { $0.item < $1.item }
            list = freeze(everything, needsTick: false) ?? list
        }

        let touchedGroups = groups(touching: list.items)
        let seen = look(at: list.concerned.union(touchedGroups.flatMap(\.members)))
        let recheck = Recheck(
            list: list, items: seen.items, pairs: seen.pairs, decisions: decisions, groups: touchedGroups,
            locks: locks, copies: copies, rules: rules)
        if rules.hold(.recheckBeforeSending), let fault = recheck.fault {
            snapshot = nil
            validate()
            return .failure(.changed(fault))
        }

        let attempt = Attempt(
            id: UUID(), snapshot: list.id, startedAt: now(), items: list.items,
            otherHalves: seen.pairs.partners(of: list.items).subtracting(list.items),
            supports: Set(list.supports.keys))
        do {
            try attempts.begin(attempt)
        } catch {
            snapshot = nil
            settle()
            return .failure(.journalFailed)
        }
        snapshot?.isUsed = true
        settle()
        return .success(Request(attempt: attempt, deleter: deleter))
    }

    // MARK: The outcome

    private func finish(_ attempt: Attempt, _ answer: DeleteAnswer) -> Confirmation {
        // Cutting access closes an open attempt, and the answer to it can still arrive after that.
        guard attempts.open?.id == attempt.id else {
            if case .success = answer { correct(attempt) }
            validate()
            return .settledEarlier
        }
        switch answer {
        case .success: return .answered(close(attempt, as: .removed, isAnswered: true), failure: nil)
        case .refused: return .answered(close(attempt, as: .refused, isAnswered: true), failure: nil)
        case .failed(let failure): return .answered(close(attempt, as: .failed, isAnswered: true), failure: failure)
        }
    }

    /// Closes an attempt no answer came for, from what the library shows now. A photo that cannot be
    /// fetched is recorded as not checkable: it may be deleted, hidden, or out of a limited selection.
    /// - Returns: what came of it, which the user has still to be told, or nil when no attempt was open.
    @discardableResult
    public func reconcile(as outcome: AttemptSummary.Outcome) -> AttemptSummary? {
        attempts.open.map { close($0, as: outcome, isAnswered: false) }
    }

    /// Only a success answer establishes a removal. In every other case a missing photo is not checkable.
    /// A photo that is still there keeps its decision, with whatever status it has by now.
    private func close(_ attempt: Attempt, as outcome: AttemptSummary.Outcome, isAnswered: Bool) -> AttemptSummary {
        let found = read(Set(attempt.items).union(attempt.supports))
        let missing = attempt.items.filter { found[$0] == nil }
        let succeeded = outcome == .removed
        let missingSupports = succeeded ? attempt.supports.filter { found[$0] == nil } : []
        let summary = AttemptSummary(
            id: attempt.id, startedAt: attempt.startedAt, closedAt: now(), outcome: outcome,
            removed: succeeded ? missing.count : 0, present: attempt.items.count - missing.count,
            notCheckable: succeeded ? 0 : missing.count, missingSupports: missingSupports.count)

        // What was reported just now is not reported again. A refused request removed nothing to watch for.
        let watched = outcome == .refused ? [] : attempt.supports.subtracting(missingSupports)
        let watch = Watch(attempt, missing: missing, supports: watched, reported: missingSupports.count)
        for id in missing { decisions[id] = nil }
        attempts.close(summary, watch: watch, untold: isAnswered ? nil : .attemptSettled(summary))
        validate()
        return summary
    }

    /// Photos carried out a request that was closed with photos still there, and the user has been told so. They are
    /// told anew, and what the batch rested on is watched. It counts as if the photos had gone a moment earlier: they
    /// could not be checked.
    private func correct(_ attempt: Attempt) {
        let found = read(Set(attempt.items).union(attempt.supports))
        let missing = attempt.items.filter { found[$0] == nil }
        guard let told = attempts.remains.closed.last(where: { $0.id == attempt.id }), missing.count > told.notCheckable
        else { return }
        let summary = AttemptSummary(
            id: told.id, startedAt: told.startedAt, closedAt: told.closedAt, outcome: told.outcome, removed: 0,
            present: attempt.items.count - missing.count, notCheckable: missing.count, missingSupports: 0)
        for id in missing { decisions[id] = nil }
        attempts.change {
            $0.closed.removeAll { $0.id == told.id }
            $0.closed.append(summary)
            $0.untold.put(.attemptSettled(summary))
            // Those out of view went with the cut in access, and are not followed.
            let supports = attempt.supports.intersection(found.keys)
            if let watch = $0.watches.firstIndex(where: { $0.id == told.id }) {
                $0.watches[watch].count = missing.count
            } else if let watch = Watch(attempt, missing: missing, supports: supports) {
                $0.watches.append(watch)
            }
        }
    }
}

extension Watch {
    /// nil when there is nothing to watch, or no reason to.
    fileprivate init?(_ attempt: Attempt, missing: [ItemID], supports: Set<ItemID>, reported: Int = 0) {
        guard !missing.isEmpty, !supports.isEmpty else { return nil }
        self.init(
            id: attempt.id, sentAt: attempt.startedAt, count: missing.count,
            endsAt: attempt.startedAt + FixedValues.watchPeriod, supports: supports, missing: reported)
    }
}
