import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Every ordering of what can happen to a pair between the end of its copy job and the answer of iOS, for
/// safety rule 7 and copy rules 4 and 5. What is judged is what reached Photos, and what the library held then.
@Suite struct PairOrderings {
    enum Event: CaseIterable {
        case queueOriginal, queueCopy, editCopy, editOriginal, deleteCopy
        case freeze, confirm, answer
    }

    @Test(arguments: [true, false])
    func noneSendsAnOriginalWithoutItsCopy(noticesAreLate: Bool) async throws {
        var reports = 0, sent = 0
        for events in Self.orderings(of: Event.allCases[...]) {
            let run = try await Run(noticesAreLate)
            try await run.play(events)
            for harm in await run.harm { Issue.record("\(harm) after \(events)") }
            sent += run.bench.library.requests.count
            reports += await run.reports
        }
        // The orderings that do send, and do lose the copy afterwards, are among them.
        #expect(sent > 0 && reports > 0)
    }

    /// The list is frozen, then confirmed, then answered. Everything else can come anywhere.
    private static func orderings(of events: ArraySlice<Event>) -> [[Event]] {
        guard !events.isEmpty else { return [[]] }
        let ordered: [Event] = [.freeze, .confirm, .answer]
        return events.indices.flatMap { index -> [[Event]] in
            let next = events[index]
            let earlier = ordered.firstIndex(of: next).map { ordered[..<$0] } ?? []
            if events.contains(where: earlier.contains) { return [] }
            var rest = events
            rest.remove(at: index)
            return orderings(of: ArraySlice(rest)).map { [next] + $0 }
        }
    }

    private actor Run {
        let bench = QueueBench()
        let queue: DeleteQueue
        let copy: ItemID
        let noticesAreLate: Bool
        var harm: [String] = []
        /// How often the user was told that the copy is missing.
        var reports = 0
        private var list: Snapshot?
        /// The other half of the request that is open.
        private var locked: ItemID?

        init(_ noticesAreLate: Bool) async throws {
            self.noticesAreLate = noticesAreLate
            (queue, _, copy) = try await bench.launchWithCopy()
        }

        func play(_ events: [Event]) async throws {
            let confirm = events.firstIndex(of: .confirm)!, answer = events.firstIndex(of: .answer)!
            for event in events[..<confirm] { await happen(event) }
            if let list {
                await send(list, during: events[(confirm + 1)..<answer])
            } else {
                for event in events[(confirm + 1)..<answer] { await happen(event) }
            }
            for event in events[(answer + 1)...] { await happen(event) }

            // Told on the result screen, or later on Home, and never twice.
            let copyIsMissed = bench.library.requests == [["video"]] && !bench.library.keeps(copy)
            for _ in 1...2 {
                let notices = await queue.missingSupports()
                reports += notices.count
                await queue.reported(notices)
            }
            if reports != (copyIsMissed ? 1 : 0) { harm.append("The missing copy was told \(reports) times") }

            // The user looks at the queue once more and sends whatever it offers.
            await queue.deliver(bench.library)
            if let list = await queue.openReview(of: ["video", copy]).list { await send(list, during: []) }
        }

        /// Confirms a list. What comes before the answer happens while the prompt is up, if there is one.
        private func send(_ list: Snapshot, during events: ArraySlice<Event>) async {
            bench.library.onPrompt { items in
                await self.judge(items)
                for event in events { await self.happen(event) }
                return .delete
            }
            let answer = await queue.confirm(list.id)
            locked = nil
            reports += answer.summary?.missingSupports ?? 0
            if answer.summary == nil { for event in events { await happen(event) } }
        }

        /// The only way the original gets here is as replaced by its copy, so the copy has to be as it was checked.
        private func judge(_ items: [ItemID]) {
            if items.count > 1 { harm.append("Both halves were in one batch") }
            locked = items == ["video"] ? copy : "video"
            guard items.contains("video") else { return }
            if bench.library[copy].map({ $0.item.isEdited }) ?? true { harm.append("The copy was not intact") }
            if bench.library["video"]?.item.isEdited == true { harm.append("The original was edited since its copy") }
        }

        private func happen(_ event: Event) async {
            switch event {
            case .queueOriginal: _ = try? await queue.deleteOriginal(replacedBy: copy, overriding: true)
            case .queueCopy: _ = try? await queue.delete(copy, from: .copies, overriding: true)
            case .editCopy: bench.library.edit(copy)
            case .editOriginal: bench.library.edit("video")
            case .deleteCopy: bench.library.remove([copy])
            case .freeze: list = await queue.openReview(of: ["video", copy]).list
            case .confirm, .answer: break
            }
            if !noticesAreLate { await queue.deliver(bench.library) }
            if queue["video"] != nil, queue[copy] != nil { harm.append("Both halves were queued") }
            if let locked, queue[locked] != nil { harm.append("The other half of an open request was queued") }
        }
    }
}
