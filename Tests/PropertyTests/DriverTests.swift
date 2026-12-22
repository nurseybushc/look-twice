import DriverKit
import Foundation
import Testing

/// The driver by itself: how it reads scripts, and that nothing but the script decides what comes out.
@Suite struct DriverTests {
    /// Half of the sequences run beside each other, so that they get in each other's way if they can.
    @Test func aScriptGivesTheSameTraceAgain() async throws {
        _ = try await sharedOut(Array(0..<500)) { seeds in
            for seed in seeds {
                let play = try await Play.random(seed)
                #expect(try await trace(of: Script(text: play.script.description)) == play.steps)
            }
        }
    }

    @Test(arguments: [
        "", "events", "[]", #"{"event": []}"#, #"{"off": ["S8"]}"#, #"{"scenario": {"access": "some"}}"#,
        #"{"scenario": {"gates": {"levels": {"loose": 1}}}}"#, #"{"scenario": {"items": [{"look": 0}]}}"#,
        #"{"scenario": {"items": [{"id": "a"}, {"id": "a"}]}}"#, #"{"scenario": {"items": [{"id": "copy-1"}]}}"#,
        #"{"scenario": {"items": [{"id": "a", "favourite": true}]}}"#, #"{"events": ["kill"]}"#, #"{"events": [[]]}"#,
        #"{"events": [["fly"]]}"#, #"{"events": [["delete"]]}"#, #"{"events": [["wait", "long"]]}"#,
        #"{"events": [["prompt", "yes"]]}"#, #"{"events": [["kill", "now"]]}"#,
        #"{"scenario": {"items": [{"id": "a", "favorite": true}]}, "events": [["delete", "a", "overide"]]}"#,
    ])
    func aLineThatIsNoScriptGivesAnError(line: String) async throws {
        let answer = try JSON(text: await answer(to: line))
        #expect(answer["error"]?.text?.isEmpty == false && answer["trace"] == nil)
    }

    #if os(macOS)
    private final class Here {}

    /// The program answers line by line, in the order of the lines, and goes on after one it cannot read.
    @Test func theProgramAnswersEveryLine() async throws {
        var lines = ["{"]
        for seed in 0..<60 { lines.insert(try await Play.random(seed).script.description, at: seed / 2) }
        var expected = ""
        for line in lines { expected += await answer(to: line) + "\n" }

        let scripts = FileManager.default.temporaryDirectory.appending(path: "scripts-\(UUID().uuidString).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: scripts)
        defer { try? FileManager.default.removeItem(at: scripts) }
        let program = Process(), output = Pipe()
        program.executableURL = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "driver")
        program.standardInput = try FileHandle(forReadingFrom: scripts)
        program.standardOutput = output
        try program.run()
        let answers = try output.fileHandleForReading.readToEnd().map { String(decoding: $0, as: UTF8.self) }
        program.waitUntilExit()
        #expect(answers == expected && program.terminationStatus == 0)
    }
    #endif
}
