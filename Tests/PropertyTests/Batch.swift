import DriverKit
import Foundation
import LookTwiceCore

/// What came of many random sequences.
struct Batch: CustomStringConvertible {
    /// How often each event happened, and how often one was refused for each reason.
    private(set) var events: [String: Int] = [:]
    private(set) var refusals: [String: Int] = [:]
    private(set) var sequences = 0
    /// The sequences in which a request was sent.
    private(set) var sending = 0
    /// For each fault, how many sequences have it and the first of them.
    private(set) var faults: [Fault: Found] = [:]
    typealias Found = (count: Int, seed: Int, play: Play)

    /// Plays one sequence for each seed.
    static func play(_ seeds: Range<Int>, off: Set<ContractRule> = []) async throws -> Batch {
        try await sharedOut(Array(seeds)) { seeds in
            var batch = Batch()
            for seed in seeds { batch.add(try await .random(seed, off: off), seed) }
            return batch
        }.reduce(into: Batch()) { $0.add($1) }
    }

    private mutating func add(_ play: Play, _ seed: Int) {
        sequences += 1
        if play.steps.contains(where: { $0.app?.sent != nil }) { sending += 1 }
        for step in play.steps {
            if step.isRefused {
                refusals[String(step.outcome.dropFirst("refused: ".count)), default: 0] += 1
            } else if let verb = step.event?.first?.text {
                events[verb, default: 0] += 1
            }
        }
        for fault in Set(play.faults.joined()) { note(fault, (1, seed, play)) }
    }

    private mutating func add(_ other: Batch) {
        events.merge(other.events, uniquingKeysWith: +)
        refusals.merge(other.refusals, uniquingKeysWith: +)
        sequences += other.sequences
        sending += other.sending
        for (fault, found) in other.faults { note(fault, found) }
    }

    private mutating func note(_ fault: Fault, _ new: Found) {
        let known = faults[fault] ?? (0, .max, new.play)
        let first = new.seed < known.seed ? new : known
        faults[fault] = (known.count + new.count, first.seed, first.play)
    }

    var description: String {
        func list(_ counts: [String: Int]) -> String {
            counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " | ")
        }
        return """
            \(sequences) sequences, \(sending) of them with a request
              events: \(list(events))
              refusals: \(list(refusals))
              faults: \(list(Dictionary(uniqueKeysWithValues: faults.map { ($0.key.rawValue, $0.value.count) })))
            """
    }
}

extension Play {
    /// A sequence of 25 events, the same one for the same seed.
    static func random(_ seed: Int, off: Set<ContractRule> = []) async throws -> Play {
        var generator = Generator(seed: seed)
        var play = try await Play(generator.scenario(), off: off)
        for _ in 0..<25 {
            try await play.play(generator.event(after: play.steps.last!, in: play.run.world.library))
        }
        await play.run.end()
        return play
    }
}

/// Gives each core an equal share of the work.
func sharedOut<Element: Sendable, Part: Sendable>(
    _ elements: [Element], _ work: @escaping @Sendable ([Element]) async throws -> Part
) async throws -> [Part] {
    let workers = ProcessInfo.processInfo.activeProcessorCount
    return try await withThrowingTaskGroup(of: Part.self) { group in
        for worker in 0..<workers {
            group.addTask {
                try await work(stride(from: worker, to: elements.count, by: workers).map { elements[$0] })
            }
        }
        return try await group.reduce(into: []) { $0.append($1) }
    }
}
