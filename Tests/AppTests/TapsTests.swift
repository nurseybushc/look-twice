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

    /// A tick can come up where Keep was, and a double tap there was not meant for it. Ticks by themselves can be
    /// tapped as fast as anyone likes.
    @Test func aTickIgnoresOnlyTheRestOfATapOnSomethingElse() {
        var ticked = 0
        func tick(after pauses: Double) { taps.pass(at: start + Taps.pause * pauses) { ticked += 1 } }
        tick(after: 0)
        tick(after: 0.1)
        #expect(ticked == 2)
        taps.take(at: start + Taps.pause) {}
        tick(after: 1.5)
        #expect(ticked == 2)
        tick(after: 2)
        #expect(ticked == 3)
    }
}
