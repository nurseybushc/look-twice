import LookTwiceCore
import Photos
import Synchronization
import Testing

@testable import LookTwice

private let gateIsClosed: Comment = "The gate for real deletes is closed, so this app has no code to delete with."

extension OnADevice {
    /// A delete takes away what the app says it will, and nothing beside it. A person runs these once with iCloud
    /// Photos on and once with it off, on each version of iOS.
    ///
    /// The app locks RAW and burst photos until their gates open, and those gates wait for this very test. So the
    /// engine in here has both open, and no other engine does. This code is in a test bundle, which never goes to a
    /// user, and the app beside it still locks both.
    @Suite(.enabled(if: TestRun.deleter != nil, gateIsClosed)) struct Deletes {
        @Test func aScreenshot() async throws {
            try await delete("screenshot") { $0.traits.contains(.screenshot) }
        }
        @Test func aLivePhoto() async throws {
            try await delete("Live Photo", where: \.isLive)
        }
        @Test func anEditedPhoto() async throws {
            try await delete("edited photo") { $0.media == .photo && $0.isEdited && !$0.isRAW && $0.burst == nil }
        }
        @Test func aRAWPhoto() async throws {
            try await delete("RAW photo") { $0.isRAW && !isPair($0) }
        }
        @Test func aRAWAndJPEGPair() async throws {
            try await delete("RAW and JPEG pair", where: isPair)
        }

        /// Photos shows one photo of a burst for all of them. First one goes that it does not show, and then all but
        /// one, the shown one with them.
        @Test func somePhotosOfABurst() async throws {
            let bursts = Dictionary(grouping: try Fixtures.all("burst") { $0.burst != nil }) { $0.burst! }
            let (burst, all) = bursts.max { $0.value.count < $1.value.count }!
            let below = all.filter { !onShow(burst).contains($0.id) && ItemState($0).protections.isEmpty }
            guard below.count > 2 else { try Test.cancel("This needs a burst of four photos or more.") }

            let first = try await engine()
            try await first.queue.delete(below[0].id, from: .months)
            try await send(from: first, "one photo of a burst of \(all.count)")
            #expect(!onShow(burst).isEmpty)
            let question = "Open this burst in Photos. Are the other \(all.count - 1) photos all there?"
            #expect(await Person.says(question, ["Yes", "No"], about: below[1]) == "Yes")

            let second = try await engine()
            let group = try #require(second.queue.updates.value.groups.first { $0.kind == .burst(burst) })
            try await second.queue.makeKeeper(below[1].id, in: group.id)
            try await second.queue.queueOthers(in: group.id)
            try await send(from: second, "the others of that burst")
            #expect(onShow(burst).contains(below[1].id))
            #expect(await Person.says("Does Photos still show this one?", ["Yes", "No"], about: below[1]) == "Yes")
        }

        /// However long the list is, iOS has to ask once. This takes the photos for a large library.
        @Test(arguments: [100, 1_100]) func aLongList(of count: Int) async throws {
            let photos = try Fixtures.plainPhotos()
            guard photos.count > 5_000 else { try Test.cancel("This is no large library.") }
            let engine = try await engine()
            for photo in photos.prefix(count) { try await engine.queue.delete(photo.id, from: .months) }
            try await send(from: engine, "\(count) photos")
            #expect(await Person.says("Did iOS ask once, and about \(count) photos?", ["Yes", "No"]) == "Yes")
        }

        // MARK: Help

        private func engine() async throws -> ReviewEngine {
            var gates = Gates()
            gates.rawQueueing = true
            gates.burstQueueing = true
            return try await ReviewEngine.onThisDevice(gates, deleter: TestRun.deleter)
        }

        private func isPair(_ item: LibraryItem) -> Bool {
            item.isRAW && item.files.contains { [.photo, .alternatePhoto].contains($0.role) && !$0.isRAW }
        }

        private func onShow(_ burst: String) -> Set<ItemID> {
            let shown = PHAsset.fetchAssets(withBurstIdentifier: burst, options: nil)
            return Set((0..<shown.count).map { ItemID(shown.object(at: $0).localIdentifier) })
        }

        private func delete(_ kind: String, where isOne: (LibraryItem) -> Bool) async throws {
            let item = try Fixtures.all(kind, where: isOne)[0]
            let engine = try await engine()
            try await engine.queue.delete(item.id, from: .months, overriding: ItemState(item).protections)
            try await send(from: engine, "a \(kind)")
        }

        /// Sends all that is queued the way the app does, and compares the whole library before and after.
        private func send(from engine: ReviewEngine, _ what: String) async throws {
            let before = Fixtures.everything()
            let list = try await engine.reviewQueue()
            // The app names these files before it asks, so exactly these may be gone.
            let files = list.entries.flatMap { $0.item.files.map { $0.name ?? $0.type } }
            let first = list.entries[0].item
            try await Person.does("iOS asks next whether to delete \(what). Tap Delete there.", to: first)
            let answer = await engine.queue.confirm(list.id)
            guard case .answered(let summary, failure: nil) = answer, summary.outcome == .removed else {
                Issue.record("iOS did not delete \(what): \(answer)")
                return
            }
            let after = Fixtures.everything()
            #expect(summary.removed == list.items.count)
            #expect(Set(after.keys) == Set(before.keys).subtracting(list.items))
            for (id, item) in after {
                #expect(item.files == before[id]?.files, "\(item.fileName ?? "") lost a file.")
                #expect(item.burst == before[id]?.burst, "\(item.fileName ?? "") left its burst.")
            }
            Attachment.record(
                TestRun.report(
                    "Delete of \(what)",
                    [
                        "iCloud Photos: \(await Person.iCloudPhotos.value)",
                        "sent: \(list.items.count), gone: \(summary.removed), still there: \(after.count)",
                        "files gone: \(files.count > 20 ? "\(files.count)" : files.joined(separator: ", "))",
                    ]),
                named: "delete.txt")
        }
    }

    /// What can come between a decision and its delete.
    @Suite struct Outcomes {
        @Test(.enabled(if: TestRun.deleter != nil, gateIsClosed)) func dontAllowDeletesNothing() async throws {
            let photo = try Fixtures.plainPhotos()[0]
            let engine = try await ReviewEngine.onThisDevice(deleter: TestRun.deleter)
            try await engine.queue.delete(photo.id, from: .months)
            let list = try await engine.reviewQueue()
            let before = Fixtures.everything()
            try await Person.does("iOS asks next whether to delete this photo. Tap Don’t Allow there.", to: photo)
            let answer = await engine.queue.confirm(list.id)
            guard case .answered(let summary, failure: nil) = answer else {
                Issue.record("The app did not take that for a refusal: \(answer)")
                return
            }
            #expect(summary.outcome == .refused)
            #expect(Fixtures.everything() == before)
            #expect(engine.queue.updates.value.active.map(\.item) == [photo.id], "It is still queued.")
            #expect(await engine.queue.confirm(list.id) == .notSent(.noOpenReview), "A list is used once.")
            Attachment.record(
                TestRun.report("Don’t Allow", ["sent: 1, gone: \(summary.removed), still there: \(before.count)"]),
                named: "refused.txt")
        }

        @Test func aPhotoEditedAfterItWasQueuedIsNotSent() async throws {
            try await nothingIsSent(after: "Edit this photo in Photos, with any filter. Then come back here.")
        }

        @Test func aPhotoHiddenJustBeforeConfirmIsNotSent() async throws {
            try await nothingIsSent(after: "Hide this photo in Photos. Then come back here.")
        }

        /// The app has looked at the keeper by then, so the delete goes on. What is left to the app is to say so.
        @Test(.enabled(if: TestRun.deleter != nil, gateIsClosed))
        func aKeeperDeletedWhileIOSAsksIsReported() async throws {
            let photos = try Fixtures.plainPhotos()
            guard photos.count > 1 else { try Test.cancel("This needs two plain photos.") }
            let (keeper, other) = (photos[0], photos[1])
            let engine = try await ReviewEngine.onThisDevice(deleter: TestRun.deleter)
            // No level is open, so nothing else puts two photos in a group.
            let group = PhotoGroup(
                kind: .lookAlike(.standard), members: [keeper.id, other.id], ranking: [keeper.id, other.id],
                lostOn: [other.id: .captureTime])
            await engine.queue.update(groups: [group])
            try await engine.queue.queueOthers(in: group.id)
            let list = try await engine.reviewQueue()
            try await Person.does(
                """
                iOS asks next whether to delete another photo. Do not answer yet. Go to Photos, delete the photo you \
                see here, come back and tap Delete.
                """, to: keeper)
            guard case .answered(let summary, failure: _) = await engine.queue.confirm(list.id) else {
                Issue.record("Nothing was sent.")
                return
            }
            if summary.outcome == .refused {
                try Test.cancel("iOS took its question back. Delete the keeper on another device with this account.")
            }
            #expect(summary.removed == 1)
            #expect(summary.missingSupports == 1)
            #expect(await engine.queue.missingSupports().isEmpty, "It is reported once.")
            Attachment.record(
                TestRun.report(
                    "A keeper deleted while iOS asked",
                    ["gone: \(summary.removed), keepers reported as missing: \(summary.missingSupports)"]),
                named: "keeper.txt")
        }

        /// Has the photo of an open final review changed, and confirms it then. A deleter that never asks iOS stands in
        /// for the app's own, so this needs no open gate, and a fault costs no photo.
        private func nothingIsSent(after step: String) async throws {
            let photo = try Fixtures.plainPhotos()[0]
            let deleter = NotingDeleter()
            let engine = try await ReviewEngine.onThisDevice(deleter: deleter)
            try await engine.queue.delete(photo.id, from: .months)
            let list = try await engine.reviewQueue()
            try await Person.does(step, to: photo)
            let answer = await engine.queue.confirm(list.id)
            #expect(!deleter.wasAsked.withLock { $0 }, "The list was sent.")
            #expect(engine.queue.updates.value.active.isEmpty)
            Attachment.record(
                TestRun.report("Changed after the final review", [step, "\(answer)"]), named: "not-sent.txt")
        }
    }
}

private final class NotingDeleter: PhotoDeleter {
    let wasAsked = Mutex(false)

    func delete(_ items: [ItemID]) async -> DeleteAnswer {
        wasAsked.withLock { $0 = true }
        return .refused
    }
}
