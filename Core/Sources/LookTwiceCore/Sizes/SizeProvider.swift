import Foundation

/// Finds out how large items are, from the best source there is.
public actor SizeProvider {
    /// Every report makes the screens work their lists out again, so sizes are reported in batches.
    private static let batch = 50

    private let files: any ItemFiles
    private let conditions: any WorkConditions
    /// What came of reading each video since the launch. The size is nil when its tracks could not be read or
    /// gave no length. A pass that is cut short loses what it had not reported, and the next one finds it here.
    private var tracks: [ItemID: (contentChangedAt: Date?, size: ItemSize?)] = [:]

    public init(files: any ItemFiles, conditions: any WorkConditions = AlwaysAllowed()) {
        self.files = files
        self.conditions = conditions
    }

    /// The size known without reading any file: what iOS reports, or an estimate.
    public static func size(of item: LibraryItem) -> ItemSize {
        let reported = item.files.compactMap(\.byteCount)
        let bytes = reported.reduce(0, +)
        // One file without a length makes the whole unknown, not smaller.
        guard reported.isEmpty || reported.count < item.files.count else {
            return ItemSize(bytes: bytes, source: .exact)
        }
        // iOS never reports a length for some files. What the others take is the least the item can take.
        return ItemSize(bytes: max(bytes, SizeEstimate.bytes(of: item)), source: .estimate)
    }

    /// Reads the tracks of every video whose size is no more than an estimate, as far as its file is on this
    /// device. The largest come first, because they are what a list shows first.
    public func readTracks(_ rows: [ItemID: AssetRow], report: @Sendable (AnalysisUpdate) async -> Void) async {
        let videos = rows.values.filter { $0.media == .video && $0.size.source == .estimate }
            .sorted { ($1.size.bytes, $0.id) < ($0.size.bytes, $1.id) }
        for start in stride(from: 0, to: videos.count, by: Self.batch) {
            var update = AnalysisUpdate()
            for video in videos[start..<min(start + Self.batch, videos.count)] where !Task.isCancelled {
                if let size = await trackSize(of: video) { update.findings[video.id] = .init(size: size) }
            }
            if Task.isCancelled { return }
            if !update.findings.isEmpty { await report(update) }
        }
    }

    /// Reads a video's tracks once for its present content. One that is only in iCloud is not tried again before
    /// the next launch, so a library kept there does not cost a round of failed reads after every change.
    private func trackSize(of video: AssetRow) async -> ItemSize? {
        let content = video.state.contentChangedAt
        if let known = tracks[video.id], known.contentChangedAt == content { return known.size }
        do { try await conditions.waitUntilAllowed() } catch { return nil }
        let length = try? await files.trackLength(of: video.id)
        // A read that was cut short says nothing about the video, so it does not count as the one try.
        if length == nil, Task.isCancelled { return nil }
        let size = length.flatMap { $0 > 0 ? ItemSize(bytes: $0, source: .tracks) : nil }
        tracks[video.id] = (content, size)
        return size
    }

    /// Reads every file of an item and counts its bytes. Never downloads.
    public func measure(_ item: ItemID) async throws(ItemFileError) -> ItemSize {
        ItemSize(bytes: try await files.measuredLength(of: item), source: .measured)
    }
}
