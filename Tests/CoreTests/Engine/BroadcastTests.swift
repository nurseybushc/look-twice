import LookTwiceCore
import Testing

/// The latest value of something, for readers that come and go.
@Suite(.timeLimit(.minutes(1))) struct BroadcastTests {
    /// A screen that closes ends its reader, and a value can be on its way to that one in the same moment.
    @Test func aReaderCanEndWhileAValueIsSentToIt() async {
        let source = Broadcast(0)
        for _ in 0..<2_000 {
            let (begun, hasBegun) = AsyncStream.makeStream(of: Void.self)
            let reader = Task { for await _ in source.values() { hasBegun.yield() } }
            for await _ in begun { break }
            async let sent: Void = Task.detached { for value in 1...20 { source.send(value) } }.value
            async let ended: Void = Task.detached { reader.cancel() }.value
            _ = await (sent, ended, reader.value)
        }
    }

    @Test func theNewestValueComesLast() async {
        let source = Broadcast(0)
        let reader = Task {
            for await value in source.values() where value == -1 { return true }
            return false
        }
        await withTaskGroup(of: Void.self) { group in
            for value in 1...100 { group.addTask { source.send(value) } }
        }
        source.send(-1)
        #expect(await reader.value)
    }
}
