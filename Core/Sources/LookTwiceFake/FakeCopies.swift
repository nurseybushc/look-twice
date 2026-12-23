import CryptoKit
import Foundation
import LookTwiceCore
import Synchronization

/// How saving a copy goes wrong, when a test wants it to.
public struct SaveBehavior: Sendable {
    public enum Stop: Sendable {
        /// Before the change request starts.
        case beforeRequest
        /// Inside it, once the identifier is in the journal.
        case beforeCommit
        /// After the item is in the library.
        case afterCommit
    }

    /// The app is killed here: the call never returns.
    public var stop: Stop?
    /// The commit fails.
    public var error: String?
    /// The commit fails because the device is full.
    public var isFull: Bool
    /// Runs on the new item just before it lands in the library, to lose or change something.
    public var alter: (@Sendable (inout FakeLibrary.Entry) -> Void)?

    public init(
        stop: Stop? = nil, error: String? = nil, isFull: Bool = false,
        alter: (@Sendable (inout FakeLibrary.Entry) -> Void)? = nil
    ) {
        self.stop = stop
        self.error = error
        self.isFull = isFull
        self.alter = alter
    }
}

extension FakeLibrary: CopySaver {
    public func onSave(_ behavior: SaveBehavior) { state.withLock { $0.saving = behavior } }

    public func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        let behavior = state.withLock { $0.saving }
        if behavior.stop == .beforeRequest { return await forever() }
        guard let original = items([copy.original])[copy.original], let whole = self[copy.original] else {
            return .originalUnavailable
        }
        let id = state.withLock { state in
            state.issued += 1
            return ItemID("copy-\(state.issued)")
        }
        guard let content = try? Data(contentsOf: copy.file) else { return .failed("The file is gone.") }
        do { try willSave(id) } catch { return .journalWriteFailed }
        if behavior.stop == .beforeCommit { return await forever() }
        if let error = behavior.error { return .failed(error) }
        if behavior.isFull { return .noSpace }

        let still = copy.kind == .still
        let size = copy.kind == .video1080 ? original.fitted1080 : (original.pixelWidth, original.pixelHeight)
        let item = LibraryItem(
            id: id, media: still ? .photo : .video, traits: original.traits.intersection([.hdr, .depth]),
            capturedAt: original.capturedAt, pixelWidth: size.0, pixelHeight: size.1,
            duration: still ? 0 : original.duration, isFavorite: original.isFavorite,
            files: [
                LibraryFile(
                    role: still ? .photo : .video, name: copy.fileName,
                    type: still ? "public.heic" : "com.apple.quicktime-movie", byteCount: Int64(content.count))
            ])
        change([id]) { state in
            var item = item
            item.modifiedAt = state.date
            var entry = Entry(item: item, content: content)
            entry.placement.place = whole.placement.place
            entry.placement.albums = whole.placement.albums.filter(\.acceptsAdditions)
            entry.isSelected = true
            behavior.alter?(&entry)
            state.entries[id] = entry
        }
        if behavior.stop == .afterCommit { return await forever() }
        return .saved
    }

    public func placements(of items: Set<ItemID>) -> [ItemID: Placement] {
        state.withLock { state in
            items.reduce(into: [:]) { found, id in
                guard let entry = state.entries[id], state.shows(entry) else { return }
                var placement = entry.placement
                if state.access != .full { placement.albums = [] }
                found[id] = placement
            }
        }
    }
}

extension LibraryItem {
    /// The pixel size a 1080p copy of this video has.
    public var fitted1080: (Int, Int) {
        let scale = min(
            1,
            Double(FixedValues.hdLongEdge) / Double(max(pixelWidth, pixelHeight, 1)),
            Double(FixedValues.hdShortEdge) / Double(max(min(pixelWidth, pixelHeight), 1)))
        // Encoders take even sizes only.
        func even(_ side: Int) -> Int { Int((Double(side) * scale / 2).rounded()) * 2 }
        return scale == 1 ? (pixelWidth, pixelHeight) : (even(pixelWidth), even(pixelHeight))
    }
}

extension FakeLibrary: ItemFiles {
    public func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        let entry = try file(of: item)
        // An edit alone is no reason, so that the app has to look for one itself.
        guard entry.item.files.count == 1 else { throw .notOneFile }
        return FileDigest(entry.content)
    }

    public func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        FileDigest(try file(of: livePhoto).content)
    }

    public func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        Int64(try file(of: item).content.count)
    }

    public func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        try file(of: video).trackLength
    }

    fileprivate func file(of item: ItemID) throws(ItemFileError) -> Entry {
        // Photos ends a read with the task that asked for it.
        if Task.isCancelled { throw .failed("Cancelled.") }
        guard items([item])[item] != nil, let entry = self[item] else { throw .unavailable }
        guard entry.isOnDevice else { throw .notOnDevice }
        return entry
    }
}

extension FakeLibrary.Entry {
    /// A file is always longer than its samples: it also holds the index and the metadata.
    fileprivate var trackLength: Int64 { Int64(content.count) * 9 / 10 }
}

extension FileDigest {
    public init(_ data: Data) {
        self.init(
            length: Int64(data.count), digest: SHA256.hash(data: data).hex)
    }
}

/// Writes copies from a fake library's contents. A video copy is the first part of its original's bytes.
public final class FakeExporter: CopyExporter, Sendable {
    public struct Behavior: Sendable {
        /// The share of the original's bytes that a video copy keeps.
        public var share = 0.4
        /// The app is killed while the file is being written.
        public var stops = false
        public var error: ItemFileError?
        /// Why the app cannot look into an item's file.
        public var unread: ItemFileError?
        /// How often iOS cuts the export short before one goes through.
        public var cuts = 0
        /// Changes what the written file reports, to lose something on the way.
        public var alter: (@Sendable (inout MediaFacts) -> Void)?
        /// Runs once the file is written, before the export returns.
        public var afterwards: (@Sendable () -> Void)?
        /// What the written file holds, where a cut of the original's bytes will not do.
        public var content: (@Sendable (CopyKind, LibraryItem) -> Data?)?
        /// How long writing takes.
        public var pace = Duration.zero

        public init() {}
    }

    private let library: FakeLibrary
    private let behavior = Mutex(Behavior())
    private let facts = Mutex<[ItemID: MediaFacts]>([:])
    private let written = Mutex<[URL: MediaFacts]>([:])

    public init(_ library: FakeLibrary) { self.library = library }

    public func onWrite(_ change: (inout Behavior) -> Void) { behavior.withLock { change(&$0) } }
    /// Says what an original holds, where the defaults will not do.
    public func set(_ facts: MediaFacts, for item: ItemID) { self.facts.withLock { $0[item] = facts } }
    /// Says that an item holds what another one does, as the same item does under a new identifier.
    public func set(_ item: ItemID, like other: ItemID) { facts.withLock { $0[item] = $0[other] } }

    public func facts(of id: ItemID) async throws(ItemFileError) -> MediaFacts {
        let entry = try library.file(of: id), item = entry.item
        if let error = behavior.withLock(\.unread) { throw error }
        var facts = facts.withLock { $0[id] }
            ?? MediaFacts(
                duration: item.duration, pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, frameRate: 30,
                audioChannels: item.media == .video ? [2] : [])
        facts.trackLength = entry.trackLength
        return facts
    }

    public func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        let behavior = behavior.withLock {
            defer { $0.cuts -= $0.cuts > 0 ? 1 : 0 }
            return $0
        }
        if behavior.cuts > 0 { throw ExportInterrupted() }
        guard let item = library.items([original])[original], let entry = library[original] else {
            throw ItemFileError.unavailable
        }
        // Writing a copy is a read the user asked for, so it may download the original.
        if !entry.isOnDevice {
            progress(.downloading(0.5))
            library.setOnDevice(true, original)
        }
        var facts = try await facts(of: original)
        if behavior.stops {
            try Data("half".utf8).write(to: file)
            return await library.forever()
        }
        if let error = behavior.error { throw error }
        try Task.checkCancellation()
        if behavior.pace > .zero {
            for step in 1..<20 {
                try await Task.sleep(for: behavior.pace / 20)
                progress(.exporting(Double(step) / 20))
            }
        } else {
            progress(.exporting(0.5))
        }
        var content = entry.content
        if kind.isVideo {
            if kind == .video1080 { (facts.pixelWidth, facts.pixelHeight) = item.fitted1080 }
            facts.isHEVC = true
            content = content.prefix(Int(Double(content.count) * behavior.share))
        }
        try (behavior.content?(kind, item) ?? content).write(to: file)
        behavior.alter?(&facts)
        written.withLock { [facts] in $0[file] = facts }
        progress(.exporting(1))
        behavior.afterwards?()
    }

    public func facts(ofFile file: URL) async throws -> MediaFacts {
        guard let facts = written.withLock({ $0[file] }) else { throw ItemFileError.unavailable }
        return facts
    }

    public func digest(ofFile file: URL) async throws -> FileDigest {
        try Task.checkCancellation()
        return FileDigest(try Data(contentsOf: file))
    }
}
