import Foundation
import LookTwiceCore
import Testing

@testable import LookTwice

/// What the app says about decisions, requests and what came of them. Each sentence has to be true whenever it can be
/// read.
@Suite struct QueueWordsTests {
    private func words(_ line: LocalizedStringResource) -> String { String(localized: line) }

    // MARK: What came of a request

    /// A request for `removed + present + notCheckable` items, and the sentences the result has to show about it.
    struct Case {
        var outcome = AttemptSummary.Outcome.removed
        var removed = 0, present = 0, notCheckable = 0
        var failure: DeleteFailure?
        /// How many items of the list are in the queue afterwards.
        var queued = 0
        let title: String
        let lines: [String]

        func result() throws -> BatchResult {
            // Core makes a summary only from a request, and reads one back only from its journal.
            let stored = """
                {"id": "\(UUID().uuidString)", "startedAt": 0, "closedAt": 1, "outcome": "\(outcome.rawValue)", \
                "removed": \(removed), "present": \(present), "notCheckable": \(notCheckable), "missingSupports": 0}
                """
            let summary = try JSONDecoder().decode(AttemptSummary.self, from: Data(stored.utf8))
            return BatchResult(
                summary: summary, failure: failure, noun: .photos, isSample: false, queued: queued)
        }
    }

    nonisolated private static let unchecked = """
        %lld items could not be checked. They may be deleted, hidden or out of this app’s reach. Look in Photos, under \
        Recently Deleted and Hidden.
        """

    /// A sentence is known by its key, which is the same whatever number is in it.
    @Test(arguments: [
        Case(removed: 3, title: "Removed %lld photos from your library", lines: []),
        Case(
            removed: 1, present: 2, queued: 2, title: "Removed %lld photos from your library",
            lines: ["%lld others on the list are still in the library, and in the queue."]),
        Case(
            outcome: .refused, present: 3, queued: 3, title: "Nothing was deleted",
            lines: ["Everything on the list is still in the library, and in the queue."]),
        // Another keeper or another level took a decision away while Photos was asked.
        Case(
            outcome: .refused, present: 3, queued: 2, title: "Nothing was deleted",
            lines: ["Everything on the list is still in the library."]),
        Case(
            removed: 1, present: 2, queued: 1, title: "Removed %lld photos from your library",
            lines: ["%lld others on the list are still in the library."]),
        // One was hidden or deleted elsewhere meanwhile. Then the app cannot say that nothing was deleted.
        Case(
            outcome: .refused, present: 2, notCheckable: 2, queued: 2, title: "Not everything could be checked",
            lines: [unchecked, "%lld others on the list are still in the library, and in the queue."]),
        Case(
            outcome: .failed, present: 2, failure: .notDeletable(["a", "b"]), queued: 2,
            title: "This list could not be sent",
            lines: [
                "Everything on the list is still in the library, and in the queue.",
                "The list holds %lld items that this app can’t delete, so nothing was sent.",
            ]),
        Case(
            outcome: .failed, notCheckable: 3, failure: .noAccess, title: "This list could not be sent",
            lines: [
                """
                This app has no access to your photos any more, so nothing was sent. You can allow access again in the \
                Settings app.
                """
            ]),
        Case(
            outcome: .failed, present: 3, failure: .error(about: ["a", "b"]), queued: 3,
            title: "Photos could not do this",
            lines: [
                "Everything on the list is still in the library, and in the queue.",
                "Photos answered with an error about %lld items on the list.",
            ]),
        Case(
            outcome: .failed, present: 3, failure: .error(about: []), queued: 3, title: "Photos could not do this",
            lines: [
                "Everything on the list is still in the library, and in the queue.",
                "Photos answered with an error. It may work when you try again.",
            ]),
    ])
    func aResultSaysWhatBecameOfTheListAndNoMore(_ example: Case) throws {
        let result = try example.result()
        #expect(result.title.key == example.title)
        #expect(result.lines.map(\.key) == example.lines)
    }

    /// So that the user can go on without them.
    @Test func theItemsAFailureNamesAreShown() throws {
        for failure in [DeleteFailure.notDeletable(["a"]), .error(about: ["a"])] {
            let example = Case(outcome: .failed, present: 2, failure: failure, title: "", lines: [])
            #expect(try example.result().named == ["a"])
        }
    }

    @Test(arguments: [ItemNoun.photos, .videos, .items]) func theTourSaysNothingWasRemovedFromTheUsersLibrary(noun: ItemNoun) {
        #expect(words(noun.removed(3, inTheTour: false)).hasSuffix(" from your library"))
        #expect(!words(noun.removed(3, inTheTour: true)).contains("your library"))
    }

    @Test func theTourSaysWhatKindOfSamplesItRemoved() {
        #expect(words(ItemNoun.photos.samples(1)).hasPrefix("This was a sample photo."))
        #expect(words(ItemNoun.photos.samples(2)).hasPrefix("These were sample photos."))
        #expect(words(ItemNoun.videos.samples(1)).hasPrefix("This was a sample video."))
        #expect(words(ItemNoun.videos.samples(2)).hasPrefix("These were sample videos."))
        #expect(words(ItemNoun.items.samples(2)).hasPrefix("These were sample items."))
    }

    // MARK: Why an item was held back

    /// A reason stays with a decision when its cause is gone again: the favorite mark was taken off, the keeper came
    /// back into view. So it says what happened, and not how things are.
    @Test(arguments: StaleReason.allCases)
    func aReasonForAnotherLookIsToldAsThePast(_ reason: StaleReason) {
        let present = ["is", "are", "has", "have", "can’t", "now", "more"]
        #expect(Set(words(reason.line).split { " .,".contains($0) }.map(String.init)).isDisjoint(with: present))
    }

    /// The list stays on screen, and the lock can be gone meanwhile.
    @Test func aLockIsNamedOnlyWhileItIsThere() {
        let held = HoldReason.locked([.copyJob])
        #expect(held.line(now: [.copyJob]).key == Lock.copyJob.line.key)
        #expect(held.line(now: []).key == "It was locked when you opened this list.")
        // Another lock came later. It is not why this list left the item out.
        #expect(held.line(now: [.unresolvedAttempt]).key == "It was locked when you opened this list.")
    }

    // MARK: Afterwards

    /// The batch may have ended without an answer. All the app knows then is that its items can't be found.
    @Test(arguments: [1, 2])
    func aMissingKeeperIsNoProofThatItsBatchWasDeleted(gone: Int) throws {
        let line = words(Notice.keptItemMissing(batch: UUID(), sentAt: .now, count: gone, missing: 1).line)
        let batch = line[try #require(line.range(of: "The batch of")).lowerBound...]
        #expect(batch.contains(gone == 1 ? "One item of that batch could not" : "2 items of that batch could not"))
        // The name of the album is all that is left of the word.
        #expect(!batch.replacing("Recently Deleted", with: "").contains("deleted"))
        #expect(!batch.contains("removed"))
    }
}
