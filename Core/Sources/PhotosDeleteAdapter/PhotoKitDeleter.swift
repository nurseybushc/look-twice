#if os(iOS)
import LookTwiceCore
import Photos

/// The only delete request in this repository. The app links it only while the real-delete gate is open.
///
/// It takes identifiers and decides nothing: the delete queue has frozen the list, the user has confirmed
/// it, and the recheck has passed a moment ago.
public struct PhotoKitDeleter: PhotoDeleter {
    public init() {}

    /// Sends the whole list or nothing, once. With no answer nobody knows what happened, so it never
    /// tries again and sets no time limit.
    public func delete(_ items: [ItemID]) async -> DeleteAnswer {
        // Asking Photos for anything without access would make iOS show its access prompt.
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized || access == .limited else { return .failed(.noAccess) }

        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = .typeUserLibrary
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: items.map(\.rawValue), options: options)
        // A fetch by identifier returns hidden items unless it is told not to, so each item is checked too.
        // Photos raises an exception for one that an app may not delete.
        let found = fetched.objects(at: IndexSet(integersIn: 0..<fetched.count))
            .filter { !$0.isHidden && $0.canPerform(.delete) }
        let missing = Set(items).subtracting(found.map { ItemID($0.localIdentifier) })
        guard !items.isEmpty, missing.isEmpty else { return .failed(.notDeletable(missing)) }

        // The form of this call that can be awaited ends the app on a failure without an error, and Photos
        // does not rule one out.
        return await withCheckedContinuation { waiting in
            PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetChangeRequest.deleteAssets(found as NSArray)
            } completionHandler: { @Sendable isDone, error in
                let named = (error as NSError?)?.userInfo[PHLocalIdentifiersErrorKey] as? [String] ?? []
                let answer: DeleteAnswer =
                    switch error {
                    case _ where isDone: .success
                    case PHPhotosError.userCancelled?: .refused
                    default: .failed(.error(about: Set(items).intersection(named.map { ItemID($0) })))
                    }
                waiting.resume(returning: answer)
            }
        }
    }
}
#endif
