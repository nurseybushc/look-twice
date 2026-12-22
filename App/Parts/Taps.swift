/// Takes one tap at a time. Right after it another button can stand under the finger, the opposite one or that of the
/// next item, and the second half of a double tap was not meant for that.
final class Taps {
    /// How long a tap counts as part of the last one.
    static let pause = Duration.milliseconds(300)
    private var last: ContinuousClock.Instant?

    func take(at now: ContinuousClock.Instant = .now, _ work: () -> Void) {
        if let last, now - last < Self.pause { return }
        last = now
        work()
    }
}
