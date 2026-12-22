import Foundation
import LookTwiceCore
import LookTwiceFake

/// A whole engine on fakes. Everything but the engine outlives a launch, as it does on a device.
public final class EngineBench: Sendable {
    public let library = FakeLibrary()
    public let exporter: FakeExporter
    public let analyzer = FakeAnalyzer()
    public let store = MemoryStore()
    public let attempts = MemoryJournal()
    public let copyStorage = MemoryJournal()
    public let clock = TestClock()
    public let workspace = FileManager.default.temporaryDirectory.appending(component: "bench-\(UUID().uuidString)")

    public init() { exporter = FakeExporter(library) }

    /// What an engine on this bench runs on. A test can replace any of it before the launch.
    public func parts(gates: Gates = .open, rules: ContractRules = ContractRules()) -> ReviewEngine.Parts {
        var parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: exporter, files: library, analyzer: analyzer,
            store: store, attemptJournal: attempts, copyJournal: copyStorage, gates: gates, workspace: workspace)
        parts.now = { self.clock.now }
        parts.rules = rules
        parts.calendar = Calendar(identifier: .gregorian)
        parts.calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return parts
    }

    public func launch(gates: Gates = .open, rules: ContractRules = ContractRules()) async throws -> ReviewEngine {
        try await launch(parts(gates: gates, rules: rules))
    }

    public func launch(_ parts: ReviewEngine.Parts) async throws -> ReviewEngine {
        let engine = try await ReviewEngine(parts)
        await engine.start()
        await engine.finishWork()
        return engine
    }
}

extension ReviewEngine {
    /// Hands over every notice the fake library has kept back.
    public func deliver(_ library: FakeLibrary, for item: ItemID? = nil) async {
        for notice in library.takeNotices(for: item) { await libraryChanged(notice) }
        await finishWork()
    }
}
