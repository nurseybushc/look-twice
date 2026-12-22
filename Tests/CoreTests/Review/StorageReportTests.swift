import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct StorageReportTests {
    var library = ReviewLibrary()
    private var report: StorageReport { StorageReport(rows: library.rows, queue: library.queue) }

    @Test mutating func aSumWithOneEstimateInItIsNeverExact() {
        library.add("a", size: .known(100))
        library.add("b", size: ItemSize(bytes: 20, source: .measured))
        #expect(report.library.size == ItemSize(bytes: 120, source: .measured))
        #expect(!report.library.hasEstimates)

        library.add("c", size: ItemSize(bytes: 3, source: .tracks))
        #expect(report.library.size == .estimated(123))
        #expect((report.library.knownBytes, report.library.estimatedBytes) == (120, 3))

        // An estimate of nothing is still not a known size.
        library.add("video", size: .estimated(0)) { $0.media = .video }
        #expect(report.categories[.videos]?.size.isEstimate == true)
        #expect(report.categories[.videos]?.hasEstimates == true)
    }

    @Test mutating func theQueueCountsOnlyWhatCouldBeSent() {
        library.queue.locks.allowsRAW = false
        library.queue.locks.unresolved = ["sent"]
        library.queue.locks.otherHalves = ["other half"]
        let sizes: [(ItemID, Int64)] = [
            ("sendable", 1), ("second", 2), ("stale", 10), ("raw", 100), ("sent", 1_000), ("other half", 10_000),
            ("kept", 100_000),
        ]
        for (id, bytes) in sizes { library.add(id, size: .known(bytes)) }
        library.rows["raw"]!.state.isRAW = true
        for id in ["sendable", "second", "raw", "sent", "other half"] as [ItemID] { library.decide(id) }
        library.decide("stale", stale: .edited)
        #expect(report.queued.count == 2)
        #expect(report.queued.size == .known(3))
    }

    @Test func emptyLibrariesHaveEveryCategory() {
        #expect(Set(report.categories.keys) == Set(ItemCategory.allCases))
        #expect(report.library.count == 0)
        #expect(report.library.size == .known(0))
    }

    @Test func randomLibrariesMatchANaiveRecount() {
        var random = ReviewLibrary.Random(seed: 2)
        for _ in 0..<300 {
            let library = ReviewLibrary.random(&random)
            let rows = Array(library.rows.values)
            let report = StorageReport(rows: library.rows, queue: library.queue)

            func check(_ total: SizeTotal?, _ expected: [AssetRow], _ name: Comment) {
                let known = expected.filter { $0.size.source == .exact || $0.size.source == .measured }
                #expect(total?.count == expected.count, name)
                #expect(total?.knownBytes == known.reduce(0) { $0 + $1.size.bytes }, name)
                #expect(total?.size.bytes == expected.reduce(0) { $0 + $1.size.bytes }, name)
                #expect(total?.hasEstimates == (known.count < expected.count), name)
                #expect(total?.size.isEstimate == (known.count < expected.count), name)
            }
            check(report.library, rows, "library")
            check(report.categories[.videos], rows.filter { $0.media == .video && $0.traits.isEmpty }, "videos")
            check(report.categories[.screenRecordings], rows.filter { $0.traits == .screenRecording }, "recordings")
            check(report.categories[.screenshots], rows.filter { $0.traits == .screenshot }, "screenshots")
            check(report.categories[.livePhotos], rows.filter { $0.traits.contains(.live) }, "live")
            check(report.categories[.photos], rows.filter { $0.media == .photo && $0.traits.isEmpty }, "photos")
            // Every item is in one category and no more.
            #expect(report.categories.values.reduce(0) { $0 + $1.count } == rows.count)
            #expect(report.categories.values.reduce(0) { $0 + $1.size.bytes } == report.library.size.bytes)

            check(
                report.queued,
                rows.filter { row in
                    guard let decision = library.queue.decisions[row.id], decision.stale == nil else { return false }
                    return !library.isLocked(row)
                }, "queued")

            let coverage = report.coverage
            #expect(coverage.compared == rows.count { $0.analysis == .analyzed })
            #expect(coverage.waiting == rows.count { $0.analysis == .pending })
            #expect(coverage.notApplicable == rows.count { $0.media == .video })
            for reason in AnalysisSkip.allCases {
                #expect(coverage.skipped[reason] ?? 0 == rows.count { $0.analysis == .skipped(reason) })
            }
            #expect(coverage.compared + coverage.waiting + coverage.allSkipped + coverage.notApplicable == rows.count)
        }
    }

    /// The report has to agree with what the final review then does with the same decisions.
    @Test func whatTheReportSaysIsWhatTheReviewOpensWith() async throws {
        let stage = try await ReviewStage(.video("a"), .video("b"), .video("c"))
        for id in ["a", "b", "c"] as [ItemID] { try await stage.engine.queue.delete(id, from: .videos) }
        stage.library.edit("c")
        await stage.deliver()
        let report = StorageReport(rows: stage.rows, queue: stage.queue)
        let list = try await stage.open("a", "b", "c")
        #expect(list.items == ["a", "b"])
        // The size of a video's tracks, which is still an estimate.
        #expect(report.queued.count == 2)
        #expect(report.queued.size == .estimated(1800))
    }
}
