#if os(iOS)
import CoreLocation
import LookTwiceCore
import Photos
import Synchronization

/// Adds a copy to the Photos library. This holds the only change request in this module, and the request
/// adds one item and puts it in albums. It deletes, replaces and edits nothing. (Copy rule 1)
public struct PhotoKitCopySaver: CopySaver {
    public init() {}

    public func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        // A copy joins its original's albums, which takes full access. Without any, the request would also
        // make iOS show its access prompt.
        guard PhotosAccess.current == .full else { return .failed("Saving a copy takes full Photos access.") }
        // What the request itself found out. It outranks what Photos makes of a request with no file.
        let refusal = Mutex<SaveAnswer?>(nil)
        // The form of this call that can be awaited ends the app on a failure without an error, and Photos
        // does not rule one out.
        return await withCheckedContinuation { waiting in
            PHPhotoLibrary.shared().performChanges { @Sendable in
                let found = Self.add(copy, willSave)
                refusal.withLock { $0 = found }
            } completionHandler: { @Sendable isSaved, error in
                let answer: SaveAnswer =
                    if isSaved {
                        .saved
                    } else if let error, ItemFileError(error) == .noSpace {
                        .noSpace
                    } else {
                        .failed(error?.localizedDescription ?? "Photos gave no reason.")
                    }
                waiting.resume(returning: refusal.withLock { $0 } ?? answer)
            }
        }
    }

    /// The body of the change request. Photos runs it on a queue of its own, so nothing here may hold a
    /// lock while `willSave` takes the journal's.
    /// - Returns: why the request was given no file, or nil when it was given one.
    private static func add(_ copy: CopyToSave, _ willSave: (ItemID) throws -> Void) -> SaveAnswer? {
        guard let original = PHAsset.inView(copy.original) else { return .originalUnavailable }
        let albums = original.ownAlbums.filter { $0.canPerform(.addContent) }
        let request = PHAssetCreationRequest.forAsset()
        guard let item = request.placeholderForCreatedAsset else { return .failed("Photos named no new item.") }
        // A placeholder carries the identifier the saved item will have. It is on disk before the request
        // is given the file, so no copy can be saved that the journal does not know. (Copy rule 2)
        do { try willSave(ItemID(item.localIdentifier)) } catch { return .journalWriteFailed }

        // From a file, never from memory: saved from memory, a copy can lose its date, place and tags.
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = copy.fileName
        request.addResource(with: copy.kind.isVideo ? .video : .photo, fileURL: copy.file, options: options)
        request.creationDate = original.creationDate
        request.location = original.location
        request.isFavorite = original.isFavorite
        for album in albums { PHAssetCollectionChangeRequest(for: album)?.addAssets([item] as NSArray) }
        return nil
    }

    public func placements(of items: Set<ItemID>) -> [ItemID: Placement] {
        let seesAlbums = PhotosAccess.current == .full
        return PHAsset.inView(items) { ($0.localIdentifier, Placement($0, albums: seesAlbums ? $0.ownAlbums : [])) }
            .reduce(into: [:]) { $0[ItemID($1.0)] = $1.1 }
    }
}

extension PHAsset {
    /// The user's own albums that hold the item. A shared album is not part of the user's library.
    fileprivate var ownAlbums: [PHAssetCollection] {
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(self, with: .album, options: nil)
        return albums.objects(at: IndexSet(integersIn: 0..<albums.count)).filter {
            ![.albumCloudShared, .albumMyPhotoStream].contains($0.assetCollectionSubtype)
        }
    }
}

extension Placement {
    fileprivate init(_ asset: PHAsset, albums: [PHAssetCollection]) {
        self.init(
            place: (asset.location?.coordinate).map { Place(latitude: $0.latitude, longitude: $0.longitude) },
            albums: Set(
                albums.map {
                    Album(
                        id: $0.localIdentifier, title: $0.localizedTitle ?? "",
                        acceptsAdditions: $0.canPerform(.addContent))
                }))
    }
}
#endif
