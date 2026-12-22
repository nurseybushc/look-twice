#if os(iOS)
import LookTwiceCore
import Photos
import Synchronization

/// Follows everything in view and says what changed. A change is told to the reader, or the next reader
/// is told to compare everything again.
final class LibraryWatch: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private struct State {
        /// What was in view after the last change. Photos names a change by comparing with it.
        var inView: PHFetchResult<PHAsset>?
        var reader: AsyncStream<LibraryNotice>.Continuation?
        /// A change reached no reader.
        var missed = false

        mutating func tell(_ notice: LibraryNotice) {
            // A reader whose task has ended takes nothing more.
            if case .enqueued? = reader?.yield(notice) { return }
            missed = true
        }
    }

    private let state = Mutex(State())
    private let isStarted = Mutex(false)

    deinit {
        if isStarted.withLock({ $0 }) { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    }

    /// Returns once the watch is on. Only for an app with access: registering makes iOS ask for it.
    func start() {
        isStarted.withLock { isStarted in
            guard !isStarted else { return }
            isStarted = true
            // Registered first and fetched second, so that no change falls between the two.
            PHPhotoLibrary.shared().register(self)
            let everything = PHAsset.fetchAssets(with: .inView())
            state.withLock { $0.inView = everything }
        }
    }

    /// A stream of its own for each reader, and the one before it ends. What that one left unread is lost
    /// with it, so the new reader starts by comparing everything.
    func notices() -> AsyncStream<LibraryNotice> {
        let (stream, reader) = AsyncStream.makeStream(of: LibraryNotice.self)
        state.withLock { state in
            if state.missed || state.reader != nil { reader.yield(.withoutDetails) }
            state.reader?.finish()
            state.reader = reader
            state.missed = false
        }
        return stream
    }

    /// Photos calls this on a queue of its own, one change after another. A change of the selection at
    /// limited access is one too.
    func photoLibraryDidChange(_ change: PHChange) {
        state.withLock { state in
            // It came while everything in view was being fetched for the first time.
            guard let inView = state.inView else { return state.tell(.withoutDetails) }
            // nil when nothing in view changed.
            guard let details = change.changeDetails(for: inView) else { return }
            state.inView = details.fetchResultAfterChanges
            state.tell(details.hasIncrementalChanges ? LibraryNotice(details, of: change) : .withoutDetails)
        }
    }
}

extension LibraryNotice {
    fileprivate init(_ details: PHFetchResultChangeDetails<PHAsset>, of change: PHChange) {
        let named = [details.insertedObjects, details.changedObjects, details.removedObjects].joined()
        self.init(touched: Set(named.map { ItemID($0.localIdentifier) }))
        let before = details.fetchResultBeforeChanges
        for asset in details.changedObjects {
            // Photos classifies a change to an object fetched before it. Where there is none the kind stays
            // unknown, and an unknown change counts as an edit.
            let index = before.index(of: asset)
            guard index != NSNotFound, let details = change.changeDetails(for: before.object(at: index)) else {
                continue
            }
            kinds[ItemID(asset.localIdentifier)] = details.assetContentChanged ? .content : .metadata
        }
    }
}
#endif
