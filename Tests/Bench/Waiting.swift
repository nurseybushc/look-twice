/// Whether this comes to hold within ten seconds. Where something waits that should not, the test fails and does not
/// hang.
public func eventually(_ holds: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + .seconds(10)
    while !holds(), .now < end {
        // In a task that was cancelled the sleep returns at once.
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(10))
    }
    return holds()
}
