import Foundation
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// What is said before a copy is made, while it is, and once it is done.
@Suite(.timeLimit(.minutes(5))) struct CopyJobTests {
    @Test(arguments: [true, false, nil])
    func whoSharesALibraryIsToldWhereTheCopyGoes(answer: Bool?) async throws {
        let desk = try await CopyDesk()
        if let answer { await desk.session.engine.setSharesLibrary(answer) }
        try await desk.until { desk.session.status.app.sharesLibrary == answer }
        let lines = CopyFact.all(in: desk.session).map { String(localized: $0.line) }
        #expect(lines.contains { $0.contains("Personal Library") } == (answer == true))
    }

    // MARK: While it is made

    /// The device would lock itself, and that ends the export. A save can wait for Photos for as long as it likes.
    @Test func theScreenStaysOnOnlyWhileAFileIsWritten() async throws {
        let desk = try await CopyDesk(.video("a"))
        #expect(!desk.session.isWritingCopy(isPaused: false))
        _ = try await desk.copy("a")
        let record = try #require(desk.session.engine.copies.records.first)
        let steps: [(CopyProgress.Step, isWriting: Bool)] = [
            (.preparing, true), (.downloading(0.5), true), (.exporting(0.5), true), (.checking, true),
            (.saving, false), (.verifying, false),
        ]
        for (step, isWriting) in steps {
            desk.session.engine.copies.progress.send(CopyProgress(record, step))
            try await desk.until { desk.session.copying?.step == step }
            #expect(desk.session.isWritingCopy(isPaused: false) == isWriting, "\(step)")
            #expect(!desk.session.isWritingCopy(isPaused: true), "\(step)")
        }
        desk.session.engine.copies.progress.send(nil)
        try await desk.until { desk.session.copying == nil }
        #expect(!desk.session.isWritingCopy(isPaused: false))
    }

    @Test func cancelStopsOneJobOnly() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        try await desk.startCopy(of: "a")
        desk.ask(for: "b")
        desk.runner.cancel()
        #expect(desk.runner.isCancelling)
        try await desk.until { desk.runner.current?.item == "b" }
        #expect(!desk.runner.isCancelling)
    }

    /// The last word of a job can come in when the next one has begun.
    @Test func aStepOfAnotherJobIsNotTaken() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        _ = try await desk.copy("a")
        let record = try #require(desk.session.engine.copies.records.first)
        try await desk.startCopy(of: "b")
        try await desk.until { desk.runner.step != nil }
        desk.runner.follow(CopyProgress(record, .verifying))
        #expect(desk.runner.step != .verifying)
    }

    // MARK: Once it is done

    /// The list of copies is a moment behind. In between the original would be offered for another copy.
    @Test(arguments: [true, false]) func aJobIsUnderWayUntilTheListSaysWhatCameOfIt(works: Bool) async throws {
        let desk = try await CopyDesk(.video("a"))
        if !works { desk.files.exporter.onWrite { $0.error = .noSpace } }
        desk.ask(for: "a")
        #expect(desk.runner.waiting.isEmpty)
        try await desk.until {
            let isListed = desk.session.overview.copies.contains { works ? $0.isReplacement : $0.end != nil }
            try #require(isListed || desk.runner.holds("a"))
            return isListed
        }
        try await desk.until { desk.runner.isEmpty }
    }

    /// Its bar would else go back to the start for the last moment.
    @Test func aJobShowsItsLastStepUntilItsRowIsGone() async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.files.hold(.save)
        desk.ask(for: "a")
        try await desk.until { desk.runner.step == .saving }
        desk.files.letGo(.save)
        try await desk.until {
            try #require(desk.runner.step != nil)
            return desk.runner.isEmpty
        }
    }

    /// The list never says what came of it when its original has gone, or its record with the access to the library.
    @Test(arguments: [PhotosAccess.full, .limited])
    func aJobThatIsNeverListedIsLetGo(access: PhotosAccess) async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.files.hold(.save)
        desk.ask(for: "a")
        try await desk.until { desk.session.copying?.step == .saving }
        if access == .full { desk.library.remove(["a"]) } else { desk.library.setAccess(access) }
        desk.files.letGo(.save)
        try await desk.until { desk.runner.isEmpty }
    }

    /// The user can be on another screen by then, and would take “this” for what they see there.
    @Test func aJobThatNeverBeganSaysWhatWasNotMade() async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.library.remove(["a"])
        desk.ask(for: "a")
        try await desk.until { desk.session.message != nil }
        #expect(
            desk.session.message?.text
                == "No smaller copy was made. This can’t be found in your library any more.")
        #expect(desk.runner.refused.map(\.id) == ["a"])
    }

    @Test func aCopyIsReadyToCompareOnlyWhileItIsAReplacement() async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.ask(for: "a")
        try await desk.until { desk.session.message != nil }
        #expect(desk.session.message?.text == "A smaller copy is ready to compare with its original.")

        // Photos can touch a new item at once.
        let record = try #require(desk.session.engine.copies.records.first)
        let touched = [String](localizing: record.outcome(.awaitingDigest))
        #expect(touched == ["A smaller copy was saved.", String(localized: CopyStanding.awaitingDigest.line)])
        #expect([String](localizing: record.outcome(nil)) == ["A smaller copy was saved."])
    }

    @Test func whoCancelsTooLateIsToldSo() async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.files.hold(.save)
        desk.ask(for: "a")
        try await desk.until { desk.session.copying?.step == .saving }
        desk.runner.cancel()
        desk.files.letGo(.save)
        try await desk.until { desk.session.message != nil }
        #expect(
            desk.session.message?.text
                == "It was too late to cancel. A smaller copy is ready to compare with its original.")
    }

    @Test func whoCancelsInTimeIsNot() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.startCopy(of: "a")
        try await desk.until { desk.session.copying != nil }
        desk.runner.cancel()
        try await desk.until { desk.session.message != nil }
        #expect(desk.session.message?.text == "Cancelled. Nothing was saved.")
    }

    /// “Its frame rate differs” alone would seem to be about the original.
    @Test(arguments: CopyFault.allCases)
    func aFileThatDiffersIsCalledTheNewOne(fault: CopyFault) {
        let compared: Set<CopyFault> = [
            .duration, .pixelSize, .frameRate, .hdr, .audio, .cameraTags, .stillBytes,
        ]
        let lines = [String](localizing: CopyRecord.End.failed([fault]).lines)
        #expect(lines.first?.hasPrefix("The new file does not match the original") == compared.contains(fault))
        // Its name was too long before Photos had one to report.
        let reason = fault == .fileName ? CopyExclusion.unnamed.line : fault.line
        #expect(lines.last == String(localized: reason))
    }

    // MARK: Check again

    /// The second half of a double tap can come before the button is switched off.
    @Test func twoTapsOnCheckAgainReadTheCopyOnce() async throws {
        let desk = try await CopyDesk(.video("a"))
        let entry = try await desk.uncheckedCopy(of: "a")
        for _ in 0..<2 { desk.runner.checkAgain(entry, in: desk.session) }
        try await desk.until { desk.runner.checking.isEmpty }
        #expect(desk.files.items(.check) == ["copy-of-a"])
    }

    /// The message is gone within seconds, and the user is on their way to Photos and back.
    @Test func theReasonWhyACopyCouldNotBeCheckedStaysUntilItIs() async throws {
        let desk = try await CopyDesk(.video("a"))
        let entry = try await desk.uncheckedCopy(of: "a")
        desk.library.setOnDevice(false, "a")
        desk.runner.checkAgain(entry, in: desk.session)
        try await desk.until { desk.runner.checking.isEmpty }
        #expect(desk.runner.checkRefusals == [entry: CheckAgainRefusal.notOnDevice])

        desk.library.setOnDevice(true, "a")
        desk.runner.checkAgain(entry, in: desk.session)
        // Without it the row is lower. So it goes with its row, or the ones below would move once more.
        try await desk.until {
            let isListed = desk.session.overview.copies.contains(entry)
            try #require(desk.runner.checkRefusals.isEmpty != isListed)
            return !isListed
        }
    }

    /// Without its original there are no “two files” any more.
    @Test func theReasonDoesNotOutliveTheOriginal() async throws {
        let desk = try await CopyDesk(.video("a"))
        let entry = try await desk.uncheckedCopy(of: "a")
        desk.library.setOnDevice(false, "a")
        desk.runner.checkAgain(entry, in: desk.session)
        try await desk.until { desk.runner.checking.isEmpty }
        desk.library.remove(["a"])
        try await desk.until { desk.session.overview.copies.contains { $0.status == .onlyVersion } }
        #expect(desk.runner.checkRefusals.isEmpty)
    }
}

extension [String] {
    fileprivate init(localizing lines: [LocalizedStringResource]) { self = lines.map { String(localized: $0) } }
}
