import DriverKit
import Testing

/// Every ordering of what can happen to one copy and its original, judged after every step.
@Suite struct EveryOrdering {
    enum Event: CaseIterable {
        case saved, checked, queueOriginal, queueCopy, editCopy, editOriginal, deleteCopy, freeze, confirm
    }

    struct Family: CustomStringConvertible, Sendable {
        /// The copy comes from a job that is killed right after saving it, and is checked at the next launch. If not,
        /// it turns up in the library, as after a lost store, and is checked again.
        let isFromJob: Bool
        /// The original is queued as replaced by its copy, and not by a plain Delete.
        let isReplaced: Bool
        let isLate: Bool

        static let all = [true, false].flatMap { job in
            [true, false].flatMap { replaced in
                [true, false].map { Family(isFromJob: job, isReplaced: replaced, isLate: $0) }
            }
        }
        var description: String {
            [
                isFromJob ? "from a job" : "rebuilt", isReplaced ? "replacing its original" : "beside its original",
                isLate ? "with late notices" : "with notices on time",
            ].joined(separator: ", ")
        }
    }

    /// What came of some orderings.
    private struct Tally {
        var count = 0, sent = 0
        /// How often the original went and its copy was lost afterwards.
        var losses = 0
        var faulty: [Play] = []
        /// The user has to be told of such a loss, and only once.
        var mistold: [Play] = []
    }

    @Test(arguments: Family.all)
    func noneBreaksARule(_ family: Family) async throws {
        let parts = try await sharedOut(family.orderings) { orderings in
            var part = Tally()
            for ordering in orderings {
                let confirm = ordering.firstIndex(of: .confirm)!
                // The answer comes at once, or after any of the events that are left.
                for place in confirm..<ordering.count {
                    // The kill after a save has taken the prompt with it.
                    if family.isFromJob, ordering[place - 1] == .saved { break }
                    let play = try await family.play(ordering, answerAfter: place)
                    let isLost = family.isLost(in: play)
                    part.count += 1
                    if isLost { part.losses += 1 }
                    if !play.faults.allSatisfy(\.isEmpty) { part.faulty.append(play) }
                    if play.steps.map(\.timesToldOfAMissingItem).reduce(0, +) != (isLost ? 1 : 0) {
                        part.mistold.append(play)
                    }
                    // Without a request there is nothing to answer.
                    guard play.steps.contains(where: { $0.app?.sent != nil }) else { break }
                    part.sent += 1
                }
            }
            return part
        }
        let count = parts.map(\.count).reduce(0, +), sent = parts.map(\.sent).reduce(0, +)
        let losses = parts.map(\.losses).reduce(0, +)
        print("\(family): \(count) orderings, \(sent) with a request, \(losses) with a loss")
        #expect(sent > 0 && (losses > 0) == family.isReplaced)
        for play in parts.flatMap(\.faulty).prefix(3) {
            let fault = play.faults.joined().min()!
            Issue.record("\(fault.rawValue)\n\(await play.shrunk(to: fault).script)")
        }
        for play in parts.flatMap(\.mistold).prefix(3) { Issue.record("The loss was not told once\n\(play.script)") }
    }
}

extension EveryOrdering.Family {
    typealias Event = EveryOrdering.Event

    /// Every ordering, except those that differ only in where an event stands that does nothing there. An event that
    /// can do nothing any more is left out.
    var orderings: [[Event]] { orderings(after: []) }

    private func orderings(after events: [Event]) -> [[Event]] {
        let next = Event.allCases.filter { !events.contains($0) && does($0, after: events) }
        return next.isEmpty ? [events] : next.flatMap { orderings(after: events + [$0]) }
    }

    /// Whether an event can do anything at this point.
    private func does(_ event: Event, after events: [Event]) -> Bool {
        let isSaved = events.contains(.saved), isChecked = events.contains(.checked)
        let isGone = events.contains(.deleteCopy), isKilled = isFromJob && isSaved && !isChecked
        return switch event {
        case .saved, .editOriginal: true
        case .checked: isSaved && (isFromJob || !isGone)
        case .editCopy: isSaved && !isGone
        case .deleteCopy: isSaved
        case .queueOriginal: isReplaced ? isChecked && !isGone : !isKilled
        // With a late notice the app learns here that the copy is gone.
        case .queueCopy: isSaved && !isKilled && (!isGone || isLate)
        case .freeze: !isKilled
        case .confirm: events.contains(.freeze) && !isKilled
        }
    }

    /// Whether the copy that the original was replaced by is gone too.
    fileprivate func isLost(in play: Play) -> Bool {
        isReplaced && play.steps.contains { $0.app?.sent == ["v"] }
            && play.steps.dropLast(Self.lastLook.count).last?.library == []
    }

    /// The user looks at the queue once more and sends whatever it offers.
    private static let lastLook: [[JSON]] = [["freeze", ["v", "c", "copy-1"]], ["confirm"], ["prompt", "success"]]

    func play(_ ordering: [Event], answerAfter place: Int) async throws -> Play {
        var play = try await Play(["items": [["id": "v", "kind": "video"]]])
        for (index, event) in ordering.enumerated() {
            try await play.play(script(event))
            if index == place { try await play.play(["prompt", "success"]) }
        }
        if isLate { try await play.play(["deliver"]) }
        // One more look, which has nothing new to tell.
        try await play.play(["foreground"])
        if isReplaced { for event in Self.lastLook { try await play.play(event) } }
        await play.run.end()
        return play
    }

    private func script(_ event: Event) -> [JSON] {
        let copy: JSON = isFromJob ? "copy-1" : "c", late: [JSON] = isLate ? ["late"] : []
        return switch event {
        case .saved:
            isFromJob
                ? ["copy_killed", "v", "1080", "saved"]
                : ["add", ["id": copy, "kind": "video", "name": "looktwice-copy--v.MOV.mov"]] + late
        case .checked: isFromJob ? ["launch"] : ["check_again", copy]
        case .queueOriginal: isReplaced ? ["queue_original", copy, "override"] : ["delete", "v", "override"]
        case .queueCopy: ["delete", copy, "override"]
        case .editCopy: ["edit", copy] + late
        case .editOriginal: ["edit", "v"] + late
        case .deleteCopy: ["remove", copy] + late
        case .freeze: ["freeze", ["v", copy]]
        case .confirm: ["confirm"]
        }
    }
}
