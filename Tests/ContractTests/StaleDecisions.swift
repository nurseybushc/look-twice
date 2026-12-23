import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Why a decision needs another look, and that it goes on needing one until the user decides again.
@Suite struct StaleDecisions {
    let bench = QueueBench()

    /// Each reason, by its cause. Undoing the cause clears nothing, and neither does a relaunch.
    @Test(arguments: StaleReason.allCases)
    func staleStaysUntilTheUserDecidesAgain(reason: StaleReason) async throws {
        let setup = try await Setup(reason, bench)
        #expect(setup.queue["photo"]?.stale == nil && setup.queue["photo"] != nil)
        var queue = try await setup.cause()
        #expect(queue["photo"]?.stale == reason)

        queue = try await setup.undo()
        #expect(queue["photo"]?.stale == reason)
        #expect(await queue.openReview(of: ["photo"]).held == ["photo": .stale(reason)])
        queue = try await bench.launchWithCopies().0
        await queue.validate()
        #expect(queue["photo"]?.stale == reason)
        #expect(await queue.send("photo") == nil)
        #expect(bench.library.requests.isEmpty)

        try await queue.delete("photo", from: .months, overriding: .all)
        #expect(queue["photo"]?.stale == nil)
        await queue.send("photo")
        #expect(bench.library.requests == [["photo"]])
    }

    /// Taking a mark off or moving a date is no edit, and while the app runs Photos says so.
    @Test(arguments: [Change.unfavorited, .dated, .captioned])
    func aChangeKnownToBeNoEditLeavesTheDecision(change: Change) async throws {
        let queue = try await launchDecided(change)
        change.happen(to: "photo", in: bench.library)
        await queue.deliver(bench.library)
        #expect(queue["photo"]?.stale == nil)
        await queue.send("photo")
        #expect(bench.library.requests == [["photo"]])
    }

    /// Nobody saw what it was, so it counts as an edit: found at a launch, or named without a kind.
    @Test(arguments: [Change.unfavorited, .dated, .captioned], [true, false])
    func aChangeNobodyClassifiedCountsAsAnEdit(change: Change, isRelaunch: Bool) async throws {
        var queue = try await launchDecided(change)
        change.happen(to: "photo", in: bench.library)
        if isRelaunch {
            queue = try await bench.launch()
            await queue.validate()
        } else {
            await queue.libraryChanged(LibraryNotice(touched: ["photo"]))
        }
        #expect(queue["photo"]?.stale == .edited)
        #expect(await queue.send("photo") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    /// Photos may call it a change of something else. The photo itself still shows it.
    @Test func anEditCountsWhateverPhotosCallsTheChange() {
        let before = ItemState(modifiedAt: .distantPast)
        var edited = before, editedAgain = before
        edited.isEdited = true
        editedAgain.contentChangedAt = .distantFuture
        for after in [edited, editedAgain] { #expect(before.contentChanged(by: after, kind: .metadata)) }
    }

    /// The app comes to the front, and only then does Photos say what kind of change each was. At limited access there
    /// is no history that would name the items before that.
    @Test(arguments: [PhotosAccess.full, .limited], [Change.unfavorited, .dated, .captioned, .edited])
    func aChangeWhileTheAppWasAwayIsWhatPhotosSaysItIs(access: PhotosAccess, change: Change) async throws {
        let bench = EngineBench()
        for item in [LibraryItem.photo("photo"), .video("video", at: 500)] {
            bench.library.add(item, content: .file)
            change.prepare(item.id, in: bench.library)
        }
        let engine = try await bench.launch(holding: [])
        _ = try await engine.copies.make(.video1080, of: "video")
        bench.library.setAccess(access)
        await engine.deliver(bench.library)
        try await engine.queue.delete("photo", from: .months, overriding: .all)

        for id in ["photo", "video"] as [ItemID] { change.happen(to: id, in: bench.library) }
        await engine.enterForeground()
        await engine.deliver(bench.library)
        #expect(engine.queue["photo"]?.stale == (change == .edited ? .edited : nil))
        #expect(
            try engine.copyList(bench).map(\.status) == [.pair(change == .edited ? .fromEarlierVersion : .replacement)])
    }

    /// A Live Photo has a better photo in its group and a smaller copy. It is queued on the strength of one of the
    /// two, and a notice names only the other.
    @Test(arguments: [true, false])
    func aChangeToWhatADecisionDoesNotRestOnLeavesIt(restsOnCopy: Bool) async throws {
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("keeper", at: 1))
        await queue.deliver(bench.library)
        await queue.update(groups: [.of("keeper", "live")])
        if restsOnCopy {
            try await queue.deleteOriginal(replacedBy: copy)
        } else {
            try await queue.queueOthers(in: PhotoGroup.of("keeper", "live").id)
        }
        let list = try await queue.review("live")
        bench.library.setFavorite(true, restsOnCopy ? "keeper" : copy)
        await queue.deliver(bench.library)
        #expect(queue["live"]?.stale == nil)
        #expect(await queue.confirm(list.id).summary?.removed == 1)
    }

    /// A photo waits because it was marked as a favorite, and then the keeper or the copy it was queued against goes as
    /// well. That is what the user has to hear before deciding again.
    @Test(arguments: [true, false], Change.outOfView)
    func whatADecisionRestsOnGoesWhileItWaitsForAnotherReason(restsOnCopy: Bool, change: Change) async throws {
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("keeper", at: 1))
        if change == .deselected { bench.library.setAccess(.limited) }
        await queue.deliver(bench.library)
        await queue.update(groups: [.of("keeper", "live")])
        if restsOnCopy {
            try await queue.deleteOriginal(replacedBy: copy)
        } else {
            try await queue.queueOthers(in: PhotoGroup.of("keeper", "live").id)
        }
        // A notice about the one it does not rest on says nothing about the other.
        for touched in ["live", restsOnCopy ? "keeper" : copy] {
            bench.library.setFavorite(true, touched)
            await queue.deliver(bench.library)
            #expect(queue["live"]?.stale == .favorited)
        }

        change.happen(to: restsOnCopy ? copy : "keeper", in: bench.library)
        await queue.deliver(bench.library)
        #expect(queue["live"]?.stale == (restsOnCopy ? .copyUnavailable : .keeperUnavailable))
        // Now the user knows, and decides on the photo by itself.
        try await queue.delete("live", from: .months, overriding: .all)
        #expect(queue["live"] != nil && queue["live"]?.stale == nil && queue["live"]?.restsOn == nil)
    }

    // MARK: Photos that are gone

    /// The queue says how many decisions it dropped, until the user has seen the number.
    @Test func aDecisionWhosePhotoIsGoneIsRemovedAndCounted() async throws {
        let queue = try await bench.launch(photos: ["a", "b", "c", "d"])
        for id in ["a", "b", "c"] as [ItemID] { try await queue.delete(id, from: .months) }
        bench.library.remove(["a", "d"])
        bench.library.setHidden(true, "b")
        await queue.deliver(bench.library)
        #expect(queue.updates.value.decisions.keys.sorted() == ["c"])
        #expect(queue.updates.value.vanished == 2)

        // One more goes while the user reads that number.
        bench.library.remove(["c"])
        await queue.deliver(bench.library)
        await queue.acknowledgeVanished(2)
        #expect(queue.updates.value.vanished == 1)
        await queue.acknowledgeVanished(1)
        #expect(queue.updates.value.vanished == 0)
        // It was removed, not set aside, so a photo that comes back holds no decision.
        bench.library.setHidden(false, "b")
        await queue.deliver(bench.library)
        #expect(queue["b"] == nil)
    }

    /// Opening the queue finds out as well, with no notice and after a relaunch.
    @Test func openingTheReviewFindsWhatIsGone() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        bench.library.remove(["a"])
        for queue in [queue, try await bench.launch()] {
            #expect(await queue.openReview(of: ["a", "b"]).list?.items == ["b"])
            #expect(queue.updates.value.vanished == 1)
        }
    }

    /// So does each action on it. It is counted only if it held a decision.
    @Test(arguments: [true, false])
    func anActionOnAPhotoFindsThatItIsGone(isQueued: Bool) async throws {
        let group = PhotoGroup.of("keeper", "other", "third")
        let actions: [@Sendable (DeleteQueue) async throws -> Void] = [
            { try await $0.delete("other", from: .months) }, { try await $0.makeKeeper("other", in: group.id) },
            { try await $0.queueOthers(in: group.id); throw DecisionRefusal.unavailable },
        ]
        for action in actions {
            let bench = QueueBench()
            let queue = try await bench.launch(group: group.members)
            if isQueued { try await queue.queueOthers(in: group.id) }
            bench.library.remove(["other"])
            await #expect(throws: DecisionRefusal.unavailable) { try await action(queue) }
            #expect(queue["other"] == nil)
            #expect(queue.updates.value.groups.first?.keeper == "keeper")
            #expect(queue.updates.value.vanished == (isQueued ? 1 : 0))
        }
    }

    // MARK: Steps

    private func launchDecided(_ change: Change) async throws -> DeleteQueue {
        bench.library.add(.photo("photo"))
        change.prepare("photo", in: bench.library)
        let queue = try await bench.launch(photos: ["photo"])
        try await queue.delete("photo", from: .months, overriding: .all)
        return queue
    }

    /// Queues `photo` in the way a reason needs, then brings the reason about and takes it back.
    private struct Setup {
        let reason: StaleReason
        let bench: QueueBench
        let queue: DeleteQueue
        private let group = PhotoGroup.of("keeper", "photo", "third")
        private var library: FakeLibrary { bench.library }

        init(_ reason: StaleReason, _ bench: QueueBench) async throws {
            self.reason = reason
            self.bench = bench
            switch reason {
            case .copyUnavailable, .copyChanged:
                let (queue, _, copy) = try await bench.launchWithCopy(of: .video("photo"))
                try await queue.deleteOriginal(replacedBy: copy)
                self.queue = queue
            case .keeperIsItsCopy:
                bench.library.add(.photo("keeper", at: 3600, name: "looktwice-copy--photo.HEIC.heic"))
                bench.library.add(.live("photo"))
                queue = try await bench.launch(group: ["keeper", "photo", "third"])
                try await queue.queueOthers(in: group.id)
            case .becameLocked:
                bench.library.add(.raw("photo"))
                queue = try await bench.launch()
                try await queue.delete("photo", from: .months, overriding: .all)
            case .becameProtected:
                bench.library.add(.burst("photo"))
                queue = try await bench.launch()
                bench.library.holdNotices()
                try await queue.delete("photo", from: .months)
            case .changedWhileProtected:
                bench.library.add(.photo("photo"))
                bench.library.setFavorite(true, "photo")
                queue = try await bench.launch()
                bench.library.holdNotices()
                try await queue.delete("photo", from: .months, overriding: .all)
            case .lastOfGroup:
                queue = try await bench.launch(group: ["photo", "second"])
                try await queue.delete("photo", from: .months)
            default:
                queue = try await bench.launch(group: ["keeper", "photo", "third"])
                try await queue.queueOthers(in: group.id)
            }
        }

        func cause() async throws -> DeleteQueue {
            switch reason {
            case .edited: library.edit("photo")
            case .favorited: library.setFavorite(true, "photo")
            case .becameProtected: library.setPicked(true, "photo")
            case .changedWhileProtected: library.touch("photo")
            case .becameLocked:
                var gates = Gates.open
                gates.rawQueueing = false
                let updated = try await bench.launch(gates: gates)
                await updated.validate()
                return updated
            case .keeperUnavailable: library.setHidden(true, "keeper")
            case .keeperEdited: library.edit("keeper")
            case .keeperQueued: try await queue.delete("keeper", from: .months)
            case .keeperIsItsCopy: library.setDate(library["photo"]?.item.capturedAt, "keeper")
            case .regrouped: await queue.update(groups: [])
            case .lastOfGroup: try await queue.delete("second", from: .months)
            case .copyUnavailable: library.setHidden(true, "copy-1")
            case .copyChanged: library.edit("copy-1")
            }
            await queue.deliver(library)
            // Only a look at the file names shows the pair.
            if reason == .keeperIsItsCopy { _ = await queue.openReview(of: ["photo"]) }
            return queue
        }

        func undo() async throws -> DeleteQueue {
            switch reason {
            case .edited: library.revert("photo")
            case .favorited: library.setFavorite(false, "photo")
            case .becameProtected: library.setPicked(false, "photo")
            case .changedWhileProtected: library.setFavorite(false, "photo")
            case .becameLocked: return try await bench.launch()
            case .keeperUnavailable: library.setHidden(false, "keeper")
            case .keeperEdited: library.revert("keeper")
            case .keeperQueued: try await queue.keep("keeper")
            case .keeperIsItsCopy: library.setDate(.distantPast, "keeper")
            case .regrouped: await queue.update(groups: [group])
            case .lastOfGroup: try await queue.keep("second")
            case .copyUnavailable: library.setHidden(false, "copy-1")
            case .copyChanged: library.revert("copy-1")
            }
            await queue.deliver(library)
            return queue
        }
    }
}
