#if os(iOS)
import LookTwiceCore
import Photos

// An item is in view when the app can fetch it: a photo or video of the user's own library that is not
// hidden. Every photo of a burst counts. Whatever this module reads about an item, it fetches the item here.

extension PHAsset {
    /// What `read` makes of everything in view that matches.
    static func inView<Value>(where predicate: NSPredicate? = nil, _ read: (PHAsset) -> Value) -> [Value] {
        guard mayFetch else { return [] }
        let options = PHFetchOptions.inView()
        options.predicate = predicate
        return unpack(fetchAssets(with: options), read)
    }

    /// What `read` makes of each of these items that is in view.
    static func inView<Value>(_ ids: some Sequence<ItemID>, _ read: (PHAsset) -> Value) -> [Value] {
        guard mayFetch else { return [] }
        return ids.map(\.rawValue).batches(of: 500).flatMap { ids in
            unpack(fetchAssets(withLocalIdentifiers: Array(ids), options: .inView()), read)
        }
    }

    static func inView(_ id: ItemID) -> PHAsset? { inView([id]) { $0 }.first }

    /// A fetch before the user has answered would make iOS show its access prompt.
    private static var mayFetch: Bool { PhotosAccess.current.reach > 0 }

    /// A library can hold 100,000 items, so what Photos hands out is released batch by batch.
    private static func unpack<Value>(_ fetched: PHFetchResult<PHAsset>, _ read: (PHAsset) -> Value) -> [Value] {
        (0..<fetched.count).batches(of: 500).flatMap { batch in
            autoreleasepool { fetched.objects(at: IndexSet(integersIn: batch)).filter(\.isInView).map(read) }
        }
    }

    /// A fetch by identifier returns hidden items unless it is told not to, so each item is checked too.
    private var isInView: Bool {
        !isHidden && sourceType.contains(.typeUserLibrary) && (mediaType == .image || mediaType == .video)
    }
}

extension PHFetchOptions {
    static func inView() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = .typeUserLibrary
        return options
    }
}

extension RandomAccessCollection where Index == Int {
    func batches(of size: Int) -> [SubSequence] {
        stride(from: startIndex, to: endIndex, by: size).map { self[$0..<Swift.min($0 + size, endIndex)] }
    }
}
#endif
