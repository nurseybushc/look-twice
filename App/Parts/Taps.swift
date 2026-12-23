/// Takes one tap at a time. Right after it another button can stand under the finger, the opposite one or that of the
/// next item, and the second half of a double tap was not meant for that.
final class Taps {
    /// How long a tap counts as part of the last one.
    static let pause = Duration.milliseconds(300)
    /// iOS waits 0.4 seconds before it repeats a key that is held down.
    static let keyRepeat = pause * 2
    private var last: ContinuousClock.Instant?

    /// Takes nothing for a moment. Something else stands under the finger now.
    func hold() { last = .now }

    func take(at now: ContinuousClock.Instant = .now, _ work: () -> Void) {
        pass(at: now) {
            last = now
            work()
        }
    }

    /// For what the queue does. It can be busy, and only its answer changes what stands under the finger.
    func take(_ work: @escaping () async -> Void) {
        take {
            Task {
                await work()
                hold()
            }
        }
    }

    /// For a button that stays where it is and can be tapped as fast as anyone likes. It ignores only the rest of a tap
    /// on what stood there before.
    func pass(at now: ContinuousClock.Instant = .now, _ work: () -> Void) {
        if let last, now - last < Self.pause { return }
        work()
    }
}
