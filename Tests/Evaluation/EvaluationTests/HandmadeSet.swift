import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake

@testable import evaluate

/// A set of photos made up by a test. The code that a test device runs measures it, with the fake analyzer in place of
/// Vision, so two photos are as far apart as their looks.
struct HandmadeSet {
    private(set) var items: [LibraryItem] = []
    private(set) var labels: [Label] = []
    let analyzer = FakeAnalyzer()

    /// - Parameters:
    ///   - counted: the faces a person counts, where they differ from those the scores hold.
    ///   - change: makes it another kind of photo.
    mutating func add(
        _ file: String, at second: Double, look: Double, lookAlikes: String? = nil, scene: String = "a tree",
        isKeeper: Bool = false, counted: Int?? = .none, isUtility: Bool = false,
        scores: ImageScores = ImageScores(aesthetics: 0), _ change: (inout LibraryItem) -> Void = { _ in }
    ) {
        // On a device the identifier has nothing to do with the name.
        var item = LibraryItem.photo(ItemID("\(items.count)"), at: second, name: file)
        change(&item)
        items.append(item)
        analyzer.set(look: look, for: item.id)
        analyzer.set(scores, for: item.id)
        labels.append(
            Label(
                line: labels.count + 2, file: file, session: "one", scene: scene, lookAlikes: lookAlikes,
                isKeeper: isKeeper, faces: counted ?? scores.faces.count, isUtility: isUtility))
    }

    /// Adds sets of look-alikes, each far from the others in time and looks.
    mutating func addLookAlikes(_ sets: Int, of size: Int) {
        for set in 0..<sets {
            for photo in 0..<size {
                add(
                    "\(set)-\(photo)", at: Double(1000 * set + photo), look: Double(1000 * set),
                    lookAlikes: "\(set)", scene: "\(set)")
            }
        }
    }

    /// What the device would attach, read back.
    func measurement() async throws -> MeasuredSet {
        let measured = await MeasuredSet(of: items.shuffled(), with: analyzer, device: "iPhone0,0", iOS: "0.0.0")
        return try JSONDecoder().decode(MeasuredSet.self, from: JSONEncoder().encode(measured))
    }

    func measured() async throws -> PhotoSet { PhotoSet(labels: labels, measured: try await measurement()) }
}

extension HandmadeSet {
    static let seeds: Range<UInt64> = 0..<60
    /// From under the smallest step between two looks to over a third of them.
    static let thresholds = [0.05, 0.15, 0.35]

    /// Runs of photos in which every kind of photo, skip and tie comes up. The names are the identifiers, so the app
    /// breaks a tie in the same way.
    static func random(_ seed: UInt64) -> HandmadeSet {
        var random = SeededGenerator(seed: seed)
        var set = HandmadeSet()
        var second = 0.0
        for number in 0..<Int.random(in: 20...120, using: &random) {
            second += [0, 0.5, 2, 8, 30, 90].randomElement(using: &random)!
            let faces = Bool.random(using: &random) ? [Double.random(in: 0...1, using: &random)] : []
            let kind = Int.random(in: 0..<30, using: &random)
            set.add(
                "\(number)", at: second, look: Double(Int.random(in: 0...8, using: &random)) / 10,
                scores: ImageScores(aesthetics: Double(Int.random(in: -2...2, using: &random)) / 2, faces: faces)
            ) { item in
                switch kind {
                case 0: item.isFavorite = true
                case 1: item.isEdited = true
                case 2: item.files[0].isRAW = true
                case 3: item.traits = .screenshot
                case 4: item.capturedAt = nil
                case 5, 6: item.burst = "burst"
                case 7...14: item.pixelWidth /= 2
                default: break
                }
            }
            if kind == 15 { set.analyzer.set(skip: .noLocalPreview, for: ItemID("\(number)")) }
        }
        return set
    }
}

/// The same numbers for the same seed.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
