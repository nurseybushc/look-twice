import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 4: a copy is offered as a replacement only after it passed the file check before saving and the
/// library check after. Each test loses one property a copy has to keep.
///
/// That the offer is withdrawn when the copy or its original changes later is in `S7CopyStays`.
@Suite struct C4BothChecks {
    let bench = QueueBench()

    // MARK: On the file

    enum FileLoss: CaseIterable {
        case duration, width, height, frameRate, dynamicRange, audioTrack, audioChannels, cameraTag, lensTag

        var fault: CopyFault {
            switch self {
            case .duration: .duration
            case .width, .height: .pixelSize
            case .frameRate: .frameRate
            case .dynamicRange: .hdr
            case .audioTrack, .audioChannels: .audio
            case .cameraTag, .lensTag: .cameraTags
            }
        }

        func apply(_ facts: inout MediaFacts) {
            switch self {
            case .duration: facts.duration -= 1
            case .width: facts.pixelWidth /= 2
            case .height: facts.pixelHeight /= 2
            case .frameRate: facts.frameRate = 30
            case .dynamicRange: facts.dynamicRange = .standard
            case .audioTrack: facts.audioChannels.removeLast()
            case .audioChannels: facts.audioChannels[1] = 2
            case .cameraTag: facts.cameraTags["model"] = nil
            case .lensTag: facts.cameraTags["lens"] = "Another lens"
            }
        }
    }

    /// Nothing is saved, and the job is listed as failed.
    @Test(arguments: FileLoss.allCases, [CopyKind.video1080, .videoOwnSize])
    func aFileThatLostSomethingIsNotSaved(loss: FileLoss, kind: CopyKind) async throws {
        let (queue, maker) = try await launch(.video("original"))
        bench.exporter.onWrite { $0.alter = loss.apply }
        let record = try await maker.make(kind, of: "original")
        #expect(record.end == .failed([loss.fault]))
        #expect(bench.library.entries.keys.sorted() == ["original"])
        #expect(queue.updates.value.pairs.isEmpty)
        #expect(queue.updates.value.locks == .open)
    }

    /// It has to be at least 20% smaller.
    @Test(arguments: [(0.8, true), (0.801, false), (1, false)])
    func aFileThatSavesTooLittleIsNotSaved(share: Double, isSaved: Bool) async throws {
        let (_, maker) = try await launch(.video("original"))
        bench.exporter.onWrite { $0.share = share }
        let record = try await maker.make(.video1080, of: "original")
        #expect(record.end == (isSaved ? nil : .failed([.notSmaller])))
        #expect(bench.library.entries.count == (isSaved ? 2 : 1))
    }

    /// The photo inside the Live Photo is another one than the file that was written.
    @Test func aStillWithOtherBytesIsNotSaved() async throws {
        let (_, maker) = try await launch(.live("original"))
        bench.exporter.onWrite { [bench] in
            $0.afterwards = { bench.library.replaceContent(Data("another".utf8), of: "original") }
        }
        #expect(try await maker.make(.still, of: "original").end == .failed([.stillBytes]))
        #expect(bench.library.entries.keys.sorted() == ["original"])
    }

    /// The export reads an edited video as Photos shows it, and its untouched file can stay in iCloud. The tracks of
    /// the shown one are then all there is to compare with, and they take less than the file.
    @Test(arguments: [(0.72, true), (0.721, false)])
    func aCopyOfAnEditedVideoIsHeldToTheTracksOnTheDevice(share: Double, isSaved: Bool) async throws {
        let bench = EngineBench()
        bench.library.add(.video("original"), content: .file)
        bench.library.edit("original")
        bench.exporter.onWrite { $0.share = share }
        var parts = bench.parts()
        parts.files = PartlyInICloud(library: bench.library)
        let record = try await bench.launch(parts).copies.make(.video1080, of: "original", overriding: true)
        #expect(record.end == (isSaved ? nil : .failed([.notSmaller])))
        #expect(bench.library.entries.count == (isSaved ? 2 : 1))
    }

    /// Without the original there is nothing to compare the written file with. The job says that, and blames nothing
    /// on the copy.
    @Test(arguments: [CopyKind.video1080, .still], [CopyFault.originalUnread, .originalUnavailable])
    func aFileThatCannotBeComparedIsNotSaved(kind: CopyKind, fault: CopyFault) async throws {
        let (_, maker) = try await launch(kind == .still ? .live("original") : .video("original"))
        bench.exporter.onWrite { [bench] in
            $0.afterwards = {
                if fault == .originalUnread {
                    bench.library.setOnDevice(false, "original")
                } else {
                    bench.library.setHidden(true, "original")
                }
            }
        }
        #expect(try await maker.make(kind, of: "original").end == .failed([fault]))
        #expect(bench.library.entries.keys.sorted() == ["original"])
    }

    // MARK: In the library

    enum LibraryLoss: CaseIterable {
        case noDate, otherDate, noPlace, otherPlace, favorite, oneAlbum
        case name, otherName, bytes, edit
        case stillWidth, hdrFlag, depthFlag

        static let onStillsOnly: [LibraryLoss] = [.stillWidth, .hdrFlag, .depthFlag]

        var fault: CopyFault {
            switch self {
            case .noDate, .otherDate: .date
            case .noPlace, .otherPlace: .place
            case .favorite: .favorite
            case .oneAlbum: .albums
            case .name, .otherName: .fileName
            case .bytes, .edit: .content
            case .stillWidth: .stillSize
            case .hdrFlag, .depthFlag: .stillFlags
            }
        }

        func apply(_ copy: inout FakeLibrary.Entry) {
            switch self {
            case .noDate: copy.item.capturedAt = nil
            case .otherDate: copy.item.capturedAt?.addTimeInterval(5)
            case .noPlace: copy.placement.place = nil
            case .otherPlace: copy.placement.place?.latitude += 0.01
            case .favorite: copy.item.isFavorite.toggle()
            case .oneAlbum: copy.placement.albums.removeFirst()
            case .name: copy.item.files[0].name = nil
            case .otherName: copy.item.files[0].name = "IMG_0001.MOV"
            case .bytes: copy.content = Data("damaged".utf8)
            case .edit: copy.item.isEdited = true
            case .stillWidth: copy.item.pixelWidth -= 1
            case .hdrFlag: copy.item.traits.remove(.hdr)
            case .depthFlag: copy.item.traits.remove(.depth)
            }
        }
    }

    /// The copy stays, listed as failed, and replaces nothing. A delete of its original is an ordinary one.
    @Test(
        arguments: LibraryLoss.allCases.map { ($0, .still) }
            + LibraryLoss.allCases.filter { !LibraryLoss.onStillsOnly.contains($0) }.map { ($0, .video1080) }
            as [(LibraryLoss, CopyKind)])
    func aCopyThatLostSomethingReplacesNothing(loss: LibraryLoss, kind: CopyKind) async throws {
        let (queue, maker) = try await launch(kind == .still ? .live("original") : .video("original"))
        bench.library.onSave(SaveBehavior(alter: loss.apply))
        let record = try await maker.make(kind, of: "original")
        #expect(record.check == .failed([loss.fault]))
        try await expectNoReplacement(queue)
    }

    /// Nobody can say what its file holds, but the rest of what it lost shows. Without its own name or its date nothing
    /// but the record ties the copy to its original, so the record has to stay.
    @Test(arguments: [LibraryLoss.noDate, .otherDate, .otherPlace, .favorite, .oneAlbum, .name, .otherName])
    func aCopyThatLostSomethingReplacesNothingWhenItsFileCannotBeRead(loss: LibraryLoss) async throws {
        let (queue, maker) = try await launch(.video("original"))
        bench.library.onSave(
            SaveBehavior(alter: {
                loss.apply(&$0)
                $0.isOnDevice = false
            }))
        #expect(try await maker.make(.video1080, of: "original").check == .failed([loss.fault]))
        try await expectNoReplacement(queue)
    }

    /// An album can give the new item another date while its file is read. That is no change of the file, so it is read
    /// again, and nothing rests on the copy before a read has found it at rest.
    @Test(arguments: [1, 2, 50])
    func aCopyTouchedWhileItIsReadIsReadAgain(times: Int) async throws {
        let (engine, outside) = try await launchOutside()
        let library = outside.bench.library
        for _ in 1...times { outside.before(.named("digest")) { library.touch("copy-1") } }
        #expect(try await engine.copies.make(.video1080, of: "original").check == .passed)
        func isAtRest() -> Bool { outside.calls.count { $0 == "digest" } > times }
        // The job itself reads the file twice. After that every notice of a change makes the app read it again.
        #expect(isAtRest() == (times == 1))
        for _ in 1...times where !isAtRest() {
            await #expect(throws: DecisionRefusal.notAReplacement(.awaitingDigest)) {
                try await engine.queue.deleteOriginal(replacedBy: "copy-1")
            }
            await engine.deliver(library)
        }
        try await engine.queue.deleteOriginal(replacedBy: "copy-1")
    }

    /// Another copy can wait to be read as well. Its file may be a long one, and no job has to wait for that.
    @Test func aJobReadsNoCopyButItsOwn() async throws {
        let (engine, outside) = try await launchOutside()
        #expect(try await engine.copies.make(.video1080, of: "original").check == .passed)
        outside.bench.library.touch("copy-1")
        outside.startCounting()
        #expect(try await engine.copies.make(.videoOwnSize, of: "original").check == .passed)
        #expect(outside.calls.count { $0 == "digest" } == 1)
    }

    /// Of two reads of one copy, the one that began first can end last. By then its result is out of date.
    @Test func aSlowReadDoesNotUndoALaterOne() async throws {
        let (engine, outside) = try await launchOutside()
        let library = outside.bench.library
        #expect(try await engine.copies.make(.video1080, of: "original").check == .passed)
        library.touch("copy-1")
        outside.before(.named("digest")) {
            library.touch("copy-1")
        } then: {
            await engine.copies.rereadTouchedCopies()
        }
        await engine.copies.rereadTouchedCopies()
        #expect(outside.interrupted != nil)
        try await engine.queue.deleteOriginal(replacedBy: "copy-1")
    }

    /// The digest that passed is that of a file which is gone by the time the read ends.
    @Test func aCopySwappedWhileItIsReadReplacesNothing() async throws {
        let (engine, outside) = try await launchOutside()
        let library = outside.bench.library
        outside.before(.named("digest read")) { library.replaceContent(Data("another".utf8), of: "copy-1") }
        _ = try await engine.copies.make(.video1080, of: "original")
        #expect(outside.interrupted != nil)
        await #expect(throws: DecisionRefusal.notAReplacement(.changed)) {
            try await engine.queue.deleteOriginal(replacedBy: "copy-1")
        }
    }

    /// An edit of the original while the job runs, up to the last look at it.
    @Test(arguments: [CopyKind.video1080, .still])
    func aCopyOfAnOriginalEditedMeanwhileReplacesNothing(kind: CopyKind) async throws {
        let (queue, maker) = try await launch(kind == .still ? .live("original") : .video("original"))
        bench.exporter.onWrite { [bench] in
            $0.afterwards = {
                bench.library.edit("original")
                bench.library.revert("original")
            }
        }
        #expect(try await maker.make(kind, of: "original").check == .failed([.originalChanged]))
        try await expectNoReplacement(queue)
    }

    /// An album that takes no additions cannot hold the copy. That is said before the job starts.
    @Test func anAlbumThatTakesNoAdditionsIsNoLoss() async throws {
        let (queue, maker) = try await launch(.video("original"))
        let losses = try await maker.offer(for: "original").losses
        #expect(losses == [.albums(["Shared by a computer"]), .captionAndKeywords])
        #expect(try await maker.make(.video1080, of: "original").check == .passed)
        #expect(bench.library["copy-1"]?.placement.albums.map(\.title).sorted() == ["Family", "Trip"])
        try await queue.deleteOriginal(replacedBy: "copy-1")
        await queue.send("original")
        #expect(bench.library.requests == [["original"]])
    }

    /// The largest frame a 1080p copy fits in, whichever way the video was held.
    @Test(arguments: [(3840, 2160), (2160, 3840), (2880, 2160), (4096, 2160), (1920, 1440)])
    func aCopyAtTheRightSizePasses(width: Int, height: Int) async throws {
        var video = LibraryItem.video("original")
        (video.pixelWidth, video.pixelHeight) = (width, height)
        bench.library.add(video, content: .file)
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.make(.video1080, of: "original").check == .passed)
        let copy = try #require(bench.library["copy-1"]).item
        #expect(max(copy.pixelWidth, copy.pixelHeight) <= 1920 && min(copy.pixelWidth, copy.pixelHeight) <= 1080)
    }

    // MARK: Switched off

    /// The copy is damaged, and the user queues the original on the strength of it. Safety rule 7 backs this one
    /// up at the moment of sending, so it is off in both runs.
    @Test func withoutRuleC4ADamagedCopyIsAllThatIsLeft() async throws {
        func contentsLeft(_ off: Set<ContractRule>) async throws -> [Data] {
            let bench = QueueBench()
            bench.library.add(.video("original"), content: .file)
            bench.library.onSave(SaveBehavior(alter: { $0.content = Data("damaged".utf8) }))
            let (queue, maker, _) = try await bench.launchWithCopies(rules: ContractRules(switchedOff: off))
            _ = try await maker.make(.video1080, of: "original")
            _ = try? await queue.deleteOriginal(replacedBy: "copy-1")
            await queue.send("original")
            return bench.library.entries.values.map(\.content)
        }
        let whole = try await contentsLeft([.copyIntactAndPairsApart])
        #expect(whole.contains(.file))
        let damaged = try await contentsLeft([.copyIntactAndPairsApart, .replacementPassedBothChecks])
        #expect(damaged == [Data("damaged".utf8)])
    }

    // MARK: Steps

    /// An original with everything a copy has to keep.
    private func launch(_ original: LibraryItem) async throws -> (DeleteQueue, CopyMaker) {
        let albums = [("1", "Family", true), ("2", "Trip", true), ("3", "Shared by a computer", false)]
        bench.library.add(
            original, content: .file,
            placement: Placement(
                place: Placement.Place(latitude: 47.4, longitude: 8.5),
                albums: Set(albums.map { Placement.Album(id: $0.0, title: $0.1, acceptsAdditions: $0.2) })))
        bench.exporter.set(
            MediaFacts(
                duration: 10, pixelWidth: 3840, pixelHeight: 2160, frameRate: 60, dynamicRange: .dolbyVision,
                audioChannels: [2, 4], cameraTags: ["model": "A phone", "lens": "A lens"]), for: original.id)
        let (queue, maker, _) = try await bench.launchWithCopies()
        return (queue, maker)
    }

    /// A video, with every call of its job in the test's hands.
    private func launchOutside() async throws -> (ReviewEngine, Outside) {
        let outside = Outside(EngineBench())
        outside.bench.library.add(.video("original"), content: .file)
        outside.bench.library.holdNotices()
        return (try await outside.launch(), outside)
    }

    private func expectNoReplacement(_ queue: DeleteQueue) async throws {
        #expect(bench.library.keeps("original", "copy-1"))
        await #expect(throws: DecisionRefusal.notAReplacement(.failed)) {
            try await queue.deleteOriginal(replacedBy: "copy-1")
        }
        try await queue.delete("original", from: .copies)
        let list = try await queue.review("original")
        #expect(list.entries[0].copies == ["copy-1": .failed])
        #expect(try await queue.delete("copy-1", from: .copies, overriding: .all).released == ["original"])
    }
}

/// The files of a library whose videos can be read as Photos shows them, while another file of each is only in iCloud.
struct PartlyInICloud: ItemFiles {
    let library: FakeLibrary

    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest { try await library.digest(of: item) }
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest { throw .notOnDevice }
    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 { throw .notOnDevice }
    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? { throw .notOnDevice }
}
