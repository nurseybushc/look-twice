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

/// What the widget and Shortcuts are handed. Each test has defaults of its own, in a file and not in an App Group.
@Suite final class CountsContainerTests {
    private let name = FileManager.default.temporaryDirectory.appending(component: "counts-\(UUID().uuidString)").path
    private let defaults: UserDefaults
    private let container: CountsContainer
    private var content: [String: Any] { defaults.persistentDomain(forName: name) ?? [:] }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: name))
        container = CountsContainer(defaults)
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }

    private func share(_ queued: Int, _ monthsLeft: Int, _ skipped: Int) {
        var counts = SharedCounts()
        (counts.queued, counts.monthsLeft, counts.skipped) = (queued, monthsLeft, skipped)
        container.counts = counts
    }

    @Test func itHoldsTheCountsAndNothingElse() throws {
        share(3, 12, 1204)
        #expect(content.keys.sorted() == ["counts"])
        let numbers = try JSONSerialization.jsonObject(with: #require(content["counts"] as? Data)) as? [String: Int]
        #expect(numbers == ["queued": 3, "monthsLeft": 12, "skipped": 1204])
    }

    /// The widget and Shortcuts run in processes of their own, and open the same defaults there.
    @Test func whoeverOpensItNextFindsWhatWasShared() throws {
        share(3, 12, 1204)
        let other = CountsContainer(try #require(UserDefaults(suiteName: name)))
        #expect(other.counts == container.counts)
        #expect(other.counts?.monthsLeft == 12)
        share(3, 11, 1204)
        #expect(other.counts?.monthsLeft == 11)
    }

    @Test func nothingSharedIsNotThreeZeros() {
        #expect(container.counts == nil)
        container.counts = SharedCounts()
        #expect(container.counts == SharedCounts())
        #expect(container.counts != nil)
    }

    @Test func clearingLeavesNothingBehind() {
        share(3, 12, 1204)
        container.counts = nil
        #expect(container.counts == nil)
        #expect(content.isEmpty)
    }

    /// As another version of the app may have left it.
    @Test(arguments: [
        "three" as any Sendable, Data("{".utf8), Data(#"{"queued": 3}"#.utf8),
        Data(#"{"queued": 3, "monthsLeft": 1.5, "skipped": 0}"#.utf8), ["queued": 3, "monthsLeft": 0, "skipped": 0],
    ])
    func whatCannotBeReadCountsAsNothing(value: any Sendable) {
        defaults.set(value, forKey: "counts")
        #expect(!content.isEmpty)
        #expect(container.counts == nil)
        share(3, 12, 1204)
        #expect(container.counts?.queued == 3)
    }

    /// The process of these tests is in no App Group, as an app that nobody signed.
    @Test func withoutAnAppGroupThereIsNoContainer() {
        #expect(CountsContainer(of: .main) == nil)
    }
}
