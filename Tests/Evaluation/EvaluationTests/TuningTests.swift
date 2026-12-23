import LookTwiceCore
import Testing

@testable import evaluate

@Suite struct TuningTests {
    /// A series of a hundred again. The more photos each one is compared with, the larger the groups.
    @Test func theTablesSayWhatEachSettingWouldGive() async throws {
        var set = HandmadeSet()
        for number in 100..<200 {
            set.add(
                "\(number)", at: Double(number) * 5, look: 0, lookAlikes: "series", isKeeper: number % 11 == 1,
                scores: ImageScores(aesthetics: Double(number), faces: [number % 11 == 1 ? 0.95 : 0.85]))
        }
        let rows = try await set.measured().tuning().split(separator: "\n").map { line in
            line.split(separator: "  ").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let results = rows.filter { $0.first == "0.001" }
        try #require(results.count == 3)
        #expect(results[0] == ["0.001", "9 of 9", "71.69%", "0", "90 of 99", "90.91%", "495 of 4950"])

        let limits = [(5, 60), (10, 60), (15, 60), (20, 60), (25, 60), (30, 60), (10, 30), (10, 90), (10, 120)]
        #expect(rows.contains(["threshold"] + (limits + [(10, 150), (10, 180)]).map { "\($0) in \($1) s" }))
        // Five photos more make 16 groups of six and one of four. A minute has room for twelve, half of one for six.
        #expect(results[1] == [
            "0.001", "83.8% 0", "90.9% 0", "92.9% 0", "92.9% 0", "92.9% 0", "92.9% 0", "85.9% 0", "90.9% 0", "90.9% 0",
            "90.9% 0", "90.9% 0",
        ])

        // The person chose the first photo of each group. The better face is in it, and the better picture in the last.
        #expect(results[2].prefix(4) == ["0.001", "0 of 9", "9 of 9", "9 of 9"])
        #expect(results[2].count == 12)
    }

    @Test func eachThresholdLetsAnotherTwentiethOfTheLookAlikesMatch() async throws {
        var set = HandmadeSet()
        for pair in 1...100 {
            for look in [0, Double(pair) / 1000] {
                set.add("\(pair)-\(look)", at: Double(pair * 1000), look: look, lookAlikes: "\(pair)")
            }
            // Strangers stand closer, and nobody tunes by them.
            set.add("\(pair)", at: Double(pair * 1000), look: -0.0001)
        }
        let measured = try await set.measured()
        let matching = measured.thresholds.map { threshold in
            measured.measured.photos.flatMap { photo in
                photo.distances.filter { $0.value < threshold && measured.isCorrect([photo.id, ItemID($0.key)]) }
            }.count
        }
        #expect(matching == (1...20).map { $0 * 5 })
    }
}
