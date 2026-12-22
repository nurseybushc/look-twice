import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import LookTwiceStore
import Synchronization
import Testing
import UIKit

@testable import LookTwice

extension OnADevice {
    /// A scan of 50,000 items that is cut short in the middle, and then goes on. iOS must never have to warn the app
    /// that memory is short.
    ///
    /// These are two runs of the app. The first test ends by killing it, as if its user had swiped it away, and Xcode
    /// reports a crash. The second picks up what the first one left on disk.
    @Suite struct LargeLibrary {
        private static let folder = URL.documentsDirectory.appending(component: "large library")
        private static let notes = folder.appending(component: "notes.txt")
        private static let warnings = Mutex(0)

        @Test func aScan1IsCutShortInTheMiddle() async throws {
            let count = Fixtures.photos.identifiers().count
            guard count >= 50_000 else { try Test.cancel("This takes 50,000 items, and here are \(count).") }
            try? FileManager.default.removeItem(at: Self.folder)
            let (engine, _) = try await makeEngine()
            let clock = ContinuousClock()
            let start = clock.now
            await engine.start()
            let read = start.duration(to: clock.now)
            for await state in engine.index.state.values() {
                let photos = Photos(state)
                guard photos.done > photos.all / 2 else { continue }
                let notes = """
                    \(count) items read in \(read.formatted())
                    cut short after \(start.duration(to: clock.now).formatted()), \
                    with \(photos.done) of \(photos.all) photos done
                    most memory until then: \(peakMemory()) MB, \(warned())
                    """
                try notes.write(to: Self.notes, atomically: true, encoding: .utf8)
                TestRun.die()
            }
        }

        @Test func aScan2GoesOnFromThere() async throws {
            guard let notes = try? String(contentsOf: Self.notes, encoding: .utf8) else {
                try Test.cancel("Run aScan1IsCutShortInTheMiddle first.")
            }
            let (engine, analyzer) = try await makeEngine()
            let kept = Photos(engine.index.state.value).done
            #expect(kept > 0, "Nothing was left on disk.")
            let duration = await ContinuousClock().measure {
                await engine.start()
                await engine.finishWork()
            }
            let photos = Photos(engine.index.state.value)
            #expect(engine.index.state.value.rows.count == Fixtures.photos.identifiers().count)
            #expect(photos.done == photos.all)
            let looks = analyzer.looks.withLock { $0 }
            #expect(looks < photos.all, "It started over.")
            let rows = Array(engine.index.state.value.rows.values)
            let store = try SwiftDataStore(file: Self.folder.appending(component: "again"))
            let storing = try ContinuousClock().measure {
                for start in stride(from: 0, to: rows.count, by: 500) {
                    try store.save(rows: Array(rows[start..<min(start + 500, rows.count)]))
                }
            }
            #expect(notes.contains("memory warnings: 0") && warned() == "memory warnings: 0")
            Attachment.record(
                TestRun.report(
                    "A scan of a large library",
                    [
                        notes, "kept on disk: \(kept) photos", "went on for \(duration.formatted()) to the end",
                        "looked at \(looks) photos in that time", "most memory: \(peakMemory()) MB, \(warned())",
                        "storing every item once more, 500 at a time: \(storing.formatted())",
                    ]),
                named: "scan.txt")
            try FileManager.default.removeItem(at: Self.folder)
        }

        /// How far the scan has come. Photos the app never compares are not in here.
        private struct Photos {
            var done = 0
            var all = 0

            init(_ state: IndexState) {
                for row in state.rows.values where ![.notNeeded, .skipped(.excludedType)].contains(row.analysis) {
                    all += 1
                    if row.analysis != .pending { done += 1 }
                }
            }
        }

        /// The app's engine with its store on disk. No level has passed its test, so the one in here has a threshold
        /// that nothing is under. The scan does all of its work and finds no group.
        private func makeEngine() async throws -> (ReviewEngine, CountingAnalyzer) {
            await MainActor.run { UIApplication.shared.isIdleTimerDisabled = true }
            // It stays for as long as the app runs, which is one test.
            _ = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
            ) { _ in Self.warnings.withLock { $0 += 1 } }
            let folder = try DataFolder(in: Self.folder), analyzer = CountingAnalyzer()
            var gates = Gates()
            gates.levels = [.standard: 0]
            gates.utilityList = true
            let engine = try await ReviewEngine(
                ReviewEngine.Parts(
                    library: PhotoKitLibrary(), deleter: nil, saver: PhotoKitCopySaver(), exporter: MediaExporter(),
                    files: PhotoKitFiles(), analyzer: analyzer, store: SwiftDataStore(file: folder.store),
                    attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(), gates: gates,
                    workspace: .temporaryDirectory.appending(component: UUID().uuidString)))
            return (engine, analyzer)
        }

        private func warned() -> String { "memory warnings: \(Self.warnings.withLock { $0 })" }

        /// The number iOS goes by when it ends an app that takes too much.
        private func peakMemory() -> Int64 {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
            let answer = withUnsafeMutablePointer(to: &info) { info in
                info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return answer == KERN_SUCCESS ? info.ledger_phys_footprint_peak / 1_000_000 : 0
        }
    }
}

private final class CountingAnalyzer: ImageAnalyzer {
    let looks = Mutex(0)
    private let vision = VisionAnalyzer()

    var featurePrintRevision: Int { vision.featurePrintRevision }

    func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        looks.withLock { $0 += 1 }
        return try await vision.featurePrint(of: item)
    }

    func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores { try await vision.scores(of: item) }
}
