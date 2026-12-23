import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What a job that was cut short comes to: the rows of the recovery table, by the entry the journal was left with.
/// `CopyInterruptions` strikes at every other point and holds the outcome to the contract.
@Suite struct CopyRecovery {
    let bench = EngineBench()

    // MARK: Nothing was saved

    /// No identifier yet, or an identifier and no such item: the save never committed.
    @Test(arguments: ["write", "digest of the file", "save", "commit"], [CopyKind.video1080, .still])
    func aJobKilledBeforeTheSaveIsInterruptedAndCanRunAgain(call: String, kind: CopyKind) async throws {
        try await kill(before: call, kind)
        #expect(bench.library.entries.count == 1)
        #expect(bench.copyStorage.names("copy-1") == (call == "commit"))

        let engine = try await bench.launch()
        let entry = try #require(try engine.copyList(bench).first)
        #expect(entry.status == .ended(.interrupted))
        #expect(entry.copy == nil)
        #expect(engine.queue.updates.value.locks.copying == nil)
        #expect(engine.status.value.app.notices.isEmpty)

        #expect(try await engine.copies.make(kind, of: "original").check == .passed)
        await engine.deliver(bench.library)
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.replacement)])
    }

    @Test(arguments: ["save", "commit"])
    func aJobThatCameToNothingCanBeDismissed(call: String) async throws {
        try await kill(before: call)
        let engine = try await bench.launch()
        await engine.copies.dismiss(try #require(engine.copies.records.first).id)
        #expect(try engine.copyList(bench).isEmpty)
        #expect(!bench.copyStorage.names("original"))
    }

    /// Until the job is settled its original stays locked, so a relaunch leaves no gap.
    @Test func theOriginalIsLockedUntilTheJobIsSettled() async throws {
        try await kill(before: "saved")
        let queue = try await DeleteQueue(
            library: bench.library, deleter: bench.library, store: bench.store, journal: bench.attempts,
            copies: CopyJournal(bench.copyStorage), gates: .open)
        await #expect(throws: DecisionRefusal.locked([.copyJob])) { try await queue.delete("original", from: .videos) }
    }

    // MARK: The item is there

    enum Meanwhile: CaseIterable {
        case nothing, copyTrimmed, copyEdited, copyFavorited, originalEdited, originalReverted
        case copyRemoved, originalRemoved
        /// iOS has moved the copy's file to iCloud, so nobody can say what it holds. An edit shows all the same.
        case copyInCloud, editedCopyInCloud

        func happen(_ library: FakeLibrary) {
            switch self {
            case .nothing: break
            case .copyTrimmed: library.replaceContent(Data("trimmed".utf8), of: "copy-1")
            case .copyEdited: library.edit("copy-1")
            case .copyFavorited: library.setFavorite(true, "copy-1")
            case .originalEdited: library.edit("original")
            case .originalReverted:
                library.edit("original")
                library.revert("original")
            case .copyRemoved: library.remove(["copy-1"])
            case .originalRemoved: library.remove(["original"])
            case .copyInCloud: library.setOnDevice(false, "copy-1")
            case .editedCopyInCloud:
                library.edit("copy-1")
                library.setOnDevice(false, "copy-1")
            }
        }

        var status: CopyListEntry.Status {
            switch self {
            case .nothing: .pair(.replacement)
            case .copyTrimmed, .copyEdited, .copyFavorited, .originalEdited, .originalReverted, .editedCopyInCloud:
                .pair(.failed)
            case .copyRemoved: .ended(.interrupted)
            case .originalRemoved: .onlyVersion
            case .copyInCloud: .pair(.notChecked)
            }
        }
    }

    /// The item is there and was not checked, so it is checked now, with whatever happened to it meanwhile.
    @Test(arguments: Meanwhile.allCases, ["saved", "digest"])
    func aSavedCopyIsCheckedAtTheNextLaunch(meanwhile: Meanwhile, call: String) async throws {
        try await kill(before: call)
        #expect(bench.library.keeps("copy-1"))
        meanwhile.happen(bench.library)
        let left = bench.library.identifiers()

        let engine = try await bench.launch()
        #expect(try engine.copyList(bench).map(\.status) == [meanwhile.status])
        #expect(bench.library.identifiers() == left)
        #expect(engine.queue.updates.value.locks.copying == nil)
        #expect(engine.queue.updates.value.decisions.isEmpty)
    }

    // MARK: Below full access

    /// Albums are hidden, so nothing can pass. The user hears that a copy may have been saved, and with full
    /// access back the copy is there, unchecked.
    @Test(arguments: [PhotosAccess.limited, .declined])
    func aSavedCopyIsNotCheckableBelowFullAccess(access: PhotosAccess) async throws {
        try await kill(before: "saved")
        bench.library.setAccess(access)
        var engine = try await bench.launch()
        #expect(engine.status.value.app.notices == [.copyMayBeSaved])
        #expect(engine.queue.updates.value.locks.copying == nil)
        #expect(!bench.copyStorage.names("copy-1"))

        bench.library.setAccess(.full)
        engine = try await bench.launch()
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.notChecked)])
        #expect(engine.status.value.app.notices == [.copyMayBeSaved])
    }

    /// What it lost can show without the albums. Only the record ties a copy without its date to its original, so that
    /// has to stay.
    @Test func aSavedCopyWithoutItsDateStaysAPairAtLimitedAccess() async throws {
        bench.library.onSave(SaveBehavior(alter: { $0.item.capturedAt = nil }))
        try await kill(before: "saved")
        bench.library.setAccess(.limited)
        let engine = try await bench.launch()
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.failed)])
        try await engine.queue.delete("original", from: .videos)
        #expect(try await engine.queue.delete("copy-1", from: .videos).released == ["original"])
    }

    /// The identifier is written before a save commits, so without one nothing can have been saved.
    @Test func aJobWithoutAnIdentifierSavedNothingAtAnyAccess() async throws {
        try await kill(before: "save")
        bench.library.setAccess(.limited)
        let engine = try await bench.launch()
        #expect(engine.status.value.app.notices.isEmpty)
        #expect(try engine.copyList(bench).map(\.status) == [.ended(.interrupted)])
    }

    /// Access is cut while Photos is still working on the save, and only after the app has settled the job does
    /// the item appear.
    @Test(arguments: [PhotosAccess.limited, .declined])
    func aSaveThatCommitsAfterTheCutLeavesACopyTheUserIsToldOf(access: PhotosAccess) async throws {
        let outside = Outside(bench)
        let engine = try await launch(outside)
        bench.library.onSave(SaveBehavior(alter: { $0.isHidden = true }))
        outside.before(.named("saved")) { [bench] in
            bench.library.setAccess(access)
        } then: { [bench] in
            await engine.deliver(bench.library)
            bench.library.setHidden(false, "copy-1")
        }
        _ = try? await engine.copies.make(.video1080, of: "original")
        #expect(outside.interrupted != nil)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices == [.copyMayBeSaved])
        #expect(engine.queue.updates.value.locks.copying == nil)

        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.notChecked)])
        #expect(bench.library.keeps("original", "copy-1"))
        #expect(engine.queue.updates.value.decisions.isEmpty)
    }

    /// Access is cut while the saved copy is read, and the read ends after the app has settled the job. The user hears
    /// of that copy once.
    @Test func aCopyCutOffFromItsCheckIsReportedOnce() async throws {
        let outside = Outside(bench)
        let engine = try await launch(outside)
        outside.before(.named("digest")) { [bench] in
            bench.library.setAccess(.limited)
        } then: { [bench] in
            await engine.deliver(bench.library)
            #expect(engine.status.value.app.notices == [.copyMayBeSaved])
            await engine.dismiss(.copyMayBeSaved)
        }
        _ = try await engine.copies.make(.video1080, of: "original")
        #expect(outside.interrupted != nil)

        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.notChecked)])
        // The next cut finds nothing unfinished.
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty)
    }

    /// The copy was out of view when its job was settled, which looks the same as a save that never committed. Back in
    /// view it is listed as the copy it is, and nothing says any longer that none was saved.
    @Test func aCopyThatComesBackIsListedOnce() async throws {
        try await kill(before: "saved")
        bench.library.setHidden(true, "copy-1")
        let engine = try await bench.launch()
        #expect(try engine.copyList(bench).map(\.status) == [.ended(.interrupted)])

        bench.library.setHidden(false, "copy-1")
        await engine.deliver(bench.library)
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.notChecked)])

        // Its job came to something, so its record outlasts a Dismiss that comes too late, and the next job.
        await engine.copies.dismiss(try #require(engine.copies.records.first).id)
        #expect(try await engine.copies.make(.video1080, of: "original").check == .passed)
        #expect(Set(engine.copies.records.map(\.copy)) == ["copy-1", "copy-2"])
    }

    // MARK: Cancelled

    /// A job can be cancelled until it is saved. After that there is a copy, and it is checked like any other.
    @Test(arguments: [
        ("facts of an item", false), ("write", false), ("digest of the file", false), ("save", true), ("saved", true),
        ("digest", true),
    ])
    func aCancelledJobSavesNothingUnlessItWasTooLate(call: String, isSaved: Bool) async throws {
        let outside = Outside(bench)
        let engine = try await launch(outside)
        let gate = AsyncStream.makeStream(of: Void.self)
        let job = Task {
            _ = await gate.stream.first { true }
            return try await engine.copies.make(.video1080, of: "original")
        }
        outside.before(.named(call)) { job.cancel() }
        gate.continuation.yield()
        let record = try await job.value
        #expect(record.end == (isSaved ? nil : .cancelled))
        #expect(record.check == (isSaved ? .passed : nil))
        #expect(bench.library.entries.count == (isSaved ? 2 : 1))
        #expect(!FileManager.default.fileExists(atPath: bench.workspace.path()))
        #expect(engine.queue.updates.value.locks.copying == nil)
    }

    // MARK: Steps

    private func launch(_ outside: Outside) async throws -> ReviewEngine {
        if bench.library["original"] == nil { bench.library.add(.video("original"), content: .file) }
        bench.library.holdNotices()
        return try await outside.launch()
    }

    /// Runs a job whose app is killed just before this call.
    private func kill(before call: String, _ kind: CopyKind = .video1080) async throws {
        if kind == .still { bench.library.add(.live("original"), content: .file) }
        let outside = Outside(bench)
        let engine = try await launch(outside)
        outside.before(.named(call)) { outside.kill() }
        _ = try? await engine.copies.make(kind, of: "original")
        try #require(outside.interrupted == call)
        // Nobody is there to hear of what has happened so far.
        _ = bench.library.takeNotices()
    }
}
