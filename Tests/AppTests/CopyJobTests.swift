import Foundation
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// What is said before a copy is made, and once it is done.
@Suite(.timeLimit(.minutes(5))) struct CopyJobTests {
    @Test(arguments: [true, false, nil])
    func whoSharesALibraryIsToldWhereTheCopyGoes(answer: Bool?) async throws {
        let desk = try await CopyDesk()
        if let answer { await desk.session.engine.setSharesLibrary(answer) }
        try await desk.until { desk.session.status.app.sharesLibrary == answer }
        let lines = CopyFact.all(in: desk.session).map { String(localized: $0.line) }
        #expect(lines.contains { $0.contains("Personal Library") } == (answer == true))
    }

    // MARK: Once it is done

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
}

extension [String] {
    fileprivate init(localizing lines: [LocalizedStringResource]) { self = lines.map { String(localized: $0) } }
}
