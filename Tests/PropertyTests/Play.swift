import DriverKit
import LookTwiceCore

/// A run that the judge watches. It writes down its script, so whatever fails can be played again.
struct Play {
    let scenario: JSON
    let off: Set<ContractRule>
    let run: Run
    private(set) var events: [[JSON]] = []
    private(set) var steps: [Step]
    /// What was wrong with each step.
    private(set) var faults: [Set<Fault>] = [[]]
    private var judge: Judge

    init(_ scenario: JSON, off: Set<ContractRule> = []) async throws {
        self.scenario = scenario
        self.off = off
        var script = try Script(["scenario": scenario])
        script.off = off
        run = Run(script)
        steps = [try await run.start()]
        judge = Judge(script.scenario, steps[0], in: run.world.library)
    }

    mutating func play(_ event: [JSON]) async throws {
        let step = try await run.play(event)
        events.append(event)
        steps.append(step)
        faults.append(judge.judge(step, in: run.world.library))
    }

    /// Plays a script to its end, or up to the step that has this fault.
    static func whole(_ script: JSON, until fault: Fault? = nil) async throws -> Play {
        var play = try await Play(script["scenario"] ?? [:], off: try Script(script).off)
        do {
            for event in try Script(script).events {
                try await play.play(event)
                if let fault, play.faults.last?.contains(fault) == true { break }
            }
        } catch {
            await play.run.end()
            throw error
        }
        await play.run.end()
        return play
    }

    /// The line that makes the driver play the same.
    var script: JSON {
        var script: [String: JSON] = ["scenario": scenario, "events": .array(events.map(JSON.array))]
        if !off.isEmpty { script["off"] = .array(off.map(\.rawValue).sorted().map(JSON.string)) }
        return .object(script)
    }

    /// Leaves out of the script whatever this fault does not need.
    func shrunk(to fault: Fault) async -> Play {
        var smallest = self
        func isEnough(_ script: JSON) async -> Bool {
            guard let play = try? await Play.whole(script, until: fault), play.faults.last?.contains(fault) == true,
                play.script != smallest.script
            else { return false }
            smallest = play
            return true
        }
        _ = await isEnough(script)
        // Whole stretches first, then single words.
        var length = smallest.events.count / 2
        while length > 0 {
            var start = 0
            while start < smallest.events.count {
                var events = smallest.events
                events.removeSubrange(start..<min(start + length, events.count))
                let shorter: JSON = [
                    "scenario": scenario, "events": .array(events.map(JSON.array)), "off": script["off"] ?? [],
                ]
                if await !isEnough(shorter) { start += length }
            }
            length /= 2
        }
        search: while true {
            for script in smallest.script.smaller where await isEnough(script) { continue search }
            return smallest
        }
    }
}

// MARK: - JSON as it is written

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    public init(stringLiteral text: String) { self = .string(text) }
    public init(integerLiteral number: Int) { self = .number(Double(number)) }
    public init(floatLiteral number: Double) { self = .number(number) }
}
extension JSON: ExpressibleByBooleanLiteral, ExpressibleByNilLiteral {
    public init(booleanLiteral isTrue: Bool) { self = .bool(isTrue) }
    public init(nilLiteral: ()) { self = .null }
}
extension JSON: ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(arrayLiteral values: JSON...) { self = .array(values) }
    public init(dictionaryLiteral fields: (String, JSON)...) {
        self = .object(Dictionary(uniqueKeysWithValues: fields))
    }
}

extension JSON {
    var text: String? { if case .string(let text) = self { text } else { nil } }
    subscript(field: String) -> JSON? { if case .object(let fields) = self { fields[field] } else { nil } }

    /// This value with one thing left out, in every way there is.
    var smaller: [JSON] {
        switch self {
        case .array(let values):
            func replacing(_ index: Int, with new: [JSON]) -> JSON {
                .array(values[..<index] + new + values[(index + 1)...])
            }
            return values.indices.map { replacing($0, with: []) }
                + values.indices.flatMap { index in values[index].smaller.map { replacing(index, with: [$0]) } }
        case .object(let fields):
            let without = fields.keys.sorted().map { name in fields.filter { $0.key != name } }
            let within = fields.keys.sorted().flatMap { name in
                fields[name]!.smaller.map { value in fields.merging([name: value]) { $1 } }
            }
            return (without + within).map(JSON.object)
        default: return []
        }
    }
}
