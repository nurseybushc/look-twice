import Bench
import Foundation
import LookTwiceCore
import LookTwiceStore
import SQLite3

/// Everything in a store, in a fixed order, so that two of them can be compared.
struct StoreContents: Equatable {
    let rows: [AssetRow]
    let distances: [PairDistance]
    let groups: [PhotoGroup]
    let decisions: [Decision]
    let appState: AppState?

    init(_ store: some Store) throws {
        rows = try store.rows().sorted { $0.id < $1.id }
        distances = try store.distances().sorted { ($0.pair.first, $0.pair.second) < ($1.pair.first, $1.pair.second) }
        groups = try store.groups().sorted { $0.id.rawValue < $1.id.rawValue }
        decisions = try store.decisions().sorted { $0.item < $1.item }
        appState = try store.appState()
    }
}

extension TemporaryFolder {
    var store: URL { url.appending(component: "test.store") }

    /// What a launch would find in the store that is here.
    func storeContents() throws -> StoreContents { try StoreContents(SwiftDataStore(file: store)) }
}

/// Records of every shape the app can store.
enum Sample {
    private static func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
    private static let edited = ItemState(
        modifiedAt: date(750_000_000.123_456_7), contentChangedAt: date(1.0 / 3), isFavorite: true, isEdited: true,
        isRAW: true, isBurstPick: true)

    static let rows: [AssetRow] = {
        let copy = LibraryItem(
            id: "7E4C1B0A-11B2-4D3F-9C55-1D2E3F405060/L0/001", media: .video, traits: [.hdr, .slowMotion],
            capturedAt: date(-1e9 / 7), modifiedAt: date(750_000_000.123_456_7), contentChangedAt: date(1e-9),
            pixelWidth: 3840, pixelHeight: 2160, duration: 12.345_678_901, isFavorite: true, isEdited: true,
            files: [
                LibraryFile(role: .video, name: "looktwice-copy--IMG \"1\"\n\\ é 写真.MOV.mov", type: "public.movie")
            ])
        let burst = LibraryItem(id: "in a burst", burst: "burst/1", isBurstPick: true)
        var rows = [
            AssetRow(.photo("plain"), size: ItemSize(bytes: 0, source: .exact)),
            AssetRow(copy, size: ItemSize(bytes: .max, source: .measured)),
            AssetRow(burst, size: ItemSize(bytes: 1, source: .tracks)),
        ]
        let analyses = [.pending, .analyzed, .notNeeded] + AnalysisSkip.allCases.map(AssetRow.Analysis.skipped)
        for (number, analysis) in analyses.enumerated() {
            var row = AssetRow(.photo(ItemID("analysis \(number)")), size: ItemSize(bytes: 1, source: .estimate))
            row.analysis = analysis
            row.isUtility = number.isMultiple(of: 2)
            row.faceCount = number
            rows.append(row)
        }
        return rows
    }()

    static let distances = [
        PairDistance(pair: ItemPair("a", "b"), distance: 0.1 + 0.2, revision: 1),
        PairDistance(pair: ItemPair("c", "a"), distance: 0, revision: 2),
        PairDistance(pair: ItemPair("b", "c"), distance: .leastNonzeroMagnitude, revision: -1),
    ]

    static let groups = [
        PhotoGroup(
            kind: .lookAlike(.relaxed), members: ["a", "b", "c"], ranking: ["c", "a", "b"],
            lostOn: ["a": .faces, "b": .captureTime], revision: 2, threshold: 0.7, basis: "a|b|c"),
        PhotoGroup(kind: .burst("burst/1"), members: ["d", "e"], ranking: ["d", "e"], lostOn: ["e": .marked]),
    ]

    static let decisions = ([nil] + StaleReason.allCases.map(Optional.some)).enumerated().map { number, stale in
        let support = Support(item: ItemID("kept \(number)"), state: edited)
        return Decision(
            item: ItemID("decided \(number)"), scope: number.isMultiple(of: 2) ? .photo : .group(keeper: support),
            replacedBy: number.isMultiple(of: 3) ? support : nil, state: edited,
            source: DecisionSource.allCases[number % DecisionSource.allCases.count],
            overridden: number.isMultiple(of: 5) ? Set(Protection.allCases) : [], decidedAt: date(Double(number) / 7),
            stale: stale)
    }

    static let appState: AppState = {
        var state = AppState()
        state.historyToken = HistoryToken(data: Data(0...255))
        state.accessLastSeen = .limited
        state.sharesLibrary = false
        state.level = .strict
        state.months = [
            YearMonth(year: 2024, month: 2): MonthProgress(reviewed: ["a", "b"]),
            YearMonth(year: 1, month: 12): MonthProgress(),
        ]
        state.notices = [
            .copyMayBeSaved, .libraryReplaced, .keptItemMissing(batch: UUID(), sentAt: date(0.1), count: 3, missing: 1),
        ]
        return state
    }()

    static func fill(_ store: some Store) throws {
        try store.save(rows: rows)
        try store.save(distances: distances)
        try store.save(groups: groups)
        try store.save(decisions: decisions)
        try store.save(appState: appState)
    }
}

/// Runs a statement on a store's file behind the store's back.
/// - Returns: the first column of the result, as text.
@discardableResult
func sql(_ text: String, in file: URL) throws -> [String] {
    var database: OpaquePointer?
    var statement: OpaquePointer?
    defer {
        sqlite3_finalize(statement)
        sqlite3_close(database)
    }
    var found: [String] = []
    var result = sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil)
    // A store lets go of its file a moment after the last use.
    sqlite3_busy_timeout(database, 5000)
    if result == SQLITE_OK { result = sqlite3_prepare_v2(database, text, -1, &statement, nil) }
    if result == SQLITE_OK { result = sqlite3_step(statement) }
    while result == SQLITE_ROW {
        found.append(String(cString: sqlite3_column_text(statement, 0)))
        result = sqlite3_step(statement)
    }
    guard result == SQLITE_DONE else { throw SQLError(message: String(cString: sqlite3_errmsg(database))) }
    return found
}

struct SQLError: Error { let message: String }
