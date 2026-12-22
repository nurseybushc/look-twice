import Foundation
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// What is said before a copy is made.
@Suite(.timeLimit(.minutes(5))) struct CopyJobTests {
    @Test(arguments: [true, false, nil])
    func whoSharesALibraryIsToldWhereTheCopyGoes(answer: Bool?) async throws {
        let desk = try await CopyDesk()
        if let answer { await desk.session.engine.setSharesLibrary(answer) }
        try await desk.until { desk.session.status.app.sharesLibrary == answer }
        let lines = CopyFact.all(in: desk.session).map { String(localized: $0.line) }
        #expect(lines.contains { $0.contains("Personal Library") } == (answer == true))
    }
}
