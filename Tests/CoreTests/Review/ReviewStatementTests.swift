import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct ReviewStatementTests {
    private let always: [ReviewStatement] = [.everyDevice, .recentlyDeleted, .sharedLibrary(needsTick: false)]
    /// Seconds between two photos that nothing would group.
    private let apart = 100.0

    @Test func theFirstThreeAreShownForEveryList() async throws {
        let stage = try await ReviewStage(.photo("a"))
        try await stage.engine.queue.delete("a", from: .months)
        #expect(try await stage.statements(stage.open("a")) == always)
    }

    @Test func whoeverSharesALibraryHasToTickThatStatement() async throws {
        let stage = try await ReviewStage(.photo("a"))
        await stage.engine.setSharesLibrary(true)
        try await stage.engine.queue.delete("a", from: .months)
        #expect(try await stage.statements(stage.open("a"))[2] == .sharedLibrary(needsTick: true))
    }

    @Test func aRAWPhotoAndALivePhotoEachHaveAStatement() async throws {
        var raw = LibraryItem.photo("raw", at: apart)
        raw.files.append(LibraryFile(role: .alternatePhoto, name: "raw.DNG", type: "com.adobe.raw-image", isRAW: true))
        let stage = try await ReviewStage(.live("live"), raw)
        try await stage.engine.queue.delete("live", from: .livePhotos)
        #expect(try await stage.statements(stage.open("live")) == always + [.livePhotos])
        try await stage.engine.queue.keep("live")
        try await stage.engine.queue.delete("raw", from: .months, overriding: .all)
        #expect(try await stage.statements(stage.open("raw")) == always + [.rawPhotos])
    }

    @Test func theyComeInOneOrder() async throws {
        let stage = try await ReviewStage(
            .live("live"), .video("v", at: apart), .photo("a", at: 2 * apart), .photo("b", at: 3 * apart))
        await stage.engine.setSharesLibrary(true)
        let still = try await stage.copy("live", .still)
        let small = try await stage.copy("v")
        stage.library.remove(["v"])
        await stage.deliver()
        let queue = stage.engine.queue
        await queue.update(groups: [.of("a", "b")])
        try await queue.queueOthers(in: PhotoGroup.of("a", "b").id)
        try await queue.delete(small, from: .videos)
        try await queue.deleteOriginal(replacedBy: still)
        #expect(
            try await stage.statements(stage.open("b", small, "live")) == [
                .everyDevice, .recentlyDeleted, .sharedLibrary(needsTick: true), .livePhotos,
                .originalsWithCopy(untested: [], mentionsPersonalLibrary: true), .onlyVersions([small]),
                .supportMayBeGone,
            ])
    }

    // MARK: Originals and their copies

    /// The delete rests on the copy only when the user queued the original as replaced by it.
    @Test func aTestedCopyIsNotNamed() async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        let withCopy: ReviewStatement = .originalsWithCopy(untested: [], mentionsPersonalLibrary: false)
        try await stage.engine.queue.delete("v", from: .videos)
        #expect(try await stage.statements(stage.open("v")) == always + [withCopy])
        try await stage.engine.queue.keep("v")
        try await stage.engine.queue.deleteOriginal(replacedBy: copy)
        #expect(try await stage.statements(stage.open("v")) == always + [withCopy, .supportMayBeGone])
    }

    enum Flaw: CaseIterable { case failedItsCheck, knownByNameOnly, edited, madeFromAnEarlierVersion }

    @Test(arguments: Flaw.allCases)
    func aCopyThatCannotReplaceItsOriginalIsNamed(flaw: Flaw) async throws {
        let stage = try await ReviewStage(.video("v"), .video("w", at: apart))
        if flaw == .failedItsCheck {
            stage.library.onSave(SaveBehavior(alter: { $0.content = Data("something else".utf8) }))
        }
        let copy = try await stage.copy("v")
        stage.library.onSave(SaveBehavior())
        _ = try await stage.copy("w")
        switch flaw {
        case .failedItsCheck: break
        case .knownByNameOnly:
            // The app loses its records with Photos access, and finds the pair again by its file name.
            for access in [PhotosAccess.declined, .full] {
                stage.library.setAccess(access)
                await stage.deliver()
            }
            try await stage.engine.copies.checkAgain("copy-2")
        case .edited: stage.library.edit(copy)
        case .madeFromAnEarlierVersion: stage.library.edit("v")
        }
        await stage.deliver()
        for id in ["v", "w"] as [ItemID] {
            try await stage.engine.queue.delete(id, from: .videos, overriding: .all)
        }
        #expect(try await stage.statements(stage.open("w", "v")).untested == [["v", copy]])
    }

    /// The delete does not rest on the copy, so a change to it does not void the list. Another file shows only in its
    /// digest.
    @Test(arguments: [true, false])
    func aCopyThatChangesWhileTheListIsShownIsNamedFromThenOn(isEdit: Bool) async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete("v", from: .videos)
        let list = try await stage.open("v")
        let shown = stage.statements(list)
        #expect(shown.untested == [])
        if isEdit {
            stage.library.edit(copy)
        } else {
            stage.library.replaceContent(Data("something else".utf8), of: copy)
        }
        await stage.deliver()
        #expect(stage.queue.openReview == list.id)
        #expect(stage.statements(list) != shown)
        #expect(stage.statements(list).untested == [["v", copy]])
    }

    /// Adding a caption to a copy moves its modification date and leaves its file as it was.
    @Test func aCopyThatWasOnlyTouchedIsStillTested() async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete("v", from: .videos)
        let list = try await stage.open("v")
        stage.library.touch(copy)
        await stage.deliver()
        #expect(stage.queue.openReview == list.id)
        #expect(stage.statements(list).untested == [])
    }

    /// The app forgets how the check came out when one of the two leaves view, and the name alone says nothing of it.
    @Test func aCopyThatWasOutOfViewForAWhileIsNoLongerTested() async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete("v", from: .videos)
        let list = try await stage.open("v")
        for isHidden in [true, false] {
            stage.library.setHidden(isHidden, copy)
            await stage.deliver()
        }
        #expect(stage.queue.openReview == list.id)
        #expect(stage.statements(list).untested == [["v", copy]])
    }

    @Test func aCopyThatIsGoneIsNotSpokenOf() async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete("v", from: .videos)
        let list = try await stage.open("v")
        stage.library.remove([copy])
        await stage.deliver()
        #expect(stage.queue.openReview == list.id)
        #expect(stage.statements(list) == always)
    }

    // MARK: Copies without their original

    /// Deleted or hidden, the app cannot tell the two apart. Neither voids the list, because the copy's delete
    /// does not rest on its original.
    @Test(arguments: [true, false])
    func aCopyIsTheOnlyVersionFromTheMomentItsOriginalLeavesView(isHidden: Bool) async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete(copy, from: .videos)
        let list = try await stage.open(copy)
        let shown = stage.statements(list)
        #expect(shown == always)
        if isHidden { stage.library.setHidden(true, "v") } else { stage.library.remove(["v"]) }
        await stage.deliver()
        #expect(stage.queue.openReview == list.id)
        #expect(stage.statements(list) == always + [.onlyVersions([copy])])
        // A list opened later says the same from the start.
        #expect(try await stage.statements(stage.open(copy)) == always + [.onlyVersions([copy])])
    }

    @Test func aCopyWithAnotherItemItCouldBeFromInViewIsNotTheOnlyVersion() async throws {
        let stage = try await ReviewStage(.video("v", name: "IMG_1.MOV"), .video("twin", name: "IMG_1.MOV"))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.delete(copy, from: .videos)
        let list = try await stage.open(copy)
        stage.library.remove(["v"])
        await stage.deliver()
        #expect(stage.statements(list) == always)
        stage.library.remove(["twin"])
        await stage.deliver()
        #expect(stage.statements(list) == always + [.onlyVersions([copy])])
    }

    /// The list is read from the library itself. The index hears of a change a moment later.
    @Test func whatTheListFoundStandsWhileTheIndexIsBehind() async throws {
        let stage = try await ReviewStage(.video("v"))
        let copy = try await stage.copy("v")
        stage.library.remove(["v"])
        try await stage.engine.queue.delete(copy, from: .videos)
        let list = try await stage.open(copy)
        #expect(stage.rows["v"] != nil)
        #expect(stage.statements(list) == always + [.onlyVersions([copy])])
        await stage.deliver()
        #expect(stage.statements(list) == always + [.onlyVersions([copy])])
    }
}

extension ReviewStage {
    fileprivate func statements(_ list: Snapshot) -> [ReviewStatement] {
        ReviewStatement.all(for: list, rows: rows, pairs: queue.pairs, records: engine.copies.records)
    }
}

extension LibraryItem {
    fileprivate static func live(_ id: ItemID) -> LibraryItem {
        var item = photo(id)
        item.traits = .live
        item.files.append(LibraryFile(role: .pairedVideo, name: "\(id).MOV", type: "com.apple.quicktime-movie"))
        return item
    }
}

extension [ReviewStatement] {
    /// The original and the copy of each pair that a statement names.
    fileprivate var untested: [[ItemID]]? {
        for case .originalsWithCopy(let untested, _) in self { return untested.map { [$0.original, $0.copy] } }
        return nil
    }
}
