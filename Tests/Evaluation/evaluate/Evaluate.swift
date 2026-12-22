import Foundation
import LookTwiceCore

@main struct Evaluate {
    private static let usage = """
        evaluate labels    finds mistakes in the labels of both sets
        evaluate tune      prints what thresholds, limits and band widths would give on the tuning set
        evaluate judge     judges the numbers in frozen.json on the held-out set
        evaluate check     judges every open grouping level again, for CI

        Evaluation/README.md tells a person when to run which.
        """

    /// Where the repository is that this file belongs to.
    private static let root = URL(filePath: #filePath).appending(path: "../../../..").standardizedFileURL
    static let folder = EvaluationFolder(url: root.appending(path: "Evaluation"))

    static func main() async {
        do {
            switch CommandLine.arguments.dropFirst() {
            case ["labels"]: try lookAtLabels()
            case ["tune"]: print(try await folder.photoSet(.tuning).tuning())
            case ["judge"]: try await judge()
            case ["check"]: try await check()
            default: throw Faults([usage])
            }
        } catch {
            let messages = (error as? Faults)?.messages ?? ["\(error)"]
            FileHandle.standardError.write(Data((messages.joined(separator: "\n") + "\n").utf8))
            exit(1)
        }
    }

    /// A set has labels before it is measured, and the tuning set comes first.
    private static func lookAtLabels() throws {
        for part in EvaluationFolder.Part.allCases {
            guard folder.has("labels.csv", of: part) else { return print("\(part.rawValue): no labels.csv yet.") }
            let isMeasured = folder.has("measurement.json", of: part)
            let labels = try isMeasured ? Array(folder.photoSet(part).labels.values) : folder.labels(of: part)
            print(
                """
                \(part.rawValue): \(labels.count) photos from \(Set(labels.map(\.session)).count) sessions, with \
                \(Set(labels.compactMap(\.lookAlikes)).count) sets of look-alikes. \
                \(isMeasured ? "They fit the measurement" : "They are not measured yet").
                """)
        }
    }

    /// Prints what a gate's file has to say about its test, for each gate this set can speak for.
    private static func judge() async throws {
        guard try output(of: "git", "status", "--porcelain").isEmpty else {
            throw Faults(["Commit everything first. The result names the commit it was judged at."])
        }
        let settings = try folder.frozen()
        let set = try folder.photoSet(.heldOut)
        let commit = try output(of: "git", "rev-parse", "HEAD")
        let hash = try output(of: "python3", "Gates/gates.py", "hash", "Evaluation/held-out")
        print(
            """
            "test": "evaluate judge at commit \(commit) on the held-out set \(hash): \(settings)",
            "device": "\(set.measured.device)",
            "iOS": "\(set.measured.iOS)",

            """)
        for verdict in try await set.levelVerdicts(settings) + set.otherVerdicts(settings) { print(verdict) }
        print("These sessions have now been judged. Other numbers need fresh ones.")
    }

    private static func check() async throws {
        let verdicts = try await folder.judgeAgain(Data(output(of: "python3", "Gates/gates.py", "values").utf8))
        if verdicts.isEmpty { print("No grouping level is open, so there is nothing to judge again.") }
        for verdict in verdicts { print(verdict) }
        guard verdicts.allSatisfy(\.passes) else {
            throw Faults(["An open level no longer passes its test. Close its gate."])
        }
    }

    /// What a command prints when it runs at the root of the repository.
    private static func output(of command: String...) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = command
        process.currentDirectoryURL = root
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let printed = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Faults(["\(command.joined(separator: " ")) ended with an error."])
        }
        return String(decoding: printed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
