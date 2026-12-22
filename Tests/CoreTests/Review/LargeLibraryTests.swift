import Bench
import Foundation
import LookTwiceCore
import Testing

@Suite struct LargeLibraryTests {
    /// Everything here is worked out again after each change to the library. A second look at every item for each
    /// item would take many minutes.
    @Test(.timeLimit(.minutes(1))) func fiftyThousandItemsTakeOnePass() {
        var random = ReviewLibrary.Random(seed: 5)
        var library = ReviewLibrary()
        for number in 0..<50_000 {
            let date = Date(timeIntervalSince1970: Double.random(in: 1.2e9...1.8e9, using: &random))
            library.add(ItemID("\(number)"), at: date, size: .estimated(Int64.random(in: 0...9999, using: &random))) {
                if number % 4 == 0 { $0.media = .video }
            }
            if number % 5 == 0 { library.decide(ItemID("\(number)")) }
        }
        let queued = Array(library.queue.decisions.keys)
        let report = StorageReport(rows: library.rows, queue: library.queue)
        let review = MonthReview(
            rows: library.rows, queue: library.queue, progress: library.progress, calendar: library.calendar)
        let gaps = MemoryGaps(removing: queued, rows: library.rows, calendar: library.calendar)
        #expect(report.library.count == 50_000)
        #expect(TriageList.all(rows: library.rows, gates: .open).first?.items.count == 12_500)
        #expect(review.months.reduce(0) { $0 + $1.left.count + $1.reviewed } == 50_000)
        #expect(gaps.entries.allSatisfy { $0.items.allSatisfy { library.queue.decisions[$0] != nil } })
    }
}
