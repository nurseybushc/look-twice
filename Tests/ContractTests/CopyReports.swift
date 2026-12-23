import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What the user hears of a job: how far it is, where it stands on the list, and why it came to nothing.
@Suite struct CopyReports {
    let bench = QueueBench()

    /// The user reads why there is no file, before starting the same download again.
    @Test(arguments: [
        (.notOnDevice, .notDownloaded), (.noSpace, .noSpace), (.logOrRAW, .logOrRAW), (.unreadable, .unreadable),
        (.unavailable, .exportFailed), (.failed("No codec."), .exportFailed),
    ] as [(ItemFileError, CopyFault)])
    func aJobWithoutAFileSaysWhy(error: ItemFileError, fault: CopyFault) async throws {
        bench.library.add(.video("video"), content: .file)
        bench.exporter.onWrite { $0.error = error }
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.make(.video1080, of: "video").end == .failed([fault]))
        #expect(bench.library.entries.count == 1)
    }

    /// Photos may give nothing for an original that is there, as in the test above. This one is gone.
    @Test func anOriginalThatLeavesBeforeItIsReadIsTheOneMissing() async throws {
        let outside = Outside(EngineBench())
        outside.bench.library.add(.video("video"), content: .file)
        outside.bench.library.holdNotices()
        let engine = try await outside.launch()
        outside.before(.named("write")) { outside.bench.library.remove(["video"]) }
        #expect(try await engine.copies.make(.video1080, of: "video").end == .failed([.originalUnavailable]))
    }

    @Test(arguments: [
        (SaveBehavior(isFull: true), .noSpace), (SaveBehavior(error: "Photos is busy."), .saveFailed),
    ] as [(SaveBehavior, CopyFault)])
    func aSaveThatPhotosRefusesSaysWhy(behavior: SaveBehavior, fault: CopyFault) async throws {
        bench.library.add(.video("video"), content: .file)
        bench.library.onSave(behavior)
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.make(.video1080, of: "video").end == .failed([fault]))
        #expect(bench.library.entries.count == 1)
    }

    /// The library decides, and not the answer. A copy that is there was saved, and it is checked like any other.
    @Test(arguments: [SaveAnswer.noSpace, .failed("Photos is busy.")])
    func aCopyThatIsThereWasSavedWhateverPhotosSays(answer: SaveAnswer) async throws {
        let bench = EngineBench()
        bench.library.add(.video("video"), content: .file)
        var parts = bench.parts()
        parts.saver = ContrarySaver(library: bench.library, answer: answer)
        #expect(try await bench.launch(parts).copies.make(.video1080, of: "video").check == .passed)
    }

    /// The download can be the longest part of a job, so it shows before the export begins. A last word about it that
    /// comes late does not bring back a step that is over, or a job.
    @Test func aDownloadShowsWhileItRuns() async throws {
        let bench = EngineBench()
        bench.library.add(.video("video"), content: .file)
        let exporter = HeldExporter(exporter: bench.exporter)
        var parts = bench.parts()
        parts.exporter = exporter
        let copies = try await bench.launch(parts).copies
        let job = Task { try await copies.make(.video1080, of: "video") }
        let report = try #require(await exporter.begins())
        report(.downloading(0.25))
        #expect(copies.progress.value?.step == .downloading(0.25))
        report(.exporting(0.5))
        #expect(copies.progress.value?.step == .exporting(0.5))
        bench.library.onSave(SaveBehavior { _ in
            report(.downloading(1))
            #expect(copies.progress.value?.step == .saving)
        })
        exporter.goOn()
        #expect(try await job.value.check == .passed)
        report(.downloading(1))
        #expect(copies.progress.value == nil)
    }

    /// The step that runs is the one the user sees.
    @Test(
        arguments: [("digest of the file", .checking), ("save", .saving), ("digest", .verifying)]
            as [(String, CopyProgress.Step)])
    func everyStepShowsWhileItRuns(call: String, step: CopyProgress.Step) async throws {
        let outside = Outside(EngineBench())
        outside.bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch()
        outside.before(.named(call)) { #expect(engine.copies.progress.value?.step == step) }
        _ = try await engine.copies.make(.video1080, of: "video")
        #expect(outside.interrupted == call)
    }

    /// Photos has the new item before it is checked, and its name alone would make it a second entry.
    @Test func aCopyIsListedOnceWhileItsJobRuns() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        bench.library.holdNotices()
        let engine = try await outside.launch()
        outside.before(.named("saved")) {} then: {
            await engine.deliver(bench.library)
            #expect(engine.index.state.value.rows["copy-1"] != nil)
            #expect((try? engine.copyList(bench).map(\.status)) == [.running])
        }
        #expect(try await engine.copies.make(.video1080, of: "video").check == .passed)
        #expect(outside.interrupted != nil)
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.replacement)])
    }

    /// The copy is the only version now, and its name still says of what. A job that could be run again would be a
    /// promise, and nothing is left to run it on.
    @Test func aCopyWhoseOriginalLeavesDuringItsCheckIsNoInterruptedJob() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        bench.library.holdNotices()
        let engine = try await outside.launch()
        outside.before(.named("digest")) { bench.library.remove(["video"]) }
        _ = try await engine.copies.make(.video1080, of: "video")
        #expect(outside.interrupted != nil)
        #expect(engine.copies.records.isEmpty)
        #expect(Set(bench.library.entries.keys) == ["copy-1"])
    }
}

/// Saves every copy, and answers that it did not.
private struct ContrarySaver: CopySaver {
    let library: FakeLibrary
    let answer: SaveAnswer

    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        _ = await library.save(copy, willSave: willSave)
        return answer
    }

    func placements(of items: Set<ItemID>) -> [ItemID: Placement] { library.placements(of: items) }
}

/// An exporter that stands still until a test lets it write, with the way to report in the test's hands.
private struct HeldExporter: CopyExporter {
    typealias Report = @Sendable (CopyProgress.Step) -> Void

    let exporter: FakeExporter
    private let report = Broadcast<Report?>(nil)
    private let turns = AsyncStream.makeStream(of: Void.self)

    init(exporter: FakeExporter) { self.exporter = exporter }

    /// - Returns: nil when no export begins.
    func begins() async -> Report? {
        _ = await eventually { report.value != nil }
        return report.value
    }
    func goOn() { turns.continuation.yield() }

    func write(_ kind: CopyKind, of original: ItemID, to file: URL, progress: @escaping Report) async throws {
        report.send(progress)
        _ = await turns.stream.first { true }
        try await exporter.write(kind, of: original, to: file, progress: progress)
    }

    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts { try await exporter.facts(of: item) }
    func facts(ofFile file: URL) async throws -> MediaFacts { try await exporter.facts(ofFile: file) }
    func digest(ofFile file: URL) async throws -> FileDigest { try await exporter.digest(ofFile: file) }
}
