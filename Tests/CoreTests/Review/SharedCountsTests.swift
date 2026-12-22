import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct SharedCountsTests {
    private func counts(_ library: ReviewLibrary) -> SharedCounts {
        SharedCounts(
            queue: library.queue,
            months: MonthReview(
                rows: library.rows, queue: library.queue, progress: library.progress, calendar: library.calendar),
            report: StorageReport(rows: library.rows, queue: library.queue))
    }

    /// The widget's container must never hold anything that names a photo.
    @Test func whatIsSharedHoldsThreeNumbersAndNothingElse() throws {
        var library = ReviewLibrary()
        library.add("photo", at: library.calendar.time(2026, 3, 1))
        library.decide("photo")
        let data = try JSONEncoder().encode(counts(library))
        let values = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Int])
        #expect(values == ["queued": 1, "monthsLeft": 0, "skipped": 0])
        #expect(try JSONDecoder().decode(SharedCounts.self, from: data) == counts(library))
    }

    @Test func everyItemWithADecisionIsInTheQueueAndEverySkippedPhotoCounts() {
        var library = ReviewLibrary()
        library.queue.locks.unresolved = ["sent"]
        for (month, id) in (["queued", "stale", "sent", "left"] as [ItemID]).enumerated() {
            library.add(id, at: library.calendar.time(2026, 1 + month, 1))
        }
        library.decide("queued")
        library.decide("stale", stale: .edited)
        library.decide("sent")
        library.rows["left"]!.analysis = .skipped(.noLocalPreview)
        library.rows["sent"]!.analysis = .skipped(.failed)
        let counts = counts(library)
        #expect(counts.queued == 3)
        // The stale one is to be looked at again.
        #expect(counts.monthsLeft == 2)
        #expect(counts.skipped == 2)
    }

    @Test func nothingIsLeftOnceAccessIsLost() async throws {
        let stage = try await ReviewStage(.photo("a"), .photo("b", at: 100))
        try await stage.engine.queue.delete("a", from: .months)
        func counts() -> SharedCounts {
            SharedCounts(
                queue: stage.queue,
                months: MonthReview(
                    rows: stage.rows, queue: stage.queue, progress: stage.engine.status.value.app.months,
                    calendar: .inZone("GMT")),
                report: StorageReport(rows: stage.rows, queue: stage.queue))
        }
        #expect((counts().queued, counts().monthsLeft) == (1, 1))
        stage.library.setAccess(.declined)
        await stage.deliver()
        #expect(counts() == SharedCounts())
    }
}
