import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 5: a locked photo is never sent. A protected photo is sent only if the user overrode that photo
/// after the protection applied. The lock on the other half of a copy pair is in `C5NeverBoth`.
@Suite struct S5LocksAndProtections {
    let bench = QueueBench()

    // MARK: Protected

    enum Protected: CaseIterable {
        case favorite, edited, raw, burstPick

        var protection: Protection {
            switch self {
            case .favorite: .favorite
            case .edited: .edited
            case .raw: .raw
            case .burstPick: .burstPick
            }
        }

        func add(_ id: ItemID, to library: FakeLibrary) {
            switch self {
            case .favorite: library.add(.photo(id, favorite: true))
            case .edited:
                library.add(.photo(id))
                library.edit(id)
            case .raw: library.add(.raw(id))
            case .burstPick: library.add(.burst(id, isPicked: true))
            }
        }
    }

    @Test(arguments: Protected.allCases)
    func aProtectedPhotoIsQueuedOnlyByAnOverrideOnIt(kind: Protected) async throws {
        for id in ["a", "b"] as [ItemID] { kind.add(id, to: bench.library) }
        let queue = try await bench.launch(photos: ["a", "b"])
        await #expect(throws: DecisionRefusal.needsOverride([kind.protection])) {
            try await queue.delete("a", from: .months)
        }
        #expect(await queue.send("a", "b") == nil)

        // An override on one photo says nothing about the next one.
        try await queue.delete("a", from: .months, overriding: .all)
        await #expect(throws: DecisionRefusal.needsOverride([kind.protection])) {
            try await queue.delete("b", from: .months)
        }
        await queue.send("a", "b")
        #expect(bench.library.requests == [["a"]])
        #expect(bench.library.keeps("b"))
    }

    @Test(arguments: Protected.allCases)
    func queueTheOthersLeavesOutAProtectedPhoto(kind: Protected) async throws {
        kind.add("protected", to: bench.library)
        let queue = try await bench.launch(group: ["keeper", "protected", "other"])
        let effect = try await queue.queueOthers(in: PhotoGroup.of("keeper", "protected", "other").id)
        #expect(effect.queued == ["other"])
        #expect(effect.skippedProtected == ["protected"])
        await queue.send("protected", "other")
        #expect(bench.library.requests == [["other"]])
    }

    /// The override was about the marks the photo had then. A mark that came later needs one of its own.
    @Test(arguments: [Protected.edited, .raw, .burstPick], Moment.allCases)
    func anOverrideDoesNotCoverALaterFavoriteMark(kind: Protected, moment: Moment) async throws {
        kind.add("a", to: bench.library)
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        let answer = try await queue.send("a", moment, bench.library) { [bench] in
            bench.library.setFavorite(true, "a")
        }
        #expect(answer?.refusal == moment.refusal(.photoChanged("a")))
        await queue.deliver(bench.library)
        #expect(await queue.send("a") == nil)
        #expect(bench.library.requests.isEmpty)
        await #expect(throws: DecisionRefusal.needsOverride([.favorite, kind.protection])) {
            try await queue.delete("a", from: .months)
        }
        try await queue.delete("a", from: .months, overriding: .all)
        await queue.send("a")
        #expect(bench.library.requests == [["a"]])
    }

    /// Photos can say that the user picked a photo in its burst while the app runs.
    @Test(arguments: [true, false])
    func aBurstPhotoPickedLaterIsProtected(isSeen: Bool) async throws {
        bench.library.add(.burst("a"))
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        bench.library.add(.burst("a", isPicked: true))
        if isSeen { await queue.libraryChanged(LibraryNotice(touched: ["a"], kinds: ["a": .metadata])) }
        #expect(await queue.confirm(list.id).refusal == (isSeen ? .noOpenReview : .changed(.photoChanged("a"))))
        #expect(bench.library.requests.isEmpty)
        if isSeen { #expect(queue["a"]?.stale == .becameProtected) }
    }

    /// The mark was overridden and then taken off, so when it comes back it is a new one.
    @Test func aMarkThatComesBackNeedsANewOverride() async throws {
        bench.library.add(.photo("a", favorite: true))
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        for isFavorite in [false, true] {
            #expect(queue["a"]?.stale == nil)
            bench.library.setFavorite(isFavorite, "a")
            await queue.deliver(bench.library)
        }
        #expect(queue["a"]?.stale == .favorited)
        #expect(await queue.send("a") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    /// The mark is taken off and put on again before the app looks. All the app can tell is that something changed, as
    /// with a caption, so it asks again.
    @Test(arguments: [Protected.favorite, .burstPick], Moment.allCases)
    func aMarkThatMayHaveBeenPutBackNeedsANewOverride(kind: Protected, moment: Moment) async throws {
        kind.add("a", to: bench.library)
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        let answer = try await queue.send("a", moment, bench.library) { [bench] in
            if kind == .favorite { bench.library.setFavorite(false, "a") }
            if kind == .favorite { bench.library.setFavorite(true, "a") } else { bench.library.touch("a") }
        }
        #expect(answer?.refusal == moment.refusal(.photoChanged("a")))
        await queue.deliver(bench.library)
        #expect(queue["a"]?.stale == (moment.isSeen ? .changedWhileProtected : .edited))
        #expect(await queue.send("a") == nil)
        #expect(bench.library.requests.isEmpty)
        try await queue.delete("a", from: .months, overriding: .all)
        await queue.send("a")
        #expect(bench.library.requests == [["a"]])
    }

    /// What else has changed says nothing about the mark, which may have been off in between.
    @Test(arguments: [Protected.favorite, .burstPick])
    func aNewDateDoesNotHideAMarkThatWasPutBack(kind: Protected) async throws {
        kind.add("a", to: bench.library)
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        if kind == .favorite { bench.library.setFavorite(false, "a") }
        bench.library.setDate(.distantPast, "a")
        if kind == .favorite { bench.library.setFavorite(true, "a") }
        await queue.deliver(bench.library)
        #expect(queue["a"]?.stale == .changedWhileProtected)
        #expect(await queue.send("a") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    /// A photo can have two marks. That one of them is gone does not hide what happened to the other.
    @Test func aMarkThatWentDoesNotHideAnotherThatWasPutBack() async throws {
        bench.library.add(.burst("a", isPicked: true))
        bench.library.setFavorite(true, "a")
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        for isFavorite in [false, true] { bench.library.setFavorite(isFavorite, "a") }
        bench.library.alter("a") { $0.item.isBurstPick = false }
        await queue.deliver(bench.library)
        #expect(queue["a"]?.stale == .changedWhileProtected)
        #expect(await queue.send("a") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    /// Nobody can take off that a photo is edited or RAW, and put it on again, without an edit.
    @Test(arguments: [Protected.edited, .raw], [true, false])
    func anOverrideOfAnEditOrARAWPhotoStays(kind: Protected, throughANewDate: Bool) async throws {
        kind.add("a", to: bench.library)
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("a", from: .months, overriding: .all)
        if throughANewDate { bench.library.setDate(.distantPast, "a") } else { bench.library.touch("a") }
        await queue.deliver(bench.library)
        await queue.send("a")
        #expect(bench.library.requests == [["a"]])
    }

    // MARK: Locked

    enum Locked: CaseIterable {
        case raw, burst, burstPick

        var lock: Lock { self == .raw ? .rawUntested : .burstUntested }
        var gates: Gates {
            var gates = Gates.open
            if self == .raw { gates.rawQueueing = false } else { gates.burstQueueing = false }
            return gates
        }
        func item(_ id: ItemID) -> LibraryItem {
            switch self {
            case .raw: .raw(id)
            case .burst: .burst(id)
            case .burstPick: .burst(id, isPicked: true)
            }
        }
    }

    /// The user was asked about the favorite mark, and meanwhile the photo was edited as well.
    @Test func anOverrideCoversOnlyWhatTheUserWasShown() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        bench.library.setFavorite(true, "a")
        bench.library.edit("a")
        await #expect(throws: DecisionRefusal.needsOverride([.favorite, .edited])) {
            try await queue.delete("a", from: .months, overriding: [.favorite])
        }
        #expect(queue["a"] == nil)
        try await queue.delete("a", from: .months, overriding: [.favorite, .edited])
        #expect(queue["a"]?.overridden == [.favorite, .edited])

        // Naming a protection the photo does not have is no answer for later.
        try await queue.delete("b", from: .months, overriding: .all)
        _ = bench.library.takeNotices()
        bench.library.setFavorite(true, "b")
        await queue.deliver(bench.library)
        #expect(queue["b"]?.stale == .favorited)
    }

    /// No override opens a lock.
    @Test(arguments: Locked.allCases)
    func aKindWhoseGateIsClosedCannotBeQueued(kind: Locked) async throws {
        bench.library.add(kind.item("locked"))
        let queue = try await bench.launch(group: ["keeper", "locked", "other"], gates: kind.gates)
        for overridden: Set<Protection> in [[], .all] {
            await #expect(throws: DecisionRefusal.locked([kind.lock])) {
                try await queue.delete("locked", from: .months, overriding: overridden)
            }
        }
        let effect = try await queue.queueOthers(in: PhotoGroup.of("keeper", "locked", "other").id)
        #expect(effect.queued == ["other"])
        #expect(effect.skippedLocked == ["locked"])
        await queue.send("locked", "other")
        #expect(bench.library.requests == [["other"]])
    }

    /// The gate was open when the photo was queued. After an update of iOS or of the app it is closed.
    @Test(arguments: Locked.allCases)
    func aGateThatClosesStopsWhatWasQueued(kind: Locked) async throws {
        bench.library.add(kind.item("locked"))
        let queue = try await bench.launch()
        bench.library.holdNotices()
        try await queue.delete("locked", from: .months, overriding: .all)

        let updated = try await bench.launch(gates: kind.gates)
        #expect(await updated.openReview(of: ["locked"]).held == ["locked": .stale(.becameLocked)])
        #expect(await updated.send("locked") == nil)
        // Stale is latched, so an open gate alone does not bring it back.
        let again = try await bench.launch()
        #expect(await again.send("locked") == nil)
        #expect(bench.library.requests.isEmpty)
        try await again.delete("locked", from: .months, overriding: .all)
        await again.send("locked")
        #expect(bench.library.requests == [["locked"]])
    }

    @Test func aPhotoInAnUnansweredRequestIsLocked() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let prompt = HeldPrompt(bench.library)
        async let answer = queue.send("a")
        try await prompt.appears()
        #expect(queue.updates.value.locks.unresolved == ["a"])
        for overridden: Set<Protection> in [[], .all] {
            await #expect(throws: DecisionRefusal.locked([.unresolvedAttempt])) {
                try await queue.delete("a", from: .months, overriding: overridden)
            }
        }
        prompt.answer(.dontAllow)
        #expect(await answer?.summary?.present == 1)
        #expect(queue.updates.value.locks == .open)
    }

    /// The job is written down, and from then on its original is locked, however it was queued before.
    @Test func theOriginalOfARunningCopyJobIsLocked() async throws {
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, _) = try await bench.launchWithCopies()
        bench.library.holdNotices()
        try await queue.delete("video", from: .videos)
        let list = try await queue.review("video")
        bench.exporter.onWrite { $0.stops = true }
        Task { _ = try? await maker.make(.video1080, of: "video") }
        try #require(await eventually { queue.updates.value.locks.copying != nil })

        #expect(queue["video"]?.stale == .becameLocked)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(await queue.send("video") == nil)
        for overridden: Set<Protection> in [[], .all] {
            await #expect(throws: DecisionRefusal.locked([.copyJob])) {
                try await queue.delete("video", from: .videos, overriding: overridden)
            }
        }
        #expect(bench.library.requests.isEmpty)
        #expect(bench.library.keeps("video"))
    }

    // MARK: Switched off

    /// The user never heard that the photo is a favorite.
    @Test func withoutRuleS5AFavoriteIsDeletedWithoutAnOverride() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            bench.library.add(.photo("favorite", favorite: true))
            let queue = try await bench.launch(rules: rules)
            _ = try? await queue.delete("favorite", from: .months)
            await queue.send("favorite")
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()).isEmpty)
        #expect(try await requests(ContractRules(switchedOff: [.locksAndProtections])) == [["favorite"]])
    }

    /// The other half of the rule: deletes of RAW photos are not tested on this iOS version.
    @Test func withoutRuleS5ALockedPhotoIsDeleted() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            bench.library.add(.raw("raw"))
            let queue = try await bench.launch(gates: Locked.raw.gates, rules: rules)
            _ = try? await queue.delete("raw", from: .months, overriding: .all)
            await queue.send("raw")
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()).isEmpty)
        #expect(try await requests(ContractRules(switchedOff: [.locksAndProtections])) == [["raw"]])
    }
}
