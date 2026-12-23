import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

/// Passes that are cut short, start over, or cannot do their work.
@Suite struct ResumingTests {
    let bench = SimilarityBench(gates: .withUtilityList)

    /// 60 photos in one long run with a few that cannot be read, a lone one, and a burst: more than two reports.
    private func fill(_ bench: SimilarityBench) async {
        var random = SeededGenerator(seed: 7)
        for number in 0..<60 {
            await bench.put(.photo(.p(number), at: Double(number)), look: Double.random(in: 0..<0.4, using: &random))
        }
        for number in [9, 10, 41] { bench.analyzer.set(skip: .noLocalPreview, for: .p(number)) }
        await bench.put(.photo("lone", at: 9000), look: 0)
        for number in 0..<3 { await bench.put(.burst(ItemID("burst\(number)"), "b", at: 5000)) }
    }

    /// Cancels a pass at this request. Each of the 61 photos is answered once the next one has been asked for, so the
    /// two under way are always next to each other.
    private func cutInOrder(_ bench: SimilarityBench, at cut: Int) async {
        await bench.pass(cutAt: cut) { number, made in made < min(number + StartingValues.analysisWidth - 1, 61) }
    }

    /// Cancels the pass at every request in turn. The next pass goes on from there, and at most the photos
    /// near the cut are read twice.
    @Test func aCancelledPassLosesNothing() async throws {
        await fill(bench)
        await bench.pass()
        try await bench.check()
        let printed = bench.analyzer.fake.printed.count
        let scored = bench.analyzer.fake.scored.count
        let expected = await Set(bench.groups)
        #expect(printed == 61 && scored == 57 + 1 + 3)

        for cut in 1...(printed + scored) {
            let bench = SimilarityBench(gates: .withUtilityList)
            await fill(bench)
            await cutInOrder(bench, at: cut)
            await bench.pass()
            #expect(await Set(bench.groups) == expected, "cut at \(cut)")
            try await bench.check("cut at \(cut)")
            let window = 2 * StartingValues.neighborLimit + StartingValues.analysisWidth
            #expect(bench.analyzer.fake.printed.count <= printed + window, "cut at \(cut)")
            #expect(bench.analyzer.fake.scored.count <= scored + StartingValues.analysisWidth, "cut at \(cut)")
        }
    }

    /// While one photo takes long, the pass goes on beside it. When it is cancelled then, only the photos near the
    /// two that were under way are read twice.
    @Test(arguments: [(15, 16), (15, 25), (15, 31), (15, 39), (0, 30)])
    func aSlowPhotoCostsItsNeighborsAlone(slow: Int, last: Int) async throws {
        for number in 0..<40 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        await bench.pass(cutAt: last + 1) { [analyzer = bench.analyzer] number, _ in
            analyzer.asked[number - 1] == .p(slow)
        }
        let before = Set(bench.analyzer.fake.printed)
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        try await bench.check()
        let near = (0..<40).filter { number in
            [slow, last].contains { abs($0 - number) <= StartingValues.neighborLimit }
        }
        #expect(before.intersection(bench.analyzer.fake.printed).isSubset(of: near.map { ItemID.p($0) }))
        #expect(Set(bench.analyzer.fake.printed).count == bench.analyzer.fake.printed.count)
    }

    /// The app is killed instead, so all that is left is what was stored and reported.
    @Test(arguments: [1, 30, 49, 50, 51, 60, 80, 99, 100, 101, 110])
    func aKilledPassLosesAtMostOneReport(cut: Int) async throws {
        await fill(bench)
        await cutInOrder(bench, at: cut)
        await bench.relaunch()
        await bench.pass()
        try await bench.check()
        // Fifty requests lie between two reports. Two more can be under way, the neighbors of the first photo
        // left are read again, and so are the three that failed.
        let again = 50 + StartingValues.analysisWidth + 2 * StartingValues.neighborLimit + 3
        #expect(bench.analyzer.fake.printed.count + bench.analyzer.fake.scored.count <= 61 + 61 + again)
    }

    /// A new pass can start while Vision still works for the old one, which then must not report any more.
    @Test func aNewerPassTakesOver() async throws {
        for number in 0..<30 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        let isOpen = Mutex(false)
        bench.analyzer.onRequest { number in
            guard number == 5 else { return }
            _ = await eventually { isOpen.withLock { $0 } }
        }
        async let old: Void = bench.pass()
        try #require(await eventually { bench.analyzer.requests >= 5 })
        // The photo is edited while its old content is being compared.
        await bench.put(.photo(.p(3), at: 3), look: 50)
        async let new: Void = bench.pass()
        await new
        try await bench.check()
        let (rows, groups, reports) = await (bench.rows, bench.groups, bench.reports)
        isOpen.withLock { $0 = true }
        await old
        #expect(await (bench.rows, bench.groups, bench.reports) == (rows, groups, reports))
        #expect(await !bench.groups.contains { $0.members.contains(.p(3)) })
    }

    @Test func aRelaunchReadsAndScoresNothingAgain() async throws {
        await fill(bench)
        for number in [9, 10, 41] { bench.analyzer.set(skip: nil, for: .p(number)) }
        await bench.pass()
        let (groups, reports) = await (bench.groups, bench.reports)
        bench.analyzer.fake.resetCounts()
        await bench.relaunch()
        await bench.pass()
        #expect(bench.analyzer.fake.printed.isEmpty && bench.analyzer.fake.scored.isEmpty)
        #expect(await (bench.groups, bench.reports) == (groups, reports))
        try await bench.check()
    }

    /// Without a preview a photo is tried once per launch. Its neighbors are not read for it.
    @Test(arguments: [AnalysisSkip.noLocalPreview, .failed])
    func aPhotoThatCannotBeReadIsTriedOncePerLaunch(skip: AnalysisSkip) async throws {
        for number in 0..<30 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        for number in [4, 15, 16] { bench.analyzer.set(skip: skip, for: .p(number)) }
        await bench.pass()
        try await bench.check()
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        #expect(bench.analyzer.fake.printed.isEmpty)
        for _ in 0..<2 {
            bench.analyzer.fake.resetCounts()
            await bench.relaunch()
            await bench.pass()
            await bench.pass()
            #expect(bench.analyzer.fake.printed.sorted() == [.p(4), .p(15), .p(16)])
            try await bench.check()
        }
        bench.analyzer.set(skip: nil, for: .p(15))
        await bench.relaunch()
        await bench.pass()
        #expect(await bench.rows[.p(15)]?.analysis == .analyzed)
        // With new content it is another photo, and is tried at once.
        bench.analyzer.set(skip: nil, for: .p(4))
        await bench.put(.photo(.p(4), at: 4), look: 0)
        await bench.pass()
        #expect(await bench.rows[.p(4)]?.analysis == .analyzed)
        try await bench.check()
    }

    /// iOS moved the original of a photo to iCloud after it had been compared.
    @Test func aPhotoThatStopsBeingReadableLeavesItsGroup() async throws {
        for number in 0..<14 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        await bench.pass()
        bench.analyzer.set(skip: .noLocalPreview, for: .p(5))
        await bench.put(.photo("new", at: 5.5), look: 0)
        await bench.pass()
        #expect(await bench.rows[.p(5)]?.analysis == .skipped(.noLocalPreview))
        try await bench.check()
    }

    @Test func anEditedPhotoIsComparedAgain() async throws {
        for id in ["a", "b", "c"] as [ItemID] { await bench.put(.photo(id), look: 0) }
        await bench.pass()
        bench.analyzer.fake.resetCounts()
        await bench.put(.photo("b"), look: 9)
        await bench.pass()
        #expect(await bench.members == [["a", "c"]])
        #expect(bench.analyzer.fake.scored == ["b"])
        // The same after a relaunch, when only the store knows the old distances.
        await bench.relaunch()
        await bench.put(.photo("b"), look: 0)
        await bench.pass()
        #expect(await bench.members == [["a", "b", "c"]])
        try await bench.check()
    }

    /// Distances of another revision mean nothing, so everything is read again and no group stays listed.
    @Test func aNewRevisionStartsOver() async throws {
        for number in 0..<5 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        await bench.pass()
        let newer = FakeAnalyzer(revision: 3)
        for number in 0..<5 { newer.set(look: number < 3 ? 0 : 1, for: .p(number)) }
        await bench.relaunch(as: newer)
        await bench.pass()
        #expect(await bench.members == [[.p(0), .p(1), .p(2)], [.p(3), .p(4)]])
        #expect(await bench.lists.first == [])
        #expect(await bench.groups.allSatisfy { $0.revision == 3 })
        #expect(newer.printed.count == 5)
        #expect(try bench.store.distances().allSatisfy { $0.revision == 3 })
    }

    // MARK: A store that fails

    /// A distance that is not stored would be missing after a relaunch, so its photos are not called analyzed.
    @Test func whatIsNotSavedIsNotReported() async throws {
        for number in 0..<20 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        bench.store.fail()
        await bench.pass()
        #expect(await bench.members.count == 2, "grouping does not need the store")
        #expect(await bench.rows.values.allSatisfy { $0.analysis == .pending })
        bench.store.fail(false)
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        #expect(bench.analyzer.fake.printed.isEmpty)
        try await bench.check()
    }

    /// The old distances of an edited photo cannot be erased. They must not count after a relaunch.
    @Test func distancesThatCouldNotBeErasedDoNotCount() async throws {
        for id in ["a", "b"] as [ItemID] { await bench.put(.photo(id), look: 0) }
        await bench.pass()
        bench.store.fail()
        await bench.put(.photo("b"), look: 9)
        await bench.pass()
        #expect(await bench.members == [])
        await bench.relaunch()
        bench.store.fail(false)
        await bench.pass()
        #expect(await bench.members == [])
        try await bench.check()
    }

    // MARK: Forgetting

    @Test func whatIsOutOfReachIsErased() async throws {
        for number in 0..<20 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        await bench.pass()
        await bench.relaunch()
        let kept = Set((0..<8).map { ItemID.p($0) })
        await bench.forget(except: kept)
        let left = try bench.store.distances()
        #expect(left.count == 28 && left.allSatisfy { kept.contains($0.pair.first) && kept.contains($0.pair.second) })
        for number in 8..<20 { await bench.remove(.p(number)) }
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        #expect(bench.analyzer.fake.printed.isEmpty)
        try await bench.check()
    }

    @Test func afterForgettingEverythingIsReadAgain() async throws {
        for id in ["a", "b"] as [ItemID] { await bench.put(.photo(id), look: 0) }
        await bench.pass()
        try bench.store.erase()
        await bench.forget()
        // The index has forgotten them too, and finds them as they were.
        for id in ["a", "b"] as [ItemID] { await bench.change(id) { ($0.analysis, $0.faceCount) = (.pending, nil) } }
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        #expect(bench.analyzer.fake.printed.sorted() == ["a", "b"] && bench.analyzer.fake.scored.sorted() == ["a", "b"])
        try await bench.check()
    }

    // MARK: Load

    @Test func atMostTwoRequestsRunAtOnce() async throws {
        await fill(bench)
        bench.analyzer.onRequest { _ in for _ in 0..<5 { await Task.yield() } }
        await bench.pass()
        #expect(bench.analyzer.widest == StartingValues.analysisWidth)
    }

    /// Low Power Mode, heat or the background stop the scan. A request cut off by that says nothing about
    /// the photo, so it is made again.
    @Test func aPauseHoldsRequestsBackAndFailsNoPhoto() async throws {
        let conditions = Conditions()
        let bench = SimilarityBench(conditions: conditions)
        for number in 0..<12 { await bench.put(.photo(.p(number), at: Double(number)), look: 0) }
        bench.analyzer.set(skip: .failed, for: .p(6))
        bench.analyzer.onRequest { [analyzer = bench.analyzer] number in
            // Once, when the photo that fails for now is asked about.
            guard analyzer.asked.firstIndex(of: .p(6)) == number - 1 else { return }
            conditions.isOn.send(false)
            Task {
                for _ in 0..<200 { await Task.yield() }
                #expect(analyzer.requests <= number + 1, "a request started during the pause")
                analyzer.set(skip: nil, for: .p(6))
                conditions.isOn.send(true)
            }
        }
        await bench.pass()
        #expect(await bench.members == [(0..<11).map { .p($0) }])
        try await bench.check()
    }
}

extension Gates {
    static var withUtilityList: Gates {
        var gates = Gates.levelsOnly
        gates.utilityList = true
        return gates
    }
}
