import Foundation
import LookTwiceCore
import Testing

@testable import LookTwice

/// What the app says about decisions, requests and what came of them. Each sentence has to be true whenever it can be
/// read.
@Suite struct QueueWordsTests {
    private func words(_ line: LocalizedStringResource) -> String { String(localized: line) }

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
