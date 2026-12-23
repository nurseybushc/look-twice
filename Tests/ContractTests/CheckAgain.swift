import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Check again, for a pair without a check result. Passing it counts as passing both checks. Nothing else brings such
/// a copy back as a replacement.
@Suite struct CheckAgain {
    let bench = QueueBench()

    /// What the app lacks to have a result.
    enum Gap: CaseIterable {
        /// The record is lost with the store, and the pair was rebuilt from the copy's file name.
        case record
        /// The copy's file could not be read after the save. Now it can be.
        case file
        /// The copy was out of view when its job was settled, so the job is on record as cut off. Now it is back.
        case view

        /// The ones with a record, which says which original it is and which file was saved.
        static let onRecord: [Gap] = [.file, .view]
    }

    @Test(arguments: [CopyKind.video1080, .videoOwnSize, .still], Gap.allCases)
    func aCopyThatPassesIsAReplacementAgain(kind: CopyKind, gap: Gap) async throws {
        let (queue, maker) = try await launch(kind, without: gap)
        let before = bench.library.entries
        await #expect(throws: DecisionRefusal.notAReplacement(.notChecked)) {
            try await queue.deleteOriginal(replacedBy: "copy-1")
        }
        let record = try await maker.checkAgain("copy-1")
        #expect(record.check == .passed)
        #expect(record.kind == kind)
        #expect(record.original == "original")
        await #expect(throws: CheckAgainRefusal.alreadyChecked) { try await maker.checkAgain("copy-1") }
        #expect(maker.records == [record])

        // The check only read.
        #expect(bench.library.entries.mapValues(\.item) == before.mapValues(\.item))
        #expect(queue.updates.value.decisions.isEmpty)
        try await queue.deleteOriginal(replacedBy: "copy-1")
        await queue.send("original")
        #expect(bench.library.requests == [["original"]])
    }

    /// The new record holds a digest of its own, so a later change of the copy's file still shows.
    @Test func aCopyTrimmedAfterCheckAgainReplacesNothing() async throws {
        let (queue, maker) = try await launch(.video1080)
        _ = try await maker.checkAgain("copy-1")
        try await queue.deleteOriginal(replacedBy: "copy-1")
        bench.library.replaceContent(Data("trimmed".utf8), of: "copy-1")
        #expect(await queue.openReview(of: ["original"]).held == ["original": .copyBeingChecked])
        await maker.rereadTouchedCopies()
        #expect(queue["original"]?.stale == .copyChanged)
        #expect(await queue.send("original") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    // MARK: Refused

    enum Obstacle: CaseIterable {
        case limited, copyHidden, originalHidden, originalMoved, secondOriginal, madeFromEdited, originalEdited
        case copyInCloud, originalInCloud, damaged, journal

        /// The ones that show in the index, without reading a file.
        static let onTheList: [Obstacle] = [.secondOriginal, .madeFromEdited, .originalEdited]
        /// The ones by which a name fits no item, or more than one. A record knows better.
        static let ofTheName: [Obstacle] = [.originalMoved, .secondOriginal]

        var refusal: CheckAgainRefusal {
            switch self {
            case .limited: .needsFullAccess
            case .copyHidden: .unavailable
            case .originalHidden, .originalMoved: .noOriginal
            case .secondOriginal: .ambiguous
            case .madeFromEdited: .madeFromEdited
            case .originalEdited: .originalEdited
            case .copyInCloud, .originalInCloud: .notOnDevice
            case .damaged: .unreadable
            case .journal: .journalFailed
            }
        }

        func arrange(_ bench: QueueBench) {
            let library = bench.library
            switch self {
            case .limited: library.setAccess(.limited)
            case .copyHidden: library.setHidden(true, "copy-1")
            case .originalHidden: library.setHidden(true, "original")
            case .originalMoved: Change.dated.happen(to: "original", in: library)
            case .secondOriginal: library.add(.video("second", name: "original.MOV"))
            // The job ran on an edited original, and the edit has been taken back since.
            case .madeFromEdited: library.revert("original")
            case .originalEdited: library.edit("original")
            case .copyInCloud: library.setOnDevice(false, "copy-1")
            case .originalInCloud: library.setOnDevice(false, "original")
            case .damaged: bench.exporter.onWrite { $0.unread = .failed("This is not a video.") }
            case .journal: bench.copyStorage.fail()
            }
        }
    }

    @Test(arguments: Obstacle.allCases, Gap.allCases)
    func aCopyThatCannotBeCheckedStaysUnchecked(obstacle: Obstacle, gap: Gap) async throws {
        guard gap == .record || !Obstacle.ofTheName.contains(obstacle) else { return }
        let (queue, maker) = try await launch(.video1080, ofEdited: obstacle == .madeFromEdited, without: gap)
        obstacle.arrange(bench)
        await #expect(throws: obstacle.refusal) { try await maker.checkAgain("copy-1") }
        let left: [Gap: [CopyRecord.Check?]] = [.record: [], .file: [.unread], .view: [nil]]
        #expect(try CopyJournal(bench.copyStorage).records.map(\.check) == left[gap])
        await #expect(throws: DecisionRefusal.self) { try await queue.deleteOriginal(replacedBy: "copy-1") }
        #expect(bench.library.entries.count == (obstacle == .secondOriginal ? 3 : 2))
        #expect(bench.library.requests.isEmpty)
    }

    /// The record says which original it is. So the two are a pair whatever becomes of the date that ties a name to its
    /// original, and no other item of that name comes between them.
    @Test(
        arguments: [(.originalMoved, .failed([.date])), (.secondOriginal, .passed)] as [(Obstacle, CopyRecord.Check)],
        Gap.onRecord)
    func aCopyOnRecordKeepsItsOriginal(change: (Obstacle, check: CopyRecord.Check), gap: Gap) async throws {
        let (queue, maker) = try await launch(.video1080, without: gap)
        change.0.arrange(bench)
        await queue.deliver(bench.library)
        try await queue.delete("original", from: .videos)
        #expect(try await queue.delete("copy-1", from: .videos).released == ["original"])
        #expect(try listed().offersCheckAgain)
        #expect(try await maker.checkAgain("copy-1").check == change.check)
    }

    /// Where Check again would be refused, the list says why, and does not offer it.
    @Test(arguments: Obstacle.onTheList, Gap.allCases)
    func theListSaysWhyACopyCannotBeChecked(obstacle: Obstacle, gap: Gap) async throws {
        guard gap == .record || !Obstacle.ofTheName.contains(obstacle) else { return }
        _ = try await launch(.video1080, ofEdited: obstacle == .madeFromEdited, without: gap)
        obstacle.arrange(bench)
        let entry = try listed()
        #expect(entry.status == .pair(.notChecked))
        #expect(entry.checkRefusal == obstacle.refusal)
        #expect(!entry.offersCheckAgain)
    }

    /// The marker is only a part of a name, so an item from elsewhere can carry it. Nothing is said to have changed.
    @Test func aLivePhotoWithTheNameOfACopyIsNoCopy() async throws {
        bench.library.add(.live("original"), content: .file)
        var other = LibraryItem.live("other")
        other.files[0].name = "looktwice-copy--original.HEIC.heic"
        bench.library.add(other, content: .file)
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try listed().checkRefusal == .livePhoto)
        await #expect(throws: CheckAgainRefusal.livePhoto) { try await maker.checkAgain("other") }
        #expect(maker.records.isEmpty)
    }

    @Test(arguments: Gap.allCases)
    func theListOffersToCheckAnUntouchedPair(gap: Gap) async throws {
        let (_, maker) = try await launch(.video1080, without: gap)
        #expect(try listed().checkRefusal == nil)
        #expect(try listed().offersCheckAgain)
        _ = try await maker.checkAgain("copy-1")
        #expect(try !listed().offersCheckAgain)
    }

    /// Nothing is downloaded for a check.
    @Test func aCheckNeverDownloads() async throws {
        let (_, maker) = try await launch(.video1080)
        for id in ["copy-1", "original"] as [ItemID] { bench.library.setOnDevice(false, id) }
        _ = try? await maker.checkAgain("copy-1")
        #expect(bench.library["copy-1"]?.isOnDevice == false && bench.library["original"]?.isOnDevice == false)
    }

    /// The files are read while the user can still use Photos.
    @Test(arguments: ["original", "copy-1"] as [ItemID], [Change.edited, .favorited])
    func aChangeDuringTheCheckVoidsIt(id: ItemID, change: Change) async throws {
        let (engine, outside) = try await launchOutside()
        outside.before(.named("facts of an item")) { change.happen(to: id, in: outside.bench.library) }
        await #expect(throws: CheckAgainRefusal.changedMeanwhile) { try await engine.copies.checkAgain("copy-1") }
        #expect(outside.interrupted != nil)
        #expect(outside.bench.copyStorage.entries.isEmpty)
    }

    /// The original can leave the library while the copy is read. Then it is not the copy that can't be found.
    @Test func anOriginalThatLeavesDuringTheCheckIsTheOneMissing() async throws {
        let (engine, outside) = try await launchOutside()
        // The original's file is looked into first, and the copy's after it.
        outside.before(.named("facts of an item")) {}
        outside.before(.named("facts of an item")) { outside.bench.library.remove(["original"]) }
        await #expect(throws: CheckAgainRefusal.noOriginal) { try await engine.copies.checkAgain("copy-1") }
    }

    /// The copy is in no album, and access is cut just before any one call of the check. No album is in view then,
    /// so the two would seem to be in the same ones.
    @Test func aCutInAccessLetsNoCopyPass() async throws {
        for index in 0... {
            let (engine, outside) = try await launchOutside()
            outside.bench.library.alter("copy-1") { $0.placement.albums = [] }
            outside.startCounting()
            outside.before(.number(index)) { outside.bench.library.setAccess(.limited) }
            let check = try? await engine.copies.checkAgain("copy-1").check
            guard let call = outside.interrupted else { break }
            #expect(check != .passed, "before call \(index), \(call)")
        }
    }

    /// The user asks twice, in two windows. The one that is done first counts.
    @Test func twoChecksAtOnceLeaveOneResult() async throws {
        let (engine, outside) = try await launchOutside()
        outside.before(.named("digest")) {} then: {
            await #expect(throws: Never.self) { try await engine.copies.checkAgain("copy-1") }
        }
        await #expect(throws: CheckAgainRefusal.alreadyChecked) { try await engine.copies.checkAgain("copy-1") }
        #expect(try CopyJournal(outside.bench.copyStorage).records.map(\.check) == [.passed])
    }

    // MARK: Failed

    enum Loss: CaseIterable {
        case saving, place, favorite, albums
        /// Photos holds an edited copy as more than one file, so there is none to compare. Either sign is enough.
        case edit, secondFile

        var fault: CopyFault {
            switch self {
            case .saving: .notSmaller
            case .place: .place
            case .favorite: .favorite
            case .albums: .albums
            case .edit, .secondFile: .content
            }
        }

        func apply(_ copy: inout FakeLibrary.Entry) {
            switch self {
            case .saving: copy.content = .file
            case .place: copy.placement.place = nil
            case .favorite: copy.item.isFavorite = true
            case .albums: copy.placement.albums = []
            case .edit: copy.item.isEdited = true
            case .secondFile: copy.item.files.append(LibraryFile(role: .other, name: nil, type: "public.data"))
            }
        }
    }

    /// Check again holds a copy to the whole table, and one that fails is on record as failed.
    @Test(arguments: Loss.allCases)
    func aCopyThatLostSomethingFails(loss: Loss) async throws {
        let (queue, maker) = try await launch(.video1080)
        bench.library.alter("copy-1", loss.apply)
        #expect(try await maker.checkAgain("copy-1").check == .failed([loss.fault]))
        await #expect(throws: DecisionRefusal.notAReplacement(.failed)) {
            try await queue.deleteOriginal(replacedBy: "copy-1")
        }
        await #expect(throws: CheckAgainRefusal.alreadyChecked) { try await maker.checkAgain("copy-1") }
    }

    /// The file itself lost something. The fake exporter keeps no facts about a saved copy, so they are given.
    @Test func aCopyWhoseFileLostSomethingFails() async throws {
        let (_, maker) = try await launch(.video1080)
        bench.exporter.set(MediaFacts(duration: 9, pixelWidth: 1920, pixelHeight: 1080, frameRate: 30), for: "copy-1")
        #expect(try await maker.checkAgain("copy-1").check == .failed([.duration, .audio]))
    }

    /// The whole original cannot be measured while one of its files is in iCloud. The copy is held to the tracks then.
    @Test(arguments: [(0.72, .passed), (0.721, .failed([.notSmaller]))] as [(Double, CopyRecord.Check)])
    func aCopyIsHeldToTheTracksOnTheDevice(share: Double, check: CopyRecord.Check) async throws {
        let bench = EngineBench()
        bench.library.add(.video("original"), content: .file)
        bench.exporter.onWrite { $0.share = share }
        #expect(try await bench.launch().copies.make(.video1080, of: "original").check == .passed)
        try bench.copyStorage.replace(with: [])
        var parts = bench.parts()
        parts.files = PartlyInICloud(library: bench.library)
        #expect(try await bench.launch(parts).copies.checkAgain("copy-1").check == check)
    }

    /// Another video can report the same length and sound. But the journal still knows the file that was saved.
    @Test(arguments: Gap.onRecord)
    func aCopyThatIsAnotherFileByNowFails(gap: Gap) async throws {
        let (_, maker) = try await launch(.video1080, without: gap)
        bench.library.replaceContent(Data("another".utf8), of: "copy-1")
        #expect(try await maker.checkAgain("copy-1").check == .failed([.content]))
    }

    /// It also knows the name the copy was saved under. Without that name nothing ties the two together once the
    /// record is lost.
    @Test(arguments: [nil, "IMG_0001.MOV"])
    func aCopyThatLostItsNameFails(name: String?) async throws {
        let (_, maker) = try await launch(.video1080, without: .view)
        bench.library.alter("copy-1") { $0.item.files[0].name = name }
        #expect(try await maker.checkAgain("copy-1").check == .failed([.fileName]))
    }

    /// A still is held to the bytes of the photo it was made from.
    @Test func aStillWithOtherBytesFails() async throws {
        let (_, maker) = try await launch(.still)
        bench.library.replaceContent(Data("another".utf8), of: "copy-1")
        #expect(try await maker.checkAgain("copy-1").check == .failed([.stillBytes]))
    }

    // MARK: Out of view and back

    /// The check result goes with the half that left view. When it returns, the pair is known from the name.
    @Test(arguments: ["original", "copy-1"] as [ItemID])
    func aPairThatWasOutOfViewHasToPassAgain(id: ItemID) async throws {
        let (queue, maker, copy) = try await bench.launchWithCopy(of: .video("original"))
        bench.library.setHidden(true, id)
        await queue.deliver(bench.library)
        if id == "original" {
            try await queue.delete(copy, from: .videos)
            #expect(try await queue.review(copy).entries.map(\.isOnlyVersion) == [true])
            try await queue.keep(copy)
        }
        bench.library.setHidden(false, id)
        await queue.deliver(bench.library)
        await #expect(throws: DecisionRefusal.notAReplacement(.notChecked)) {
            try await queue.deleteOriginal(replacedBy: copy)
        }
        #expect(try await maker.checkAgain(copy).check == .passed)
        try await queue.deleteOriginal(replacedBy: copy)
    }

    /// Photos may know no date for either, so the original cannot be found by it. The index knows the pair.
    @Test func aPairWithoutADateCanPassAgain() async throws {
        let bench = EngineBench()
        var original = LibraryItem.video("original")
        original.capturedAt = nil
        let made = try await bench.launch(holding: [original]).copies.make(.video1080, of: "original")
        #expect(made.check == .passed)
        try bench.copyStorage.replace(with: [])
        let copy = try #require(made.pairedCopy)
        #expect(try await bench.launch().copies.checkAgain(copy).check == .passed)
    }

    // MARK: Steps

    /// The copy as the list has it, from what the library shows now.
    private func listed() throws -> CopyListEntry {
        let items = bench.library.items(Set(bench.library.identifiers()))
        let list = CopyListEntry.all(
            rows: items.mapValues { AssetRow($0, size: SizeProvider.size(of: $0)) },
            records: try CopyJournal(bench.copyStorage).records, pairs: CopyPairs(namedIn: items.values))
        return try #require(list.first)
    }

    /// The same as below, with every call the check makes in the test's hands.
    private func launchOutside() async throws -> (ReviewEngine, Outside) {
        let bench = EngineBench()
        let album = Placement.Album(id: "album", title: "Album", acceptsAdditions: true)
        bench.library.add(.video("original"), content: .file, placement: Placement(albums: [album]))
        bench.library.holdNotices()
        try #require(try await bench.launch().copies.make(.video1080, of: "original").check == .passed)
        try bench.copyStorage.replace(with: [])
        let outside = Outside(bench)
        return (try await outside.launch(), outside)
    }

    /// A copy with everything it has to keep, and no result.
    private func launch(_ kind: CopyKind, ofEdited isEdited: Bool = false, without gap: Gap = .record) async throws
        -> (DeleteQueue, CopyMaker)
    {
        let album = Placement.Album(id: "album", title: "Album", acceptsAdditions: true)
        bench.library.add(
            kind == .still ? .live("original") : .video("original"), content: .file,
            placement: Placement(place: Placement.Place(latitude: 47.4, longitude: 8.5), albums: [album]))
        if isEdited { bench.library.edit("original") }
        bench.library.onSave(
            SaveBehavior(alter: {
                $0.isOnDevice = gap != .file
                $0.isHidden = gap == .view
            }))
        let (_, first, _) = try await bench.launchWithCopies()
        let record = try await first.make(kind, of: "original", overriding: true)
        #expect(record.check == [.record: .passed, .file: .unread][gap])
        #expect(record.end == (gap == .view ? .interrupted : nil))
        bench.library.setOnDevice(true, "copy-1")
        bench.library.setHidden(false, "copy-1")
        if gap == .record { try bench.copyStorage.replace(with: []) }
        let (queue, maker, _) = try await bench.launchWithCopies()
        bench.library.holdNotices()
        return (queue, maker)
    }
}
