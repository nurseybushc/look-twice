import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What is known to be wrong, each as the shortest sequence that shows it. A test here fails as soon as its fault is
/// gone. It then loses its `withKnownIssue` and moves to the suite of its rule.
@Suite struct Open {
    // MARK: A photo can be lost

    /// Safety rule 7. A video without a capture date and its copy, after access was revoked and restored.
    @Test func aPairWithoutCaptureDatesGoesInOneBatch() async throws {
        let bench = EngineBench()
        var video = LibraryItem.video("video")
        video.capturedAt = nil
        let engine = try await bench.launch(holding: [video])
        try #require(try await engine.copies.make(.video1080, of: "video").check == .passed)
        for access in [PhotosAccess.declined, .full] {
            bench.library.setAccess(access)
            await engine.deliver(bench.library)
        }
        for id in ["video", "copy-1"] as [ItemID] { try await engine.queue.delete(id, from: .videos) }
        await engine.queue.sendEverything()
        withKnownIssue("Two missing capture dates do not count as the same date, so the pair is never rebuilt.") {
            #expect(bench.library.requests != [["copy-1", "video"]] && bench.library.requests != [["video", "copy-1"]])
        }
    }

    /// Copy rule 4. Access is cut during the export, and the app has not heard of it when the copy is checked.
    @Test func aCopyPassesWhileItsAlbumsAreOutOfSight() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        let album = Placement.Album(id: "album", title: "Album", acceptsAdditions: true)
        bench.library.add(.video("video"), content: .file, placement: Placement(albums: [album]))
        let engine = try await outside.launch()
        bench.library.holdNotices()
        outside.before(.named("write")) { bench.library.setAccess(.limited) }
        _ = try await engine.copies.make(.video1080, of: "video")
        try #require(bench.library["copy-1"]?.placement.albums == [])
        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        await withKnownIssue("Below full access both lists of albums read as empty, and that passes for equal.") {
            await #expect(throws: DecisionRefusal.self) { try await engine.queue.deleteOriginal(replacedBy: "copy-1") }
        }
    }

    /// Copy rule 7. The original is edited during the export. Later the store is lost and the edit is taken back.
    @Test func aCopyThatMayShowAnEditIsNamedAsIfItDidNot() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch()
        bench.library.holdNotices()
        outside.before(.named("write")) { bench.library.edit("video") }
        #expect(try await engine.copies.make(.video1080, of: "video").check == .failed([.originalChanged]))
        for access in [PhotosAccess.declined, .full] {
            bench.library.setAccess(access)
            await engine.deliver(bench.library)
        }
        bench.library.revert("video")
        await engine.deliver(bench.library)
        await withKnownIssue("The name is chosen before the export, so it says that the original was not edited.") {
            await #expect(throws: CheckAgainRefusal.madeFromEdited) { try await engine.copies.checkAgain("copy-1") }
        }
    }

    /// Safety rule 2. The photo carried an edit that the user overrode, and it is edited again while the final review
    /// opens, before the notice comes.
    @Test func anEditWhileTheReviewOpensIsFrozenIntoTheList() async throws {
        let places = try await DeleteInterruptions.placesSentPast(.edited, .edited)
        withKnownIssue("The recheck compares the photo with the list, not with the photo the user decided about.") {
            #expect(places == [])
        }
    }

    /// Safety rule 6. The disk is full when the first answer comes. Then there is room again, and the next list is
    /// sent.
    @Test func aRequestGoesOutBeforeTheOutcomeOfTheLastOneIsOnDisk() async throws {
        let bench = QueueBench()
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        bench.library.onPrompt { _ in
            bench.attempts.fail()
            return .delete
        }
        await queue.send("a")
        bench.attempts.fail(false)
        let prompt = HeldPrompt(bench.library)
        async let second = queue.send("b")
        await prompt.appears()
        let isUnrecorded = bench.attempts.names("a")
        prompt.answer(.delete)
        #expect(await second?.summary?.removed == 1)
        withKnownIssue("A failed write closes the attempt in memory, and nothing writes it down before the next one.") {
            #expect(!isUnrecorded)
        }
    }

    // MARK: The user is told too much or too little

    /// The kept copy goes missing while a second request is open, and the app is killed under that prompt.
    @Test func aMissingCopyIsReportedAgainAfterAKill() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.video("video"), .photo("a", at: 100)])
        try await sendReplaced(["video"], engine)
        try await engine.queue.delete("a", from: .months)
        try await engine.queue.sendAndDie("a", removing: false, bench.library)
        bench.library.remove(["copy-1"])
        await engine.deliver(bench.library)
        let told = engine.status.value.app.notices
        try #require(told.count == 1)
        await engine.dismiss(told[0])
        let relaunched = try await bench.launch()
        withKnownIssue("While an attempt is open, the journal does not take down that the copy was reported.") {
            #expect(!relaunched.status.value.app.notices.contains(told[0]))
        }
    }

    /// One batch rested on two copies. They go missing one after the other, and the user reads both notices later.
    @Test func theSecondMissingCopyOfABatchIsNeverReported() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.video("one"), .video("two", at: 100)])
        try await sendReplaced(["one", "two"], engine)
        for copy in ["copy-1", "copy-2"] as [ItemID] {
            bench.library.remove([copy])
            await engine.deliver(bench.library)
        }
        let missing = engine.status.value.app.notices.map {
            if case .keptItemMissing(_, _, _, let missing) = $0 { missing } else { 0 }
        }
        withKnownIssue("The second notice equals the first one, so it is taken for a repeat and dropped.") {
            #expect(missing.reduce(0, +) == 2)
        }
    }

    /// Access is cut while the app works through a change, before its next look at access.
    @Test func aCutInAccessIsReportedAsAMissingCopy() async throws {
        var places: [String] = []
        for index in 0... {
            let bench = EngineBench(), outside = Outside(bench)
            for (second, id) in (["video", "other"] as [ItemID]).enumerated() {
                bench.library.add(.video(id, at: Double(100 * second)), content: .file)
            }
            bench.library.holdNotices()
            let engine = try await outside.launch()
            try await sendReplaced(["video"], engine)
            _ = try await engine.copies.make(.video1080, of: "other")
            await engine.deliver(bench.library)
            bench.library.touch("copy-2")
            outside.startCounting()
            outside.before(.number(index)) {
                bench.library.setSelected(false, "copy-1")
                bench.library.setAccess(.limited)
            }
            await engine.deliver(bench.library)
            await engine.deliver(bench.library)
            guard let call = outside.interrupted else { break }
            if !engine.status.value.app.notices.isEmpty { places.append("\(index), \(call)") }
        }
        withKnownIssue("The watch runs on the library as it is, and access was looked at some steps before.") {
            #expect(places == [])
        }
    }

    /// The app is killed right after it settled what an earlier launch had left.
    @Test func aKillLosesWhatTheUserHadToBeTold() async throws {
        var places: [String] = []
        for index in 0... {
            let bench = EngineBench()
            let engine = try await bench.launch(holding: [.photo("a")])
            try await engine.queue.delete("a", from: .months)
            try await engine.queue.sendAndDie("a", removing: true, bench.library)
            let outside = Outside(bench)
            outside.before(.number(index)) { outside.kill() }
            _ = try await outside.launch()
            guard let call = outside.interrupted else { break }
            _ = try await bench.launch()
            if try bench.notices.isEmpty { places.append("\(index), \(call)") }
        }
        withKnownIssue("The attempt is closed on disk first, and what to say about it is saved after that.") {
            #expect(places == [])
        }
    }

    /// Nothing has changed since the last launch, and the user has not seen the notice yet.
    @Test func aLaunchShowsNoneOfWhatTheUserHadToBeTold() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.photo("a")])
        try await engine.queue.delete("a", from: .months)
        try await engine.queue.sendAndDie("a", removing: false, bench.library)
        #expect(try await bench.launch().settled.count == 1)
        let relaunched = try await bench.launch()
        #expect(try bench.notices.count == 1)
        withKnownIssue("The app state read from disk reaches the screens only once something in it changes.") {
            #expect(relaunched.settled.count == 1)
        }
    }

    /// Photos holds an edited copy as more than one file. The copy lost its content, and the user is told to look for
    /// it in iCloud.
    @Test func anEditedCopyIsCalledNotOnTheDevice() async throws {
        let bench = QueueBench()
        let (_, _, copy) = try await bench.launchWithCopy()
        try bench.copyStorage.replace(with: [])
        let (_, maker, _) = try await bench.launchWithCopies()
        bench.library.edit(copy)
        let check = try? await maker.checkAgain(copy).check
        withKnownIssue("Its file cannot be read as one, and every failed read counts as not on the device.") {
            #expect(check == .failed([.content]))
        }
    }

    // MARK: A decision is lost that nothing touched

    /// The original is queued as replaced by its copy. Another photo of its group is marked as a favorite.
    @Test func aChangeToAGroupUntiesAnOriginalFromItsCopy() async throws {
        let bench = QueueBench()
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("other", at: 1))
        await queue.deliver(bench.library)
        await queue.update(groups: [.of("other", "live")])
        try await queue.deleteOriginal(replacedBy: copy)
        let list = try await queue.review("live")
        bench.library.setFavorite(true, "other")
        await queue.deliver(bench.library)
        await withKnownIssue("Only the original is read, so the copy counts as gone and its record is dropped.") {
            #expect(queue["live"]?.stale == nil)
            #expect(await queue.confirm(list.id).summary?.removed == 1)
        }
    }

    /// The original is queued against its group's keeper. Its smaller copy is marked as a favorite.
    @Test func aChangeToItsCopyUntiesAPhotoFromItsKeeper() async throws {
        let bench = QueueBench()
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("keeper", at: 1))
        await queue.deliver(bench.library)
        await queue.update(groups: [.of("keeper", "live")])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "live").id)
        bench.library.setFavorite(true, copy)
        await queue.deliver(bench.library)
        withKnownIssue("The keeper is not read, so it counts as gone.") {
            #expect(queue["live"]?.stale == nil)
        }
    }

    /// A copy is copied as well, and Photos tells of the new item.
    @Test func copyingACopyUnchecksTheFirstPair() async throws {
        let bench = QueueBench()
        let (queue, maker, copy) = try await bench.launchWithCopy()
        try #require(try await maker.make(.videoOwnSize, of: copy).check == .passed)
        await queue.deliver(bench.library)
        await withKnownIssue("Of the first pair only the copy is read, so the original counts as gone.") {
            await #expect(throws: Never.self) { try await queue.deleteOriginal(replacedBy: copy) }
        }
    }

    // MARK: Something stays on disk

    /// Access is lost while the disk is full. Later there is room again.
    @Test func whatCouldNotBeErasedStays() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.photo("a")])
        try await engine.queue.delete("a", from: .months)
        bench.store.fail()
        bench.library.setAccess(.declined)
        await engine.deliver(bench.library)
        bench.store.fail(false)
        await engine.setSharesLibrary(true)
        _ = try await bench.launch()
        let rows = try bench.store.rows(), decisions = try bench.store.decisions()
        withKnownIssue("The app notes that access is gone although erasing failed, so it never tries again.") {
            #expect(rows.isEmpty && decisions.isEmpty)
        }
    }

    /// There is room for one more line in the journal, and none to write it anew without the photos it named.
    @Test func aSettledAttemptStillNamesItsPhotos() async throws {
        struct NearlyFull: JournalStorage {
            let storage: MemoryJournal
            func read() throws -> [Data] { try storage.read() }
            func append(_ entry: Data) throws { try storage.append(entry) }
            func replace(with entries: [Data]) throws { throw CocoaError(.fileWriteOutOfSpace) }
        }
        let bench = EngineBench()
        bench.library.add(.photo("a"))
        var parts = bench.parts()
        parts.attemptJournal = NearlyFull(storage: bench.attempts)
        let engine = try await bench.launch(parts)
        try await engine.queue.delete("a", from: .months)
        #expect(await engine.queue.send("a")?.summary?.removed == 1)
        _ = try await bench.launch()
        withKnownIssue("No launch writes the journal anew unless an attempt or a watch is closed in it.") {
            #expect(!bench.attempts.names("a"))
        }
    }

    /// Not on disk, but still in what the screens are shown.
    @Test func theQueueGoesOnShowingPairsAfterAccessIsLost() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.video("video")])
        _ = try await engine.copies.make(.video1080, of: "video")
        bench.library.setAccess(.declined)
        await engine.deliver(bench.library)
        withKnownIssue("The queue publishes its state before the copy journal is erased.") {
            #expect(engine.queue.updates.value.pairs.isEmpty)
        }
    }

    // MARK: Steps

    /// Copies these videos, queues each as replaced, and deletes them in one batch.
    private func sendReplaced(_ videos: [ItemID], _ engine: ReviewEngine) async throws {
        for id in videos {
            let copy = try #require(try await engine.copies.make(.video1080, of: id).pairedCopy)
            try await engine.queue.deleteOriginal(replacedBy: copy)
        }
        await engine.queue.sendEverything()
        try #require(engine.queue.updates.value.decisions.isEmpty)
    }
}

/// Sequences that keep every rule as it is written and still leave the user with less than they decided. The
/// contract would have to say more, and that is for a person to decide.
@Suite struct ContractGaps {
    /// The user queues a video, and then says on the compare screen that its copy replaces it.
    @Test func anOriginalQueuedTwiceDoesNotRestOnItsCopy() async throws {
        let bench = QueueBench()
        let (queue, _, copy) = try await bench.launchWithCopy()
        try await queue.delete("video", from: .videos)
        try await queue.deleteOriginal(replacedBy: copy)
        bench.library.remove([copy])
        await queue.send("video")
        withKnownIssue("A photo decision stays as it was, so the later choice does not tie it to the copy.") {
            #expect(bench.library.keeps("video"))
        }
    }

    /// The copy in the middle is gone, and what is left are the original and the copy of its copy.
    @Test func anOriginalAndTheCopyOfItsCopyGoInOneBatch() async throws {
        let bench = QueueBench()
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, _) = try await bench.launchWithCopies()
        for original in ["video", "copy-1"] as [ItemID] {
            _ = try await maker.make(original == "video" ? .videoOwnSize : .video1080, of: original)
        }
        bench.library.remove(["copy-1"])
        for id in ["video", "copy-2"] as [ItemID] { try await queue.delete(id, from: .videos) }
        await queue.sendEverything()
        withKnownIssue("A pair is a copy and the item it was made from, so these two count as strangers.") {
            #expect(!bench.library.entries.isEmpty)
        }
    }

    /// The first prompt is still up when access is cut. That settles the attempt and unlocks its photos, so the user
    /// can decide the other way round, and then both prompts are answered.
    @Test func aPromptThatOutlivesItsAttemptTakesTheOnlyPhotoLeft() async throws {
        let bench = QueueBench(), group = PhotoGroup.of("keeper", "other")
        let queue = try await bench.launch(group: ["keeper", "other"])
        try await queue.queueOthers(in: group.id)
        let prompt = HeldPrompt(bench.library)
        async let first = queue.send("other")
        await prompt.appears()
        bench.library.setAccess(.limited)
        _ = await queue.reconcile(as: .accessReduced)
        try await queue.makeKeeper("other", in: group.id)
        try await queue.queueOthers(in: group.id)
        bench.library.onPrompt { _ in .delete }
        await queue.send("keeper")
        prompt.answer(.delete)
        #expect(await first == .settledEarlier)
        withKnownIssue("An attempt counts as resolved once it is settled, and iOS can still carry it out.") {
            #expect(!bench.library.entries.isEmpty)
        }
    }
}
