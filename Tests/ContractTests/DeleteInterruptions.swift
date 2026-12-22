import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// A list on its way from the queue to Photos, with something happening just before each single call the app
/// makes: a change to a photo, a keeper, an original or a copy that no notice tells of, or a kill.
@Suite struct DeleteInterruptions {
    /// What the list holds, and what each delete in it rests on.
    private static let list: [ItemID] = ["other", "video", "edited"]
    enum Target: ItemID, CaseIterable {
        case other, keeper, video, copy = "copy-1", edited

        /// The photo that must stay when this one changes.
        var photo: ItemID {
            switch self {
            case .other, .keeper: "other"
            case .video, .copy: "video"
            case .edited: "edited"
            }
        }
    }

    /// The last look is the last time the app reads the library before the attempt is written down. Whatever has
    /// changed by then is not sent, and neither is what rests on it.
    @Test(arguments: Target.allCases, [Change.removed, .hidden, .edited, .favorited])
    func aChangeBeforeTheLastLookIsNeverSentPast(target: Target, change: Change) async throws {
        var stopped = 0
        for index in 0... {
            let (outside, queue) = try await Self.launch()
            outside.before(.number(index)) { change.happen(to: target.rawValue, in: outside.bench.library) }
            if let list = await queue.openReview(of: Self.list).list { _ = await queue.confirm(list.id) }
            guard let call = outside.interrupted else { break }
            guard index <= outside.lastLook else { continue }
            #expect(
                !outside.bench.library.requests.joined().contains(target.photo),
                "\(target), \(change) before call \(index), \(call)")
            stopped += 1
        }
        #expect(stopped > 0)
    }

    /// After a kill anywhere the next launch sends nothing, keeps every decision whose photo is there, says how
    /// the attempt was left, and calls nothing removed.
    @Test(arguments: [true, false])
    func aKillAnywhereLosesNoDecisionAndSendsNothingTwice(isAllowed: Bool) async throws {
        var wasOpen = 0
        for index in 0... {
            let (outside, queue) = try await Self.launch()
            let bench = outside.bench, before = queue.updates.value.decisions
            bench.library.onPrompt { _ in isAllowed ? .delete : .dontAllow }
            outside.before(.number(index)) { outside.kill() }
            if let list = await queue.openReview(of: Self.list).list { _ = await queue.confirm(list.id) }
            guard let call = outside.interrupted else { break }
            let place: Comment = "before call \(index), \(call)"
            let requests = bench.library.requests
            let isOpen = bench.attempts.entries.contains { $0.starts(with: Array(#"{"opened"#.utf8)) }

            let engine = try await bench.launch()
            #expect(requests == [] || requests == [Self.list], place)
            #expect(bench.library.requests == requests, place)
            let left = Self.list.filter { bench.library.keeps($0) }
            #expect(left.isEmpty || left == Self.list, place)
            for id in Self.list {
                #expect(engine.queue[id] == (left.isEmpty ? nil : before[id]), place)
                #expect(!bench.attempts.names(id), place)
            }
            #expect(engine.settled.map(\.outcome) == (isOpen ? [.unanswered] : []), place)
            for summary in engine.settled {
                #expect((summary.removed, summary.present) == (0, left.count), place)
                #expect(summary.notCheckable == Self.list.count - left.count, place)
                wasOpen += 1
            }
            #expect(engine.queue.updates.value.locks == .open, place)
        }
        #expect(wasOpen > 0)
    }

    // MARK: Steps

    /// `other` is queued against its keeper, `video` as replaced by its copy, and `edited` by an override.
    private static func launch() async throws -> (Outside, DeleteQueue) {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        for (second, id) in (["keeper", "other", "edited"] as [ItemID]).enumerated() {
            bench.library.add(.photo(id, at: Double(100 + second)))
        }
        bench.library.edit("edited")
        bench.lookAlike(["keeper", "other"])
        bench.library.holdNotices()
        let engine = try await outside.launch(), queue = engine.queue
        _ = try await engine.copies.make(.video1080, of: "video")
        try await queue.deleteOriginal(replacedBy: "copy-1")
        await queue.update(groups: [.of("keeper", "other")])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "other").id)
        try await queue.delete("edited", from: .months, overriding: .all)
        _ = bench.library.takeNotices()
        outside.startCounting()
        return (outside, queue)
    }
}
