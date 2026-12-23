import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Photos access goes from full to limited to none and back. Unfinished work is settled first, and only then is
/// what the app can no longer see erased.
@Suite struct AccessChanges {
    let bench = EngineBench()

    // MARK: What goes and what stays

    @Test(arguments: Heard.allCases)
    func aCutToLimitedErasesWhatIsOutOfView(heard: Heard) async throws {
        var engine = try await launch()
        for id in ["b", "keeper", "copy-2"] as [ItemID] { bench.library.setSelected(false, id) }
        engine = try await hear(.limited, heard, engine)

        #expect(try bench.store.rows().map(\.id).sorted() == bench.library.identifiers())
        #expect(engine.index.state.value.rows.keys.sorted() == bench.library.identifiers())
        // `b` is out of view, and the keeper `other` was queued against is.
        #expect(try bench.store.decisions().map(\.item).sorted() == ["a", "other", "video"])
        #expect(engine.queue.updates.value.stale.map(\.item) == ["other"])
        #expect(try bench.store.groups().allSatisfy { !$0.members.contains("keeper") })
        // One pair is whole and the other is not.
        #expect(bench.copyStorage.names("copy-1") && !bench.copyStorage.names("copy-2"))
        #expect(!bench.copyStorage.names("clip"))
        let app = try #require(try bench.store.appState())
        #expect(app.months.values.map(\.reviewed) == [["a"]])
        // Settings are not about a photo, and nothing was unfinished.
        #expect(app.sharesLibrary == true && app.level == .strict)
        #expect(app.notices.isEmpty)

        // What was decided about photos in view can be sent as before.
        await engine.queue.send("a", "video")
        #expect(bench.library.requests == [["a", "video"]])
    }

    /// A group that is still in view keeps the keeper the user chose, and its mark.
    @Test(arguments: Heard.allCases)
    func aCutToLimitedLeavesWhatWasSetOnAGroupInView(heard: Heard) async throws {
        bench.lookAlike(["a", "b"])
        var engine = try await bench.launch(holding: [.photo("a"), .photo("b", at: 1), .photo("c", at: 100)])
        let group = try #require(engine.queue.updates.value.groups.first).id
        try await engine.queue.makeKeeper("b", in: group)
        try await engine.queue.setReviewed(true, group)
        bench.library.setSelected(false, "c")
        engine = try await hear(.limited, heard, engine)
        let left = try #require(engine.queue.updates.value.groups.first)
        #expect(left.keeper == "b" && left.isReviewed)
    }

    /// Nothing of the library is left on disk but the counts of what was sent.
    @Test(arguments: [PhotosAccess.declined, .restricted, .notAsked], Heard.allCases)
    func losingAccessErasesEverythingButTheCounts(access: PhotosAccess, heard: Heard) async throws {
        var engine = try await launch()
        await engine.queue.send("a", "video")
        await engine.deliver(bench.library)
        #expect(bench.attempts.names("copy-1"))
        engine = try await hear(access, heard, engine)

        try expectNothingOnDiskButCounts()
        #expect(bench.attempts.entries[0].text.contains(#""removed":2"#))
        var app = try #require(try bench.store.appState())
        #expect(app.accessLastSeen == access)
        app.accessLastSeen = nil
        #expect(app == AppState())
        #expect(engine.queue.updates.value.decisions.isEmpty && engine.queue.updates.value.pairs.isEmpty)
        #expect(engine.queue.updates.value.groups.isEmpty)

        // With access back everything is read again, and nothing is decided.
        engine = try await hear(.full, heard, engine)
        #expect(engine.index.state.value.rows.keys.sorted() == bench.library.identifiers())
        #expect(engine.queue.updates.value.decisions.isEmpty)
        #expect(engine.status.value.app.sharesLibrary == nil)
        #expect(engine.queue.updates.value.pairs.isCopy("copy-2", of: "clip"))
        #expect(bench.library.requests.count == 1)
    }

    /// More access takes nothing away, and nothing came loose while the app could see less.
    @Test(arguments: Heard.allCases)
    func moreAccessLeavesEveryDecision(heard: Heard) async throws {
        var engine = try await launch()
        engine = try await hear(.limited, heard, engine)
        let decisions = engine.queue.updates.value.decisions
        #expect(decisions.keys.sorted() == ["a", "b", "other", "video"])
        bench.library.add(.photo("new", at: 500))
        engine = try await hear(.full, heard, engine)
        #expect(engine.queue.updates.value.decisions == decisions)
        #expect(engine.index.state.value.rows["new"] != nil)
    }

    // MARK: A full disk

    enum Disk: CaseIterable {
        case store, copyJournal, attemptJournal

        func fail(_ fails: Bool, _ bench: EngineBench) {
            switch self {
            case .store: bench.store.fail(fails)
            case .copyJournal: bench.copyStorage.fail(fails)
            case .attemptJournal: bench.attempts.fail(fails)
            }
        }
    }

    /// One of the files cannot be written when access is lost. The next time the app looks, there is room again.
    @Test(arguments: Disk.allCases, Heard.allCases)
    func whatCouldNotBeErasedGoesLater(disk: Disk, heard: Heard) async throws {
        var engine = try await launch()
        await engine.queue.send("a", "video")
        disk.fail(true, bench)
        engine = try await hear(.declined, .byNotice, engine)
        disk.fail(false, bench)
        _ = try await hear(.declined, heard, engine)
        try expectNothingOnDiskButCounts()
    }

    /// The same, and access is back before that. Nothing is decided any more and every item is read again, also when
    /// the first thing the app hears of is one new photo.
    @Test(arguments: Disk.allCases, [true, false])
    func accessThatIsBackBeforeThatReadsEverythingAgain(disk: Disk, hearsOfOnePhoto: Bool) async throws {
        var engine = try await launch()
        disk.fail(true, bench)
        engine = try await hear(.declined, .byNotice, engine)
        disk.fail(false, bench)
        bench.library.add(.photo("new", at: 500))
        bench.library.remove(["b"])
        if hearsOfOnePhoto {
            bench.library.setAccess(.full)
            await engine.deliver(bench.library, for: "new")
        } else {
            engine = try await hear(.full, .inForeground, engine)
        }
        #expect(engine.index.state.value.rows.keys.sorted() == bench.library.identifiers())
        #expect(engine.queue.updates.value.decisions.isEmpty)
        #expect(engine.queue.updates.value.pairs.originals(of: "copy-1") == ["video"])
        #expect(try bench.store.rows().map(\.id).sorted() == bench.library.identifiers())
        #expect(try bench.store.decisions().isEmpty)
    }

    // MARK: During something

    /// Access is cut and is back before the app gets round to it. What Photos reported in between still counts.
    @Test func aCutThatIsOverAtOnceHidesNoEdit() async throws {
        let outside = Outside(bench)
        bench.library.add(.photo("a"))
        bench.library.holdNotices()
        let engine = try await outside.launch()
        try await engine.queue.delete("a", from: .months)
        bench.library.edit("a")
        let edit = try #require(bench.library.takeNotices(for: "a").first)
        outside.before(.named("access")) { [bench] in bench.library.setAccess(.limited) }
        outside.before(.named("access")) { [bench] in bench.library.setAccess(.full) }
        await engine.libraryChanged(edit)
        await engine.finishWork()
        #expect(engine.queue.updates.value.stale.map(\.item) == ["a"])
    }

    /// The list on screen may hold a photo that is out of view now. If the app has not heard, the recheck finds out.
    @Test(arguments: [PhotosAccess.limited, .declined], [true, false])
    func aCutDuringTheFinalReviewSendsNothing(access: PhotosAccess, isHeard: Bool) async throws {
        let engine = try await launch()
        let list = try await engine.queue.review("a", "b")
        bench.library.setSelected(false, "a")
        bench.library.setAccess(access)
        if isHeard { await engine.deliver(bench.library) }
        let refusal = await engine.queue.confirm(list.id).refusal
        #expect(refusal == (isHeard ? .noOpenReview : .changed(.photoUnavailable("a"))))
        #expect(bench.library.requests.isEmpty)
    }

    /// Heard of while the file is being written: the job is over at once, and what it goes on to do saves nothing.
    @Test(arguments: [PhotosAccess.limited, .declined])
    func aCutDuringACopyJobEndsIt(access: PhotosAccess) async throws {
        bench.library.add(.video("film", at: 700), content: .file)
        let outside = Outside(bench)
        let engine = try await outside.launch()
        bench.library.holdNotices()
        let before = bench.library.entries.count
        outside.before(.named("written")) { [bench] in
            bench.library.setAccess(access)
        } then: { [bench] in
            await engine.deliver(bench.library)
            #expect(engine.queue.updates.value.locks.copying == nil)
        }
        _ = try await engine.copies.make(.video1080, of: "film")
        #expect(outside.interrupted != nil)
        #expect(bench.library.entries.count == before)
        #expect(try engine.copyList(bench).map(\.status) == (access == .limited ? [.ended(.interrupted)] : []))
        #expect(engine.status.value.app.notices.isEmpty)
    }

    /// The save request fails while access is cut, so nothing can tell whether the copy is there after all.
    @Test func aSaveThatFailedDuringACutMayHaveLeftACopy() async throws {
        let outside = Outside(bench)
        bench.library.add(.video("film"), content: .file)
        bench.library.holdNotices()
        bench.library.onSave(SaveBehavior(error: "Access was cut."))
        let engine = try await outside.launch()
        outside.before(.named("saved")) { [bench] in bench.library.setAccess(.limited) }
        _ = try await engine.copies.make(.video1080, of: "film")
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices == [.copyMayBeSaved])
        #expect(try engine.copyList(bench).isEmpty)
    }

    // MARK: In which order

    /// The app is killed at every single point while it deals with a cut. Nothing about a photo is erased before the
    /// unanswered request and the unfinished copy are settled, and the next launch ends where it would have.
    @Test(arguments: [PhotosAccess.limited, .declined])
    func unfinishedWorkIsSettledBeforeAnythingIsErased(access: PhotosAccess) async throws {
        var orders: Set<Bool> = []
        for index in 0... {
            let bench = EngineBench()
            let attempt = try await leaveUnfinished(bench)
            let rows = try bench.store.rows().count
            bench.library.setSelected(false, "a")
            bench.library.setAccess(access)

            let outside = Outside(bench)
            outside.before(.number(index)) { outside.kill() }
            _ = try await outside.launch()
            guard let call = outside.interrupted else { break }
            let place: Comment = "\(access), before call \(index), \(call)"
            let isErased = try bench.store.rows().count < rows
            orders.insert(isErased)
            if isErased {
                #expect(!bench.attempts.hasOpenAttempt, place)
                #expect(try CopyJournal(bench.copyStorage).running == nil, place)
            }

            let engine = try await bench.launch()
            #expect(!bench.attempts.hasOpenAttempt, place)
            #expect(!bench.attempts.names("a") && !bench.attempts.names("b"), place)
            #expect(!bench.copyStorage.names("copy-1"), place)
            #expect(engine.queue.updates.value.locks == .open, place)
            #expect(engine.queue.updates.value.decisions.keys.sorted() == (access == .limited ? ["b"] : []), place)
            #expect(try bench.store.rows().map(\.id).sorted() == bench.library.identifiers(), place)
            #expect(bench.library.requests == [["a", "b"]], place)
            #expect(bench.library.entries.count == 4, place)
            // The user hears of both, whichever launch settled them.
            #expect(Set(try bench.notices.map(\.id)) == [.attempt(attempt), .copy], place)
        }
        #expect(orders == [true, false])
    }

    /// The app is killed at every single point after a cut to limited access. Once the new level is on record,
    /// nothing about an item out of view is left on disk.
    @Test func aCutIsOnRecordOnceEverythingIsErased() async throws {
        var isEverOnRecord = false
        for index in 0... {
            let suite = AccessChanges(), bench = suite.bench
            _ = try await suite.launch()
            for id in ["b", "keeper", "copy-2"] as [ItemID] { bench.library.setSelected(false, id) }
            bench.library.setAccess(.limited)
            let outside = Outside(bench)
            outside.before(.number(index)) { outside.kill() }
            _ = try await outside.launch()
            guard let call = outside.interrupted else { break }
            guard let app = try bench.store.appState(), app.accessLastSeen == .limited else { continue }
            isEverOnRecord = true
            let inView = Set(bench.library.identifiers()), place: Comment = "before call \(index), \(call)"
            #expect(try bench.store.rows().allSatisfy { inView.contains($0.id) }, place)
            #expect(try bench.store.decisions().allSatisfy { inView.contains($0.item) }, place)
            #expect(try bench.store.groups().allSatisfy { inView.isSuperset(of: $0.members) }, place)
            let compared = try bench.store.distances().flatMap { [$0.pair.first, $0.pair.second] }
            #expect(inView.isSuperset(of: compared), place)
            #expect(app.months.values.allSatisfy { inView.isSuperset(of: $0.reviewed) }, place)
            #expect(!bench.copyStorage.names("copy-2") && !bench.copyStorage.names("clip"), place)
        }
        #expect(isEverOnRecord)
    }

    /// The same, with nothing going wrong: the user hears of both.
    @Test(arguments: [PhotosAccess.limited, .declined])
    func bothPiecesOfUnfinishedWorkAreTold(access: PhotosAccess) async throws {
        _ = try await leaveUnfinished(bench)
        bench.library.setSelected(false, "a")
        bench.library.setAccess(access)
        let engine = try await bench.launch()
        let summary = try #require(engine.settled.first)
        #expect(summary.outcome == .accessReduced)
        #expect((summary.removed, summary.present) == (0, access == .limited ? 1 : 0))
        #expect(summary.notCheckable == (access == .limited ? 1 : 2))
        #expect(engine.status.value.app.notices == [.attemptSettled(summary), .copyMayBeSaved])
    }

    // MARK: Steps

    /// Nothing of the library is on disk but the counts of what was sent.
    private func expectNothingOnDiskButCounts() throws {
        #expect(try bench.store.rows().isEmpty && bench.store.decisions().isEmpty && bench.store.groups().isEmpty)
        #expect(try bench.store.distances().isEmpty)
        #expect(bench.copyStorage.entries.isEmpty)
        #expect(bench.attempts.entries.count == 1)
        #expect(bench.attempts.entries[0].text.contains(#""watches":[]"#))
        #expect(try bench.store.appState()?.months.isEmpty == true)
    }

    /// An unanswered request for `a` and `b`, and a copy of `video` that was saved and not checked.
    /// - Returns: the request.
    private func leaveUnfinished(_ bench: EngineBench) async throws -> UUID {
        bench.library.add(.video("video", at: 100), content: .file)
        for (second, id) in (["a", "b"] as [ItemID]).enumerated() { bench.library.add(.photo(id, at: Double(second))) }
        bench.library.holdNotices()
        let outside = Outside(bench)
        let engine = try await outside.launch()
        for id in ["a", "b"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        try await engine.queue.sendAndDie("a", "b", removing: false, bench.library)
        let attempt = try #require(engine.queue.updates.value.unresolved).id
        outside.before(.named("saved")) { outside.kill() }
        _ = try? await engine.copies.make(.video1080, of: "video")
        try #require(bench.attempts.hasOpenAttempt)
        try #require(try CopyJournal(bench.copyStorage).running?.copy == "copy-1")
        _ = bench.library.takeNotices()
        return attempt
    }

    /// Decisions of every kind, two copy pairs, a month in progress and settings. Nothing is unfinished.
    private func launch() async throws -> ReviewEngine {
        bench.lookAlike(["keeper", "other"])
        let engine = try await bench.launch(holding: [
            .photo("a"), .photo("b", at: 60), .photo("keeper", at: 200), .photo("other", at: 201),
            .video("video", at: 300), .video("clip", at: 400),
        ])
        for id in ["video", "clip"] as [ItemID] { _ = try await engine.copies.make(.video1080, of: id) }
        await engine.setLevel(.strict)
        await engine.setSharesLibrary(true)
        await engine.deliver(bench.library)
        await engine.queue.update(groups: [.of("keeper", "other", level: .strict)])
        for id in ["a", "b"] as [ItemID] {
            try await engine.queue.delete(id, from: .months)
            await engine.setReviewed(true, [id], in: YearMonth(year: 2024, month: 10))
        }
        try await engine.queue.queueOthers(in: PhotoGroup.of("keeper", "other").id)
        try await engine.queue.deleteOriginal(replacedBy: "copy-1")
        return engine
    }

    private func hear(_ access: PhotosAccess, _ heard: Heard, _ engine: ReviewEngine) async throws -> ReviewEngine {
        bench.library.setAccess(access)
        switch heard {
        case .byNotice: await engine.deliver(bench.library)
        case .inForeground:
            await engine.enterForeground()
            await engine.finishWork()
        case .atLaunch: return try await bench.launch()
        }
        return engine
    }
}

extension Data {
    var text: String { String(decoding: self, as: UTF8.self) }
}

extension MemoryJournal {
    /// Whether the last thing on disk is a request that nobody has closed.
    var hasOpenAttempt: Bool { entries.last?.text.hasPrefix(#"{"opened"#) == true }
}
