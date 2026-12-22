import LookTwiceCore
import Testing

@testable import evaluate

/// What a person can get wrong in a table of labels, and on which line it is reported.
@Suite struct LabelTests {
    /// Photos of two sessions, with three sets of look-alikes.
    private static let table = """
        file,session,scene,look-alikes,keeper,faces,utility
        a1.HEIC,park,oak,A,yes,2,
        a2.HEIC,park,oak,A,,1,
        b1.HEIC,park,pond,B,,,
        b2.HEIC,park,pond,B,,,
        c1.HEIC,home,cake,C,,0,no
        c2.HEIC,home,cake,C,yes,0,
        d.HEIC,home,receipt,,,,yes
        """

    @Test func aTableSaysWhatAPersonPutThere() {
        let table = LabelTable(Self.table)
        #expect(table.mistakes == [])
        #expect(table.labels.map(\.file) == ["a1", "a2", "b1", "b2", "c1", "c2", "d"].map { $0 + ".HEIC" })
        #expect(table.labels.map(\.line) == Array(2...8))
        #expect(table.labels.map(\.lookAlikes) == ["A", "A", "B", "B", "C", "C", nil])
        #expect(table.labels.filter(\.isKeeper).map(\.line) == [2, 7])
        #expect(table.labels.map(\.faces) == [2, 1, nil, nil, 0, 0, nil])
        #expect(table.labels.filter(\.isUtility).map(\.line) == [8])
    }

    @Test(arguments: [
        ("a2.HEIC", "a1.HEIC", 3, "a1.HEIC is on line 2 already"),
        ("c1.HEIC,home", "c1.HEIC,park", 7, "the look-alikes C span two sessions: park on line 6, home here"),
        ("a2.HEIC,park,oak", "a2.HEIC,park,elm", 3, "the look-alikes A span two scenes: oak on line 2, elm here"),
        ("a2.HEIC,park,oak,A,", "a2.HEIC,park,oak,A,yes", 3, "the look-alikes A have a keeper on line 2"),
        ("receipt,,", "receipt,,yes", 8, "a keeper belongs to look-alikes, and this photo to none"),
        ("receipt,,", "receipt,D,", 8, "no other photo belongs to the look-alikes D"),
        ("a1.HEIC", "", 2, "file is empty"),
        ("d.HEIC,home", "d.HEIC,", 8, "session is empty"),
        ("receipt", "", 8, "scene is empty"),
        ("A,yes", "A,x", 2, "keeper is yes or empty, and not x"),
        (",,yes", ",,maybe", 8, "utility is yes or empty, and not maybe"),
        ("yes,2", "yes,two", 2, "faces is a number or empty, and not two"),
        ("yes,2", "yes,-2", 2, "faces is a number or empty, and not -2"),
        ("scene", "place", 1, "there is no column called scene"),
    ])
    func everyMistakeIsFoundOnItsLine(old: String, new: String, line: Int, text: String) throws {
        let range = try #require(Self.table.range(of: old))
        let table = Self.table.replacingCharacters(in: range, with: new)
        #expect(LabelTable(table).mistakes == [Mistake(line: line, text: text)])
    }

    @Test func aTableWithoutPhotosIsAMistake() {
        let header = String(Self.table.prefix { $0 != "\n" })
        #expect(LabelTable(header).mistakes == [Mistake(line: 1, text: "there is no photo in this table")])
        #expect(LabelTable("").mistakes.count == 7)
    }

    /// Numbers writes semicolons where a comma separates decimals, and Excel a mark in front.
    @Test func aTableCanComeFromAnyProgram() {
        let semicolons = "\u{FEFF}" + Self.table.replacing(",", with: ";").replacing("\n", with: "\r\n")
        #expect(LabelTable(semicolons).labels == LabelTable(Self.table).labels)

        let quoted = Self.table.replacing("receipt", with: "\"a receipt, folded; \"\"paid\"\"\"") + "\n,,,,,,\n\n"
        #expect(LabelTable(quoted).mistakes == [])
        #expect(LabelTable(quoted).labels.last?.scene == "a receipt, folded; paid")

        // A text editor may leave out what is empty at the end of a line, and a person may add notes.
        let ragged = Self.table.replacing("utility\n", with: "utility,notes\n").replacing(",,,\n", with: "\n")
            .replacing(",A,,1,\n", with: ",A,,1,,the wind blew\n")
        #expect(LabelTable(ragged).labels == LabelTable(Self.table).labels)
    }

    @Test func noSessionIsInBothSets() {
        let labels = LabelTable(Self.table).labels
        #expect(labels.mistakes(against: labels.filter { $0.session == "home" })
            == [Mistake(line: 6, text: "the session home is in the tuning set too")])
        #expect(labels.mistakes(against: []) == [])
    }

    @Test func labelsAndMeasurementNameTheSamePhotos() async throws {
        var set = HandmadeSet()
        set.add("a", at: 0, look: 0, lookAlikes: "A")
        set.add("b", at: 1, look: 0, lookAlikes: "A")
        set.add("c", at: 2, look: 0)
        let measured = try await set.measurement()
        #expect(set.labels.mistakes(against: measured) == [])
        #expect(Array(set.labels.dropLast()).mistakes(against: measured)
            == [Mistake(line: 1, text: "c was measured and is not in this table")])
        set.add("d", at: 3, look: 0)
        #expect(set.labels.mistakes(against: measured) == [Mistake(line: 5, text: "d was not measured")])
    }

    /// A burst is a group at every level, so labels on it would count for a level that had no part in it.
    @Test func thePhotosOfABurstAreNobodysLookAlikes() async throws {
        var set = HandmadeSet()
        set.add("a", at: 0, look: 0, lookAlikes: "A") { $0.burst = "burst" }
        set.add("b", at: 1, look: 0, lookAlikes: "A")
        set.add("c", at: 2, look: 0) { $0.burst = "burst" }
        let mistakes = set.labels.mistakes(against: try await set.measurement())
        #expect(mistakes == [Mistake(line: 2, text: "a is part of a burst, so its look-alikes stay empty")])
    }
}
