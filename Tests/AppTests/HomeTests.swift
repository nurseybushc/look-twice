import LookTwiceCore
import LookTwiceFake
import SwiftUI
import Testing

@testable import LookTwice

/// What Home says about the state the app is in.
@Suite(.timeLimit(.minutes(5))) struct HomeTests {
    /// It was sent, whatever has become of it since, so there is nothing for the user to look at before the answer.
    @Test func whatPhotosIsBeingAskedAboutNeedsNoOtherLook() async throws {
        let photos = try await OwnPhotos()
        photos.library.onPrompt { _ in .noAnswer(removing: false) }
        let session = try await photos.session()
        await session.start()
        await session.engine.finishWork()
        await session.delete("bench", from: .months)
        await session.delete("cabin", from: .months)
        guard case .opened(let list, _) = await session.engine.openReview(of: ["bench"]) else {
            Issue.record("The review did not open.")
            return
        }
        Task { _ = await session.engine.queue.confirm(list.id) }
        try await until { session.queue.unresolved != nil }
        photos.library.edit("bench")
        photos.library.edit("cabin")
        try await until { session.queue.stale.count == 2 }
        #expect(session.queue.needingAnotherLook.map(\.item) == ["cabin"])
    }

    @Test func itSaysWhyNothingMoves() {
        for heat in [ProcessInfo.ThermalState.nominal, .fair] {
            #expect(PauseLine.reason(isLowOnPower: false, heat: heat) == nil)
            #expect(PauseLine.reason(isLowOnPower: true, heat: heat) != nil)
        }
        for heat in [ProcessInfo.ThermalState.serious, .critical] {
            #expect(PauseLine.reason(isLowOnPower: false, heat: heat) != nil)
        }
        let hot = PauseLine.reason(isLowOnPower: false, heat: .serious)
        #expect(hot != PauseLine.reason(isLowOnPower: true, heat: .nominal))
    }
}
