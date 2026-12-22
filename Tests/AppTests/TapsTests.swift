import Testing

@testable import LookTwice

/// One tap at a time, for buttons that take their own row away.
@Suite struct TapsTests {
    private let taps = Taps()
    private let start = ContinuousClock.now

    /// - Returns: how many of these taps did something. Each is so many pauses after the start.
    private func taken(_ moments: Double...) -> Int {
        var done = 0
        for moment in moments { taps.take(at: start + Taps.pause * moment) { done += 1 } }
        return done
    }

    @Test func theSecondHalfOfADoubleTapDoesNothing() { #expect(taken(0, 0.5) == 1) }

    @Test func theNextTapCounts() { #expect(taken(0, 0.5, 1) == 2) }

    /// Or somebody who keeps tapping would never get anywhere.
    @Test func aTapThatDidNothingDoesNotHoldBackTheNext() { #expect(taken(0, 0.6, 1.2) == 2) }
}
