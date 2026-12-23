#if os(iOS)
import LookTwiceCore
import Photos

/// The user's Photos library. It reads and never asks for access: without any, nothing is in view.
public final class PhotoKitLibrary: PhotoLibrary {
    private let watch = LibraryWatch()

    public init() {}

    public func access() -> PhotosAccess { .current }

    public func identifiers() -> [ItemID] {
        guard startWatchIfReadable() else { return [] }
        return PHAsset.inView { ItemID($0.localIdentifier) }
    }

    public func items(_ ids: Set<ItemID>) -> [ItemID: LibraryItem] {
        guard startWatchIfReadable() else { return [:] }
        return PHAsset.inView(ids, LibraryItem.init).reduce(into: [:]) { $0[$1.id] = $1 }
    }

    public func items(capturedNear dates: Set<Date>) -> [LibraryItem] {
        guard startWatchIfReadable() else { return [] }
        var found: [ItemID: LibraryItem] = [:]
        for dates in dates.sorted().batches(of: 50) {
            // Photos is asked for a second more on either side, so that only the check below decides.
            let ranges = dates.map { date in
                NSPredicate(
                    format: "creationDate >= %@ AND creationDate <= %@", date.addingTimeInterval(-2) as NSDate,
                    date.addingTimeInterval(2) as NSDate)
            }
            let items = PHAsset.inView(where: NSCompoundPredicate(orPredicateWithSubpredicates: ranges)) { asset in
                let isNear = asset.creationDate.map { captured in
                    dates.contains { abs($0.timeIntervalSince(captured)) < 1 }
                }
                return isNear == true ? LibraryItem(asset) : nil
            }
            for case let item? in items { found[item.id] = item }
        }
        return Array(found.values)
    }

    public func historyToken() -> HistoryToken? {
        guard startWatchIfReadable() else { return nil }
        return try? HistoryToken(PHPhotoLibrary.shared().currentChangeToken)
    }

    public func history(since token: HistoryToken) throws(HistoryUnavailable) -> Set<ItemID> {
        // At limited access the history covers the selected items alone, and iOS does not say that a change
        // of the selection is part of it.
        guard startWatchIfReadable(), access() == .full else { throw HistoryUnavailable() }
        do {
            guard let token = try NSKeyedUnarchiver.unarchivedObject(
                ofClass: PHPersistentChangeToken.self, from: token.data)
            else { throw HistoryUnavailable() }
            var touched: Set<ItemID> = []
            for change in try PHPhotoLibrary.shared().fetchPersistentChanges(since: token) {
                // Photos says so when it no longer has the details of a change.
                let details = try change.changeDetails(for: .asset)
                touched.formUnion(details.insertedLocalIdentifiers.map { ItemID($0) })
                touched.formUnion(details.updatedLocalIdentifiers.map { ItemID($0) })
                touched.formUnion(details.deletedLocalIdentifiers.map { ItemID($0) })
            }
            return touched
        } catch {
            throw HistoryUnavailable()
        }
    }

    public func notices() -> AsyncStream<LibraryNotice> {
        // With no access yet, the watch begins at the first read after the user gives it.
        _ = startWatchIfReadable()
        return watch.notices()
    }

    /// From the first read on, every change to what was read is in the notices.
    /// - Returns: whether Photos may be read.
    private func startWatchIfReadable() -> Bool {
        guard access().reach > 0 else { return false }
        watch.start()
        return true
    }
}

extension HistoryToken {
    fileprivate init(_ token: PHPersistentChangeToken) throws {
        self.init(data: try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true))
    }
}
#endif
