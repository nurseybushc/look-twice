import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// The watch on the keepers and copies an earlier batch rested on. Nothing can bring back what was deleted, so the
/// app says once that the photo it kept is missing.
@Suite struct AfterABatch {
    let bench = EngineBench()

    enum Support: ItemID, CaseIterable { case keeper, copy = "copy-1" }

    /// Missing when Photos says it is done: it is on the result screen, and not reported a second time.
    @Test(arguments: Support.allCases, [Change.removed, .hidden])
    func missingUnderThePromptIsOnTheResult(support: Support, change: Change) async throws {
        let engine = try await launch(support)
        bench.library.onPrompt { [bench] _ in
            change.happen(to: support.rawValue, in: bench.library)
            return .delete
        }
        #expect(await engine.queue.send("photo")?.summary?.missingSupports == 1)
        await engine.deliver(bench.library)
        #expect(try bench.notices.isEmpty)
        _ = try await bench.launch()
        #expect(try bench.notices.isEmpty)
    }

    enum Heard: CaseIterable { case byNotice, inForeground, atLaunch }

    /// Missing later. Home says so once, however the app hears of it, and names the batch.
    @Test(arguments: Support.allCases, Heard.allCases)
    func missingLaterIsReportedOnce(support: Support, heard: Heard) async throws {
        var engine = try await launch(support)
        let summary = try #require(await engine.queue.send("photo")?.summary)
        #expect(summary.missingSupports == 0)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty)

        bench.library.remove([support.rawValue])
        switch heard {
        case .byNotice: await engine.deliver(bench.library)
        case .inForeground: await engine.enterForeground()
        case .atLaunch: engine = try await bench.launch()
        }
        let notice = Notice.keptItemMissing(batch: summary.id, sentAt: summary.startedAt, count: 1, missing: 1)
        #expect(engine.status.value.app.notices == [notice])

        await engine.dismiss(notice)
        bench.library.touch("bystander")
        await engine.deliver(bench.library)
        await engine.enterForeground()
        #expect(engine.status.value.app.notices.isEmpty)
        _ = try await bench.launch()
        #expect(try bench.notices.isEmpty)
    }

    /// The user takes it out of a limited selection, which looks like a delete to the app.
    @Test(arguments: Support.allCases)
    func leavingTheSelectionIsReported(support: Support) async throws {
        let engine = try await launch(support, .limited)
        await engine.queue.send("photo")
        await engine.deliver(bench.library)
        bench.library.setSelected(false, support.rawValue)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.count == 1)
    }

    /// The watch covers thirty days from the moment the batch was sent, to the second.
    @Test(arguments: [(-1, true), (0, false), (1, false)] as [(TimeInterval, Bool)])
    func theWatchEnds(seconds: TimeInterval, isReported: Bool) async throws {
        let bench = QueueBench()
        let queue = try await bench.launch(group: ["keeper", "photo", "third"])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "photo", "third").id)
        let summary = try #require(await queue.send("photo", "third")?.summary)
        bench.library.remove(["keeper"])
        let end = summary.startedAt + 30 * 24 * 60 * 60
        bench.clock.setNext(to: end + seconds)
        #expect(await queue.missingSupports().count == (isReported ? 1 : 0))
        // Past its end the keeper is off the disk too.
        #expect(bench.attempts.names("keeper") == isReported)
    }

    /// One batch rested on two copies, and they go missing one after the other. The number covers both, whether or
    /// not the user has seen the first notice by then.
    @Test(arguments: [true, false])
    func everyMissingCopyOfABatchIsCounted(isFirstSeen: Bool) async throws {
        let engine = try await bench.launch(holding: [.video("one"), .video("two", at: 100)])
        try await engine.sendReplaced("one", "two")
        for copy in ["copy-1", "copy-2"] as [ItemID] {
            if isFirstSeen, let notice = engine.status.value.app.notices.first { await engine.dismiss(notice) }
            bench.library.remove([copy])
            await engine.deliver(bench.library)
        }
        #expect(engine.status.value.app.notices.map(\.missing) == [2])
    }

    /// The second one goes missing after the look that found the first, and before that one is taken off the watch.
    @Test func whatGoesMissingMeanwhileIsReportedNext() async throws {
        let bench = QueueBench()
        let queue = try await bench.launch(photos: ["k1", "p1", "k2", "p2"])
        await queue.update(groups: [.of("k1", "p1"), .of("k2", "p2")])
        for group in queue.updates.value.groups { try await queue.queueOthers(in: group.id) }
        await queue.send("p1", "p2")
        bench.library.remove(["k1"])
        let notices = await queue.missingSupports()
        bench.library.remove(["k2"])
        await queue.reported(notices)
        #expect(notices.map(\.missing) == [1])
        #expect(await queue.missingSupports().map(\.missing) == [2])
    }

    /// A second request is open when the copy goes missing, and the app is killed under that prompt. The copy is not
    /// reported again, and the request is still on disk, also when there was no room to write the journal anew.
    @Test(arguments: [true, false])
    func aMissingCopyIsReportedOnceAlsoWithARequestOpen(isNearlyFull: Bool) async throws {
        for item in [.video("video"), .photo("a", at: 100)] as [LibraryItem] { bench.library.add(item, content: .file) }
        bench.library.holdNotices()
        var parts = bench.parts()
        if isNearlyFull { parts.attemptJournal = NearlyFull(storage: bench.attempts) }
        let engine = try await bench.launch(parts)
        try await engine.sendReplaced("video")
        try await engine.queue.delete("a", from: .months)
        try await engine.queue.sendAndDie("a", removing: false, bench.library)
        bench.library.remove(["copy-1"])
        await engine.deliver(bench.library)
        let told = try #require(engine.status.value.app.notices.first)
        await engine.dismiss(told)

        let relaunched = try await bench.launch()
        #expect(!relaunched.status.value.app.notices.contains(told))
        #expect(relaunched.settled.map(\.present) == [1])
    }

    /// The disk is full when the copy goes missing, so the notice is on screen only. The next launch gives it again.
    @Test func aMissingCopyThatWasNotNotedIsReportedAgain() async throws {
        let engine = try await bench.launch(holding: [.video("video")])
        try await engine.sendReplaced("video")
        bench.library.remove(["copy-1"])
        bench.store.fail()
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.map(\.missing) == [1])
        bench.store.fail(false)
        #expect(try await bench.launch().status.value.app.notices.map(\.missing) == [1])
    }

    // MARK: Which batches are watched

    /// No answer came and the photo is gone, so its keeper may be all that is left.
    @Test(arguments: Support.allCases, [true, false])
    func anUnansweredBatchIsWatchedOnlyIfSomethingIsGone(support: Support, isGone: Bool) async throws {
        try await launch(support).queue.sendAndDie("photo", removing: isGone, bench.library)
        let engine = try await bench.launch()
        #expect(engine.settled.count == 1)
        bench.library.remove([support.rawValue])
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.count == (isGone ? 2 : 1))
    }

    @Test(arguments: [PromptChoice.dontAllow, .fail(.error(about: []))])
    func aBatchThatRemovedNothingIsNotWatched(choice: PromptChoice) async throws {
        let engine = try await launch(.keeper)
        bench.library.onPrompt { _ in choice }
        await engine.queue.send("photo")
        #expect(!bench.attempts.names("keeper"))
        bench.library.remove(["keeper"])
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty)
    }

    /// A cut in access settled the request with the photo still there, and then the user chose Delete. What it rested
    /// on is watched from then on, unless the cut had taken it out of view.
    @Test(arguments: Support.allCases, [true, false])
    func aBatchDeletedAfterItWasSettledIsWatched(support: Support, isInView: Bool) async throws {
        let engine = try await launch(support)
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("photo")
        try await prompt.appears()
        bench.library.setSelected(isInView, support.rawValue)
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        #expect(engine.settled.map(\.present) == [1])
        #expect(!bench.attempts.names(support.rawValue))
        prompt.answer(.delete)
        #expect(await answer == .settledEarlier)
        #expect(bench.attempts.names(support.rawValue) == isInView)
        await engine.deliver(bench.library)
        await engine.enterForeground()
        #expect(engine.status.value.app.notices.map(\.missing) == [0])

        bench.library.remove([support.rawValue])
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.map(\.missing) == (isInView ? [0, 1] : [0]))
    }

    /// The cut had taken another photo of the batch out of view, so it was watched already. That goes on, for both.
    @Test(arguments: Support.allCases)
    func aBatchThatWasHalfOutOfViewIsWatchedOnce(support: Support) async throws {
        let engine = try await launch(support)
        try await engine.queue.delete("bystander", from: .months)
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("photo", "bystander")
        try await prompt.appears()
        bench.library.setSelected(false, "bystander")
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        prompt.answer(.delete)
        #expect(await answer == .settledEarlier)
        await engine.deliver(bench.library)
        await engine.enterForeground()

        bench.library.remove([support.rawValue])
        await engine.deliver(bench.library)
        let counts = engine.status.value.app.notices.compactMap {
            if case .keptItemMissing(_, _, let count, let missing) = $0 { [count, missing] } else { nil }
        }
        #expect(counts == [[2, 1]])

        for notice in engine.status.value.app.notices { await engine.dismiss(notice) }
        await engine.enterForeground()
        #expect(engine.status.value.app.notices.isEmpty)
    }

    /// Two batches, two keepers, and each notice names its own batch.
    @Test func eachBatchHasAWatchOfItsOwn() async throws {
        let bench = QueueBench()
        let groups = [PhotoGroup.of("k1", "p1"), .of("k2", "p2")]
        let queue = try await bench.launch(photos: ["k1", "p1", "k2", "p2"])
        await queue.update(groups: groups)
        var batches: [UUID] = []
        for (group, photo) in zip(groups, ["p1", "p2"] as [ItemID]) {
            try await queue.queueOthers(in: group.id)
            batches.append(try #require(await queue.send(photo)?.summary).id)
        }
        for (keeper, batch) in zip(["k2", "k1"] as [ItemID], batches.reversed()) {
            bench.library.remove([keeper])
            let notices = await queue.missingSupports()
            #expect(notices.count == 1)
            if case .keptItemMissing(let named, _, _, _) = notices.first { #expect(named == batch) }
            await queue.reported(notices)
        }
        #expect(await queue.missingSupports().isEmpty)
    }

    // MARK: What does not set it off

    /// A notice names the photo that was kept, and it is still there.
    @Test(arguments: Support.allCases, [Change.edited, .favorited, .dated])
    func aChangeToAPhotoThatIsStillThereIsNotReported(support: Support, change: Change) async throws {
        let engine = try await launch(support)
        await engine.queue.send("photo")
        change.happen(to: support.rawValue, in: bench.library)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty)
        #expect(bench.attempts.names(support.rawValue))
    }

    /// Access shrank and the photo is out of view. It is dropped from the watch at once, so a delete after that is
    /// never reported either.
    @Test(arguments: Support.allCases, Heard.allCases)
    func aCutInAccessIsNoMissingPhoto(support: Support, heard: Heard) async throws {
        for access in [PhotosAccess.limited, .declined] {
            try await AfterABatch().cut(access, support, heard)
        }
    }

    private func cut(_ access: PhotosAccess, _ support: Support, _ heard: Heard) async throws {
        var engine = try await launch(support)
        await engine.queue.send("photo")
        await engine.deliver(bench.library)
        bench.library.setSelected(false, support.rawValue)
        for level in [access, .full] {
            bench.library.setAccess(level)
            switch heard {
            case .byNotice: await engine.deliver(bench.library)
            case .inForeground: await engine.enterForeground()
            case .atLaunch: engine = try await bench.launch()
            }
            #expect(engine.status.value.app.notices.isEmpty, "\(access), then \(level)")
            #expect(!bench.attempts.names(support.rawValue), "\(access), then \(level)")
        }
        bench.library.remove([support.rawValue])
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty, "\(access)")
    }

    /// Access is cut just before any one call the app makes while it works through a change.
    @Test func aCutInAccessWhileTheAppWorksIsNoMissingPhoto() async throws {
        for index in 0... {
            let bench = EngineBench(), outside = Outside(bench)
            for (second, id) in (["video", "other"] as [ItemID]).enumerated() {
                bench.library.add(.video(id, at: Double(100 * second)), content: .file)
            }
            bench.library.holdNotices()
            let engine = try await outside.launch()
            try await engine.sendReplaced("video")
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
            #expect(engine.status.value.app.notices.isEmpty, "before call \(index), \(call)")
        }
    }

    @Test(arguments: Support.allCases)
    func anotherLibraryIsNoMissingPhoto(support: Support) async throws {
        await (try await launch(support)).queue.send("photo")
        bench.library.replaceIdentifiers()
        let engine = try await bench.launch()
        #expect(engine.status.value.app.notices == [.libraryReplaced])
        #expect(!bench.attempts.names(support.rawValue))
    }

    // MARK: Steps

    /// `photo` is queued against its keeper, or as replaced by its copy.
    private func launch(_ support: Support, _ access: PhotosAccess = .full) async throws -> ReviewEngine {
        bench.lookAlike(["keeper", "photo"])
        let engine = try await bench.launch(holding: [
            support == .copy ? .video("photo") : .photo("photo"), .photo("keeper", at: 1), .photo("bystander", at: 9),
        ])
        if support == .copy {
            _ = try await engine.copies.make(.video1080, of: "photo")
            try await engine.queue.deleteOriginal(replacedBy: "copy-1")
        } else {
            await engine.queue.update(groups: [.of("keeper", "photo")])
            try await engine.queue.queueOthers(in: PhotoGroup.of("keeper", "photo").id)
        }
        if access != .full {
            bench.library.setAccess(access)
            await engine.deliver(bench.library)
            try #require(engine.queue["photo"]?.stale == nil && engine.queue["photo"] != nil)
        }
        return engine
    }
}

extension Notice {
    /// How many kept items it reports missing.
    fileprivate var missing: Int { if case .keptItemMissing(_, _, _, let missing) = self { missing } else { 0 } }
}

extension TestClock {
    /// Makes the next reading give this time.
    func setNext(to date: Date) { advance(by: date.timeIntervalSince(now) - 1) }
}
