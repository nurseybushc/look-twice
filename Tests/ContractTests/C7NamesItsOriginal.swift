import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 7: every copy names its original in the library, so the pair can be rebuilt after the store is lost.
@Suite struct C7NamesItsOriginal {
    let bench = QueueBench()

    /// The marker is fixed. A copy made with another one would be a stranger to its original.
    @Test func theMarkerNeverChanges() {
        #expect(CopyName.marker == "looktwice-copy--")
        #expect(CopyName.editedMarker == "looktwice-copy-edited--")
    }

    @Test func aCopyIsSavedUnderTheNameOfItsOriginal() async throws {
        bench.library.add(.video("video", name: "IMG_0042.MOV"), content: .file)
        bench.library.add(.live("live"), content: .file)
        bench.library.add(.video("edited", name: "IMG_0043.mp4"), content: .file)
        bench.library.edit("edited")
        let (_, maker, _) = try await bench.launchWithCopies()
        let jobs: [(CopyKind, ItemID, String)] = [
            (.video1080, "video", "looktwice-copy--IMG_0042.MOV.mov"),
            (.still, "live", "looktwice-copy--live.HEIC.heic"),
            (.video1080, "edited", "looktwice-copy-edited--IMG_0043.mp4.mov"),
        ]
        for (kind, original, name) in jobs {
            let copy = try #require(try await maker.make(kind, of: original, overriding: true).pairedCopy)
            #expect(bench.library[copy]?.item.fileName == name)
            #expect(CopyName(name)?.original == bench.library[original]?.item.fileName)
            #expect(CopyName(name)?.madeFromEdited == (original == "edited"))
        }
    }

    @Test(arguments: [
        "IMG_0042.MOV", "a.b.c.HEIC", "no extension", "ends with a dot.", "Zürich ☀️.mov", "--.heic",
        "longer than either marker.and.with.dots.MOV",
    ])
    func aNameCanBeReadBack(original: String) throws {
        for isEdited in [false, true] {
            let name = try #require(CopyName.make(original: original, isEdited: isEdited, extension: "mov"))
            #expect(CopyName(name)?.original == original)
            #expect(CopyName(name)?.madeFromEdited == isEdited)
        }
        #expect(CopyName(original) == nil)
    }

    /// Without a name to carry, no copy is made: nothing could ever tie it to its original again.
    @Test(arguments: [nil, String(repeating: "a", count: 240) + ".MOV"])
    func anOriginalThatCannotBeNamedIsLeftOut(name: String?) async throws {
        var video = LibraryItem.video("video")
        video.files[0].name = name
        bench.library.add(video, content: .file)
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.offer(for: "video").exclusion == .unnamed)
        await #expect(throws: CopyRefusal.notOffered) { try await maker.make(.video1080, of: "video") }
    }

    /// The original is edited while the job runs, so the copy may show the edit. Later the store is lost and the
    /// edit is taken back. The name still says so, and the copy cannot pass for one of the original.
    @Test(arguments: ["write", "written", "digest of the file"])
    func theNameSaysThatACopyMayShowAnEdit(call: String) async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch()
        bench.library.holdNotices()
        outside.before(.named(call)) { bench.library.edit("video") }
        #expect(try await engine.copies.make(.video1080, of: "video").check == .failed([.originalChanged]))
        #expect(bench.library["copy-1"]?.item.fileName == "looktwice-copy-edited--video.MOV.mov")
        for access in [PhotosAccess.declined, .full] {
            bench.library.setAccess(access)
            await engine.deliver(bench.library)
        }
        bench.library.revert("video")
        await engine.deliver(bench.library)
        await #expect(throws: CheckAgainRefusal.madeFromEdited) { try await engine.copies.checkAgain("copy-1") }
    }

    // MARK: Pairs from names

    /// A copy goes with the item that has the file it names and the same capture date, to the second.
    @Test func aPairIsReadFromTheNameAndTheDate() {
        let copy = LibraryItem.video("copy", at: 100.4, name: "looktwice-copy--clip.MOV.mov")
        func originals(_ items: LibraryItem...) -> Set<ItemID> {
            CopyPairs(namedIn: items + [copy]).originals(of: "copy")
        }
        let original = LibraryItem.video("a", at: 100, name: "clip.MOV")
        #expect(originals(original) == ["a"])
        #expect(originals(.video("a", at: 102, name: "clip.MOV")).isEmpty)
        #expect(originals(.video("a", at: 100, name: "clip2.MOV")).isEmpty)
        #expect(originals(original, .video("b", at: 100.4, name: "clip.MOV")) == ["a", "b"])
        #expect(originals().isEmpty)

        // With no date on one of them they are strangers. With none on either, the name has to do.
        var undated = original, undatedCopy = copy
        (undated.capturedAt, undatedCopy.capturedAt) = (nil, nil)
        #expect(originals(undated).isEmpty)
        #expect(CopyPairs(namedIn: [original, undatedCopy]).isEmpty)
        #expect(CopyPairs(namedIn: [undated, undatedCopy]).originals(of: "copy") == ["a"])
    }

    /// Access is revoked and restored, the store and the journal are gone, and the pair is still a pair. Photos
    /// may know no date for it.
    @Test(arguments: [CopyKind.video1080, .still], [true, false])
    func thePairOutlivesTheStore(kind: CopyKind, isDated: Bool) async throws {
        let bench = EngineBench()
        var original = kind == .still ? LibraryItem.live("original") : .video("original")
        if !isDated { original.capturedAt = nil }
        let engine = try await bench.launch(holding: [original])
        let copy = try #require(try await engine.copies.make(kind, of: "original").pairedCopy)
        for access in [PhotosAccess.declined, .full] {
            bench.library.setAccess(access)
            await engine.deliver(bench.library)
            #expect(!bench.copyStorage.names(copy))
        }
        #expect(engine.queue.updates.value.pairs.isCopy(copy, of: "original"))
        try await engine.queue.delete("original", from: .videos)
        #expect(try await engine.queue.delete(copy, from: .videos).released == ["original"])
        await engine.queue.send("original", copy)
        #expect(bench.library.requests == [[copy]])
    }

    // MARK: Switched off

    /// Access was revoked and restored. The user queues everything the app shows.
    @Test func withoutRuleC7BothVersionsGoInOneBatchAfterTheStoreIsLost() async throws {
        func itemsLeft(_ rules: ContractRules) async throws -> Int {
            let bench = EngineBench()
            bench.library.add(.video("video"), content: .file)
            bench.library.holdNotices()
            let engine = try await bench.launch(rules: rules)
            _ = try await engine.copies.make(.video1080, of: "video")
            for access in [PhotosAccess.declined, .full] {
                bench.library.setAccess(access)
                await engine.deliver(bench.library)
            }
            for id in bench.library.identifiers() { try await engine.queue.delete(id, from: .videos) }
            await engine.queue.sendEverything()
            #expect(bench.library.requests.count == 1)
            return bench.library.entries.count
        }
        #expect(try await itemsLeft(ContractRules()) == 1)
        #expect(try await itemsLeft(ContractRules(switchedOff: [.copyNamesItsOriginal])) == 0)
    }
}
