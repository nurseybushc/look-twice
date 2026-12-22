import Foundation
import LookTwiceCore
import Testing

/// The app's half of the gates. `.github/rules/test_gates.py` tests the half that writes the file.
@Suite struct GateValuesTests {
    /// What `gates.py values` prints with every gate open. Its own tests compare it with this same file.
    private static let everyGateOpen = URL(filePath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../.github/rules/every-gate-open.json").standardizedFileURL

    private static func gates(from file: Data, iOS: Int = 27) throws -> Gates {
        let url = FileManager.default.temporaryDirectory.appending(component: "gates-\(UUID().uuidString).json")
        try file.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return Gates(builtIn: url, iOS: iOS)
    }

    /// What the app makes of a file in which only these gates are open.
    private static func gates(open: [String: Any], iOS: Int = 27) throws -> Gates {
        let closed: [String: Any] = [
            "format": 1, "realDeletes": false, "levels": [String: Double](), "faceBandWidth": NSNull(),
            "onlyHere": false, "utilityList": false, "rawQueueing": [Int](), "burstQueueing": [Int](),
            "copyJobs": false,
        ]
        return try gates(from: JSONSerialization.data(withJSONObject: closed.merging(open) { $1 }), iOS: iOS)
    }

    @Test func everyValueTheBuildWritesArrives() {
        var expected = Gates()
        expected.realDeletes = true
        expected.levels = [.strict: 0.31, .standard: 0.42, .relaxed: 0.53]
        expected.faceBandWidth = 0.15
        expected.onlyHere = true
        expected.utilityList = true
        expected.rawQueueing = true
        expected.burstQueueing = true
        expected.copyJobs = true
        #expect(Gates(builtIn: Self.everyGateOpen, iOS: 27) == expected)
    }

    private static let switches: [(String, WritableKeyPath<Gates, Bool> & Sendable)] = [
        ("realDeletes", \.realDeletes), ("onlyHere", \.onlyHere), ("utilityList", \.utilityList),
        ("copyJobs", \.copyJobs),
    ]

    @Test(arguments: switches)
    func aGateOpensNothingButItself(name: String, gate: WritableKeyPath<Gates, Bool> & Sendable) throws {
        var expected = Gates()
        expected[keyPath: gate] = true
        #expect(try Self.gates(open: [name: true]) == expected)
    }

    @Test(arguments: [(18, true, false), (26, false, true), (27, true, false), (28, false, false)])
    func rawAndBurstOpenOnlyOnTheVersionThatWasTested(iOS: Int, raw: Bool, burst: Bool) throws {
        var expected = Gates()
        expected.rawQueueing = raw
        expected.burstQueueing = burst
        #expect(try Self.gates(open: ["rawQueueing": [18, 27], "burstQueueing": [26]], iOS: iOS) == expected)
    }

    @Test func aMissingFileClosesEveryGate() {
        #expect(Gates(builtIn: nil, iOS: 27) == .allClosed)
        #expect(Gates(builtIn: URL(filePath: "/nowhere/Gates.json"), iOS: 27) == .allClosed)
    }

    @Test(arguments: ["", "{", "[]", "null", "{}", #"{"format": 1, "realDeletes": true}"#])
    func aDamagedFileClosesEveryGate(text: String) throws {
        #expect(try Self.gates(from: Data(text.utf8)) == .allClosed)
    }

    @Test(arguments: [
        (#""format": 1"#, #""format": 2"#),
        (#""strict""#, #""strictest""#),
        ("0.31", "0"),
        ("0.31", "-0.31"),
        ("0.31", #""0.31""#),
        ("0.15", "0"),
        (#""realDeletes": true"#, #""realDeletes": 1"#),
    ])
    func aFileTheBuildCouldNotHaveWrittenClosesEveryGate(old: String, new: String) throws {
        let text = try String(contentsOf: Self.everyGateOpen, encoding: .utf8)
        try #require(text.contains(old))
        #expect(try Self.gates(from: Data(text.replacingOccurrences(of: old, with: new).utf8)) == .allClosed)
    }
}
