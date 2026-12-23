import LookTwiceCore
import LookTwiceFake
import Synchronization

/// One set of photos: what a person says about each, and what a test device saw in it.
struct PhotoSet {
    /// A photo goes by the name of its file, on every device the same.
    let labels: [ItemID: Label]
    let measured: MeasuredSet
    /// What the app's index would hold after a scan.
    let rows: [ItemID: AssetRow]

    /// - Parameter labels: one for each measured photo.
    init(labels: [Label], measured: MeasuredSet) {
        self.labels = Dictionary(uniqueKeysWithValues: labels.map { (ItemID($0.file), $0) })
        self.measured = measured
        rows = Dictionary(uniqueKeysWithValues: measured.photos.map { ($0.id, $0.row) })
    }

    /// The groups of look-alikes the app would show, formed and ranked by its own engine.
    func groups(under threshold: Double, faceBandWidth: Double? = nil) async throws -> [PhotoGroup] {
        var gates = Gates()
        gates.levels = [.standard: threshold]
        gates.faceBandWidth = faceBandWidth
        let store = MemoryStore()
        try store.save(
            distances: measured.photos.flatMap { photo in
                photo.distances.map {
                    PairDistance(
                        pair: ItemPair(photo.id, ItemID($0.key)), distance: $0.value, revision: measured.revision)
                }
            })
        let engine = SimilarityEngine(analyzer: Replay(self), store: store, gates: gates)
        let reported = Mutex(AnalysisUpdate())
        await engine.update(.init(rows: rows, pairs: CopyPairs(), level: .standard, groups: [])) { update in
            reported.withLock {
                $0.findings.merge(update.findings) { _, new in new }
                $0.groups = update.groups ?? $0.groups
            }
        }
        let update = reported.withLock { $0 }
        // With every distance it needs in the store, the engine never looks at a photo that was read on the device.
        if let photo = measured.photos.first(where: { $0.skip == nil && update.findings[$0.id]?.analysis != nil }) {
            throw Faults(["the app compares \(photo.file) with more photos than were measured. Measure this set again"])
        }
        return (update.groups ?? []).filter { !$0.isBurst }
    }

    /// The groups the app would form with other limits. Its own are constants, so the engine cannot be asked. Whoever
    /// uses this compares it with the engine at the app's own limits first.
    func groups(under threshold: Double, neighbors: Int, seconds: Double) -> [[ItemID]] {
        let photos = measured.photos.filter { $0.skip == nil }
        func isNear(_ earlier: Int, _ later: Int) -> Bool {
            later - earlier <= neighbors && photos[later].seconds(after: photos[earlier]) <= seconds
        }
        var groups: [[Int]] = []
        for place in photos.indices {
            let home = groups.indices.reversed().prefix { isNear(groups[$0][0], place) }.first { group in
                groups[group].allSatisfy { photos[$0].distances[photos[place].file] ?? .infinity < threshold }
            }
            if let home { groups[home].append(place) } else { groups.append([place]) }
        }
        return groups.filter { $0.count > 1 }.map { $0.map { photos[$0].id } }
    }
}

/// Gives the engine the scores and the skips of the device. The distances are in its store.
private struct Replay: ImageAnalyzer {
    let featurePrintRevision: Int
    private let photos: [ItemID: MeasuredSet.Photo]

    init(_ set: PhotoSet) {
        featurePrintRevision = set.measured.revision
        photos = Dictionary(uniqueKeysWithValues: set.measured.photos.map { ($0.id, $0) })
    }

    func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        throw photos[item]?.skip ?? .failed
    }

    func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores {
        guard let scores = photos[item]?.scores else { throw .failed }
        return scores
    }
}

extension MeasuredSet.Photo {
    var id: ItemID { ItemID(file) }

    var item: LibraryItem {
        LibraryItem(
            id: id, capturedAt: capturedAt, pixelWidth: width, pixelHeight: height, isFavorite: isFavorite,
            isEdited: isEdited, burst: burst, isBurstPick: isBurstPick,
            files: [LibraryFile(role: .photo, name: file, type: "public.image", isRAW: isRAW)])
    }

    var scores: ImageScores? {
        guard let aesthetics, let isUtility, let faces else { return nil }
        return ImageScores(aesthetics: aesthetics, isUtility: isUtility, faces: faces)
    }

    fileprivate var row: AssetRow {
        var row = AssetRow(item, size: ItemSize(bytes: 0, source: .estimate))
        row.analysis = skip.map(AssetRow.Analysis.skipped) ?? .analyzed
        row.isUtility = isUtility
        row.faceCount = faces?.count
        return row
    }
}
