import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// A copy job, with something going wrong just before each single call it makes to Photos, to a file or to the
/// disk. Whatever it was and wherever it struck, the copy contract holds: nothing in the library is touched,
/// every saved copy is on the list once, no copy is offered as a replacement that is not one, and no batch takes a
/// copy together with its original.
@Suite struct CopyInterruptions {
    enum Interruption: CaseIterable {
        /// The app is killed. After the last step the job would have ended well.
        case kill
        /// One write to the copy journal fails, or that one and all after it.
        case oneFailedWrite, fullDisk
        case cancel
        /// The original changes in Photos.
        case edited, hidden, removed, favorited, dated
        /// The copy does, once it is there.
        case copyTouched, copyEdited, copySwapped, copyHidden
        /// Its file is only in iCloud, so nobody can read it, and its date is another one than its original's.
        case copyDatedInICloud
        /// Access is cut. The app hears of it once the job is over, or at once.
        case limitedLate, declinedLate, limited, declined

        var isHeardAtOnce: Bool { self == .limited || self == .declined }

        func strike(_ outside: Outside, _ job: Task<Void, Never>) {
            let library = outside.bench.library
            switch self {
            case .kill: outside.kill()
            case .oneFailedWrite, .fullDisk: outside.bench.copyStorage.fail()
            case .cancel: job.cancel()
            case .edited: library.edit("original")
            case .hidden: library.setHidden(true, "original")
            case .removed: library.remove(["original"])
            case .favorited: library.setFavorite(true, "original")
            case .dated: Change.dated.happen(to: "original", in: library)
            case .copyTouched: library.touch("copy-1")
            case .copyEdited: library.edit("copy-1")
            case .copySwapped: library.replaceContent(Data("another".utf8), of: "copy-1")
            case .copyHidden: library.setHidden(true, "copy-1")
            case .copyDatedInICloud:
                library.setOnDevice(false, "copy-1")
                Change.dated.happen(to: "copy-1", in: library)
            case .limitedLate, .limited: library.setAccess(.limited)
            case .declinedLate, .declined: library.setAccess(.declined)
            }
        }
    }

    @Test(arguments: Interruption.allCases, [CopyKind.video1080, .still])
    func aJobKeepsTheContractWhereverItIsInterrupted(interruption: Interruption, kind: CopyKind) async throws {
        var index = 0
        while try await run(kind, interruption, before: index) { index += 1 }
        // A job makes this many calls at least, so there is something to interrupt.
        #expect(index > 20)
    }

    /// Runs a job, relaunches the app, and gives back full access.
    /// - Returns: false when the job was over before the interruption.
    private func run(_ kind: CopyKind, _ interruption: Interruption, before index: Int) async throws -> Bool {
        let bench = EngineBench(), library = bench.library
        let album = Placement.Album(id: "album", title: "Album", acceptsAdditions: true)
        library.add(
            kind == .still ? .live("original") : .video("original"), content: .file,
            placement: Placement(place: Placement.Place(latitude: 47.4, longitude: 8.5), albums: [album]))
        library.add(.photo("bystander", at: 1))
        library.holdNotices()
        let outside = Outside(bench)
        let engine = try await outside.launch()

        let gate = AsyncStream.makeStream(of: Void.self)
        let job = Task<Void, Never> {
            _ = await gate.stream.first { true }
            _ = try? await engine.copies.make(kind, of: "original")
        }
        outside.startCounting()
        outside.before(.number(index)) {
            interruption.strike(outside, job)
        } then: {
            if interruption.isHeardAtOnce { await engine.deliver(library) }
        }
        if interruption == .oneFailedWrite {
            outside.before(.number(index + 1)) { bench.copyStorage.fail(false) }
        }
        gate.continuation.yield()
        await job.value
        guard let call = outside.interrupted else { return false }
        let place: Comment = "\(kind), \(interruption) before call \(index), \(call)"

        #expect(outside.isJournaledFirst, place)
        if interruption == .kill {
            try FileManager.default.createDirectory(at: bench.workspace, withIntermediateDirectories: true)
            try Data("half".utf8).write(to: bench.workspace.appending(component: "left.mov"))
        } else {
            await engine.deliver(library)
            check(engine, bench, place)
        }
        bench.copyStorage.fail(false)
        check(try await bench.launch(), bench, place)
        #expect(outside.leftEveryItemAlone, place)

        // With full access back, every copy that was saved is on the Copy screen.
        for id in ["original", "copy-1"] as [ItemID] { library.setHidden(false, id) }
        library.setAccess(.full)
        let last = try await bench.launch()
        check(last, bench, place)
        let list = try last.copyList(bench)
        for copy in outside.saved {
            #expect(library.keeps(copy), place)
            #expect(list.count { $0.copy == copy } == 1, place)
        }
        for entry in list where entry.isReplacement { try checkReplacement(entry, bench, place) }
        // The user queues everything there is.
        for id in library.identifiers() { try await last.queue.delete(id, from: .videos, overriding: .all) }
        await last.queue.sendEverything()
        let batch = try #require(library.requests.first, place)
        #expect(Set(["original"] + outside.saved).intersection(batch).count < 2, place)
        return true
    }

    /// What holds after every job, in the app as it runs and after each relaunch.
    private func check(_ engine: ReviewEngine, _ bench: EngineBench, _ place: Comment) {
        #expect(bench.library.requests.isEmpty, place)
        #expect(engine.queue.updates.value.decisions.isEmpty, place)
        #expect((try? bench.store.decisions().isEmpty) == true, place)
        #expect(engine.queue.updates.value.locks.copying == nil, place)
        #expect(!FileManager.default.fileExists(atPath: bench.workspace.path()), place)
    }

    /// Judged from the library alone: the copy is what the job wrote, it is where the original is, and the original
    /// is what it was made from.
    private func checkReplacement(_ entry: CopyListEntry, _ bench: EngineBench, _ place: Comment) throws {
        let id = try #require(entry.copy)
        let copy = try #require(bench.library[id]), original = try #require(bench.library["original"])
        let written = original.item.media == .video ? original.content.prefix(400) : original.content
        #expect(copy.content == written, place)
        #expect(!copy.item.isEdited && !original.item.isEdited, place)
        #expect(copy.placement == original.placement, place)
    }
}
