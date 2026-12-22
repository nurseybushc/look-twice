import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// One photo changes in a long run, at every position. Everything else has to come out as if the whole
/// library had been grouped from scratch, at the price of a few photos.
@Suite struct RegroupingTests {
    private static let length = 34
    let bench = SimilarityBench()

    /// A run of photos of which about half match a neighbor, with a run before it and one after it.
    private func fill(seed: UInt64 = 1) async {
        var random = Seeded(seed)
        for number in 0..<Self.length {
            await bench.put(.photo(.p(number), at: 1000 + Double(number)), look: Double.random(in: 0..<0.5, using: &random))
        }
        for number in 0..<4 {
            await bench.put(.photo(.p(100 + number), at: Double(number)), look: 0)
            await bench.put(.photo(.p(200 + number), at: 2000 + Double(number)), look: 0)
        }
        await bench.pass()
        bench.analyzer.fake.resetCounts()
    }

    /// Groups that end before the photo, and those of other runs, are the same ones as before.
    private func expectUntouched(_ before: [PhotoGroup], outside changed: ClosedRange<Int>, sourceLocation: SourceLocation = #_sourceLocation) async {
        let after = await bench.groups
        for group in before {
            let places = group.members.map { Int($0.rawValue.drop { !$0.isNumber })! }
            guard places.allSatisfy({ $0 >= 100 || $0 < changed.lowerBound - 10 }) else { continue }
            #expect(after.contains(group), sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: 0..<length)
    func addingOnePhotoReadsAtMost21(place: Int) async throws {
        await fill()
        let before = await bench.groups
        await bench.put(.photo("new", at: 1000 + Double(place) + 0.5), look: 0.25)
        await bench.pass()
        #expect(bench.analyzer.fake.printed.count <= 21)
        await expectUntouched(before, outside: place...place)
        try await bench.check()
    }

    @Test(arguments: 0..<length)
    func removingOnePhotoReadsAtMost20(place: Int) async throws {
        await fill()
        let before = await bench.groups
        await bench.remove(.p(place))
        await bench.pass()
        #expect(bench.analyzer.fake.printed.count <= 20)
        await expectUntouched(before, outside: place...place)
        try await bench.check()
    }

    @Test(arguments: 0..<length)
    func changingOnePhotoReadsAtMost21(place: Int) async throws {
        await fill()
        let before = await bench.groups
        var edited = LibraryItem.photo(.p(place), at: 1000 + Double(place))
        edited.isEdited = true
        await bench.put(edited, look: 0.1)
        await bench.pass()
        #expect(bench.analyzer.fake.printed.count <= 21)
        #expect(bench.analyzer.fake.printed.contains(.p(place)))
        await expectUntouched(before, outside: place...place)
        try await bench.check()
    }

    @Test(arguments: 0..<length, [0.5, 1009.5, 1020.5, 2001.5, 5000])
    func movingOnePhotoReadsAtMost41(place: Int, seconds: Double) async throws {
        await fill()
        await bench.change(.p(place)) { $0.capturedAt = LibraryItem.photo("x", at: seconds).capturedAt }
        await bench.pass()
        #expect(bench.analyzer.fake.printed.count <= 41)
        try await bench.check()
    }

    @Test func aPassAfterNothingChangedReadsNothingAndReportsNothing() async throws {
        await fill()
        let reports = await bench.reports
        await bench.pass()
        #expect(bench.analyzer.fake.printed.isEmpty && bench.analyzer.fake.scored.isEmpty)
        #expect(await bench.reports == reports)
    }

    /// A moved photo is in a group with photos of another run now. In between it must not be in two.
    @Test func aGroupThatIsTornApartIsReplacedInOneStep() async throws {
        for number in 0..<4 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        await bench.put(.photo("far", at: 5000), look: 0)
        await bench.pass()
        #expect(await bench.members == [(0..<4).map { .p($0) }])
        await bench.change(.p(3)) { $0.capturedAt = LibraryItem.photo("x", at: 5001).capturedAt }
        await bench.pass()
        #expect(await bench.members == [["far", .p(3)], [.p(0), .p(1), .p(2)]])
        #expect(await bench.lists.count == 1)
        try await bench.check()
    }
}

/// The same numbers on every run.
struct Seeded: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
