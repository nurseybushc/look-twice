import Foundation

/// What a person has to put right before anything can be judged.
struct Faults: Error {
    let messages: [String]
    init(_ messages: [String]) { self.messages = messages }
}

/// The folder in which a person keeps both sets.
struct EvaluationFolder {
    /// Each is a folder with its labels and its measurement.
    enum Part: String, CaseIterable {
        case tuning
        case heldOut = "held-out"
    }

    let url: URL

    /// The labels of a set, once nothing is wrong with them.
    func labels(of part: Part) throws -> [Label] {
        let file = file("labels.csv", of: part)
        let table = LabelTable(String(decoding: try read(file), as: UTF8.self))
        var mistakes = table.mistakes
        if part == .heldOut { mistakes += table.labels.mistakes(against: try labels(of: .tuning)) }
        try refuse(mistakes, in: file)
        return table.labels
    }

    /// A set whose labels and measurement fit each other.
    func photoSet(_ part: Part) throws -> PhotoSet {
        let labels = try labels(of: part)
        let file = file("measurement.json", of: part)
        let measured: MeasuredSet
        do {
            measured = try JSONDecoder().decode(MeasuredSet.self, from: read(file))
        } catch let error as DecodingError {
            throw Faults(["\(file.path): error: this is not what the device test attaches: \(error)"])
        }
        try refuse(labels.mistakes(against: measured), in: self.file("labels.csv", of: part))
        return PhotoSet(labels: labels, measured: measured)
    }

    /// The numbers a person froze after tuning.
    func frozen() throws -> Settings {
        let file = url.appending(path: "frozen.json")
        let settings = try Settings(json: read(file), from: file.path)
        guard !settings.levels.isEmpty, settings.levels[.standard] == nil || settings.usefulnessFloor != nil else {
            throw Faults(["\(file.path): error: it takes a level at least, and for standard its usefulnessFloor"])
        }
        return settings
    }

    /// Judges the held-out set at the numbers of every level that is open now, and fails when one no longer passes.
    /// - Parameter values: what `Gates/gates.py values` prints.
    func judgeAgain(_ values: Data) async throws -> [Verdict] {
        var settings = try Settings(json: values, from: "Gates/gates.py values")
        if settings.levels.isEmpty { return [] }
        if settings.levels[.standard] != nil {
            // The app has no use for the floor, so it is in the gate's file alone.
            let gate = url.appending(path: "../Gates/level-standard.json").standardizedFileURL
            settings.usefulnessFloor = try JSONDecoder().decode(Floor.self, from: read(gate)).usefulnessFloor
        }
        let verdicts = try await photoSet(.heldOut).levelVerdicts(settings)
        guard verdicts.allSatisfy(\.passes) else {
            throw Faults(verdicts.map(\.description) + ["An open level no longer passes its test. Close its gate."])
        }
        return verdicts
    }

    private struct Floor: Decodable { let usefulnessFloor: Double }

    func has(_ name: String, of part: Part) -> Bool {
        FileManager.default.fileExists(atPath: file(name, of: part).path)
    }

    private func file(_ name: String, of part: Part) -> URL { url.appending(components: part.rawValue, name) }

    private func read(_ file: URL) throws -> Data {
        do {
            return try Data(contentsOf: file)
        } catch {
            throw Faults(["\(file.path): error: this file cannot be read. Evaluation/README.md says how to make it"])
        }
    }

    private func refuse(_ mistakes: [Mistake], in file: URL) throws {
        guard mistakes.isEmpty else {
            throw Faults(mistakes.map { "\(file.path):\($0.line): error: \($0.text)" })
        }
    }
}

extension Settings {
    init(json: Data, from source: String) throws {
        do {
            self = try JSONDecoder().decode(Self.self, from: json)
        } catch {
            throw Faults(["\(source): error: \(error)"])
        }
        let numbers = Array(levels.values) + [faceBandWidth, usefulnessFloor].compactMap(\.self)
        guard numbers.allSatisfy({ $0 > 0 }) else { throw Faults(["\(source): error: every number is above zero"]) }
    }
}
