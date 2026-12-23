import Foundation
import LookTwiceCore
import Testing

@testable import evaluate

/// The files a person makes, and what CI does with them once a level is open.
@Suite final class FolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(component: "evaluation-\(UUID().uuidString)")
    private var folder: EvaluationFolder { EvaluationFolder(url: root.appending(path: "Evaluation")) }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func write(_ text: String, to path: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func write(_ set: HandmadeSet, to part: String, session: String) async throws {
        let rows = set.labels.map { label in
            [
                label.file, session, label.scene, label.lookAlikes ?? "", label.isKeeper ? "yes" : "",
                label.faces.map(String.init) ?? "", label.isUtility ? "yes" : "",
            ].joined(separator: ",")
        }
        try write(
            (["file,session,scene,look-alikes,keeper,faces,utility"] + rows).joined(separator: "\n"),
            to: "Evaluation/\(part)/labels.csv")
        let measured = try await JSONEncoder().encode(set.measurement())
        try write(String(decoding: measured, as: UTF8.self), to: "Evaluation/\(part)/measurement.json")
    }

    /// Both sets, with groups that are right at every threshold under 9. Standard's gate asks for a floor.
    private func fill(floor: Double = 1) async throws {
        var set = HandmadeSet()
        set.addLookAlikes(59, of: 3)
        try await write(set, to: "tuning", session: "park")
        // A cat that looks a little like the first tree.
        set.add("cat", at: 4, look: 9, scene: "a cat")
        try await write(set, to: "held-out", session: "home")
        try write(#"{"threshold": 0.42, "usefulnessFloor": \#(floor)}"#, to: "Gates/level-standard.json")
    }

    /// What `gates.py values` prints with these levels open.
    private func values(_ levels: String) -> Data {
        Data(#"{"format": 1, "levels": {\#(levels)}, "faceBandWidth": null, "onlyHere": false}"#.utf8)
    }

    private func messages(_ work: () async throws -> Void) async -> String {
        do {
            try await work()
            return ""
        } catch {
            return (error as? Faults)?.messages.joined(separator: "\n") ?? "\(error)"
        }
    }

    // MARK: Judging again

    @Test func withEveryGateClosedThereIsNothingToJudge() async throws {
        #expect(try await folder.judgeAgain(values("")).isEmpty)
    }

    /// The same file that the tests of the gates and of the app read.
    @Test func everyOpenLevelIsJudgedAtTheNumbersOfItsGate() async throws {
        try await fill()
        let fixture = URL(filePath: #filePath).appending(path: "../../../../.github/rules/every-gate-open.json")
        let verdicts = try await folder.judgeAgain(Data(contentsOf: fixture.standardizedFileURL))
        #expect(verdicts.map(\.gate) == ["level-strict", "level-standard", "level-relaxed"])
    }

    @Test func aLevelThatNoLongerPassesFailsTheCheck() async throws {
        try await fill()
        // Only Standard has a floor, and its gate is closed.
        try write("{}", to: "Gates/level-standard.json")
        let text = await messages { _ = try await folder.judgeAgain(values(#""strict": 0.3, "relaxed": 10"#)) }
        #expect(text.contains("level-strict passes."))
        #expect(text.contains("level-relaxed does not pass: too many of its groups are wrong, a group mixes scenes."))
        #expect(text.hasSuffix("Close its gate."))
    }

    @Test(arguments: [(1, true), (1.01, false)])
    func standardIsHeldToTheFloorInItsGate(floor: Double, passes: Bool) async throws {
        try await fill(floor: floor)
        let messages = await messages { _ = try await folder.judgeAgain(values(#""standard": 0.42"#)) }
        #expect(messages.isEmpty == passes)
        #expect(messages.contains("it surfaces less than its usefulness floor") == !passes)
    }

    @Test(arguments: [
        "Evaluation/held-out/labels.csv", "Evaluation/held-out/measurement.json", "Evaluation/tuning/labels.csv",
        "Gates/level-standard.json",
    ])
    func anOpenGateWithoutOneOfItsFilesFails(path: String) async throws {
        try await fill()
        try FileManager.default.removeItem(at: root.appending(path: path))
        let messages = await messages { _ = try await folder.judgeAgain(values(#""standard": 0.42"#)) }
        #expect(messages.contains("\(path): error: this file cannot be read"))
    }

    @Test(arguments: ["", "{}", #"{"levels": {"strictest": 0.3}}"#, #"{"levels": {"strict": 0}}"#])
    func valuesThatCannotBeReadAreNoReasonToPass(text: String) async throws {
        try await fill()
        let messages = await messages { _ = try await folder.judgeAgain(Data(text.utf8)) }
        #expect(messages.hasPrefix("Gates/gates.py values: error: "))
    }

    // MARK: Reading

    @Test func everyMistakeIsReportedWithItsFileAndLine() async throws {
        try await fill()
        let labels = root.appending(path: "Evaluation/held-out/labels.csv").path
        let table = try String(contentsOfFile: labels, encoding: .utf8)
        try write(table.replacing("\n0-1,home", with: "\n0-1,park"), to: "Evaluation/held-out/labels.csv")
        #expect(await messages { _ = try folder.labels(of: .heldOut) } == """
            \(labels):3: error: the look-alikes 0 span two sessions: home on line 2, park here
            \(labels):3: error: the session park is in the tuning set too
            """)
        try write(table + "\nlate,home,a tree,,,,", to: "Evaluation/held-out/labels.csv")
        #expect(await messages { _ = try folder.photoSet(.heldOut) } == "\(labels):180: error: late was not measured")
    }

    @Test func aDamagedMeasurementIsReported() async throws {
        try await fill()
        try write("{}", to: "Evaluation/tuning/measurement.json")
        #expect(await messages { _ = try folder.photoSet(.tuning) }.contains("tuning/measurement.json: error: "))
    }

    /// The app has come to compare more photos than the device did, for example.
    @Test func aDistanceThatIsMissingIsNoReasonToSplitAGroup() async throws {
        try await fill()
        let path = "Evaluation/held-out/measurement.json"
        let whole = try String(contentsOf: root.appending(path: path), encoding: .utf8)
        try write(whole.replacing(#""7-2":0"#, with: #""8-2":0"#), to: path)
        let set = try folder.photoSet(.heldOut)
        #expect(await messages { _ = try await set.groups(under: 0.1) }.contains("than were measured"))
    }

    @Test(arguments: [
        (#"{"levels": {"strict": 0.3}, "faceBandWidth": 0.2}"#, true),
        (#"{"levels": {"standard": 0.3}, "usefulnessFloor": 0.2}"#, true),
        (#"{"levels": {"standard": 0.3}}"#, false),
        (#"{"levels": {}}"#, false),
        (#"{"levels": {"strict": 0.3}, "faceBandWidth": 0}"#, false),
    ])
    func frozenNumbersHaveToBeWhole(text: String, areWhole: Bool) async throws {
        try write(text, to: "Evaluation/frozen.json")
        #expect(await messages { _ = try folder.frozen() }.isEmpty == areWhole)
    }
}
