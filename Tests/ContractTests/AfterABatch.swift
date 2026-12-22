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

    @Test(arguments: [PromptChoice.dontAllow, .fail("Photos is busy.")])
    func aBatchThatRemovedNothingIsNotWatched(choice: PromptChoice) async throws {
        let engine = try await launch(.keeper)
        bench.library.onPrompt { _ in choice }
        await engine.queue.send("photo")
        #expect(!bench.attempts.names("keeper"))
        bench.library.remove(["keeper"])
        await engine.deliver(bench.library)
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

extension TestClock {
    /// Makes the next reading give this time.
    func setNext(to date: Date) { advance(by: date.timeIntervalSince(now) - 1) }
}
