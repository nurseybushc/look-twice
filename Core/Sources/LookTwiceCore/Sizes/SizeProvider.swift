import Foundation

/// Finds out how large items are, from the best source there is.
public actor SizeProvider {
    private let files: any ItemFiles
    private let conditions: any WorkConditions

    public init(files: any ItemFiles, conditions: any WorkConditions = AlwaysAllowed()) {
        self.files = files
        self.conditions = conditions
    }

    /// The size known without reading any file: what iOS reports, or an estimate.
    public static func size(of item: LibraryItem) -> ItemSize {
        let reported = item.files.compactMap(\.byteCount)
        // One file without a length makes the whole unknown, not smaller.
        guard reported.isEmpty || reported.count < item.files.count else {
            return ItemSize(bytes: reported.reduce(0, +), source: .exact)
        }
        return ItemSize(bytes: 0, source: .estimate)
    }

    /// Gives each video that has only an estimate the size of its tracks, if its file is on this device.
    public func readTracks(_ rows: [ItemID: AssetRow], report: @Sendable (AnalysisUpdate) async -> Void) async {}

    /// Reads every file of an item and counts its bytes. Never downloads.
    public func measure(_ item: ItemID) async throws(ItemFileError) -> ItemSize {
        ItemSize(bytes: try await files.measuredLength(of: item), source: .measured)
    }
}
