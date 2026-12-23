import AVFoundation
import LookTwiceCore
import Photos
import Synchronization
import Testing

@testable import LookTwice
@testable import LookTwicePhotos

/// Why something could not be read or written, from the error iOS gives to what the user is told. None of this needs a
/// library.
@Suite nonisolated struct FileErrorTests {
    @Test(arguments: [
        (PHPhotosErrorDomain, PHPhotosError.networkAccessRequired.rawValue, ItemFileError.notOnDevice),
        (PHPhotosErrorDomain, PHPhotosError.networkError.rawValue, .notOnDevice),
        (PHPhotosErrorDomain, PHPhotosError.notEnoughSpace.rawValue, .noSpace),
        (AVFoundationErrorDomain, AVError.diskFull.rawValue, .noSpace),
        (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue, .noSpace),
        (NSPOSIXErrorDomain, Int(ENOSPC), .noSpace),
    ])
    func aFileInICloudAndAFullDiskAreKnownByTheirErrors(domain: String, code: Int, reason: ItemFileError) {
        let error = NSError(domain: domain, code: code)
        #expect(ItemFileError(error) == reason)
        #expect(ItemFileError([PHImageErrorKey: error]) == reason)
    }

    @Test func anItemThatIsOnlyInICloudIsNotCalledUnreadable() {
        let full = NSError(domain: PHPhotosErrorDomain, code: PHPhotosError.notEnoughSpace.rawValue)
        let other = NSError(domain: PHPhotosErrorDomain, code: PHPhotosError.internalError.rawValue)
        #expect(ItemFileError([PHImageResultIsInCloudKey: true]) == .notOnDevice)
        #expect(ItemFileError([PHImageResultIsInCloudKey: true, PHImageErrorKey: other]) == .notOnDevice)
        #expect(ItemFileError([PHImageResultIsInCloudKey: true, PHImageErrorKey: full]) == .noSpace)
        #expect(ItemFileError([PHImageErrorKey: other]) == .failed(other.localizedDescription))
        #expect(ItemFileError([:]) == .unavailable)
    }

    /// A piece of a file finds no room here. Photos does not know that, and would go on to download the rest.
    @Test(arguments: [true, false])
    func aRequestWhoseAnswerCannotBeTakenIsCancelled(isAnsweredLate: Bool) async {
        let cancelled = Mutex<[Int32]>([])
        await #expect(throws: ItemFileError.noSpace) {
            try await PhotosRequest<Void>.answer { number in
                cancelled.withLock { $0.append(number) }
            } to: { answer in
                let fail = { @Sendable in answer(.failure(ItemFileError.noSpace)) }
                if isAnsweredLate { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: fail) } else { fail() }
                return 7
            }
        }
        #expect(cancelled.withLock { $0 } == [7])
    }

    /// The task can end before Photos has said which number its request has.
    @Test func aRequestIsCancelledWithItsTask() async {
        let cancelled = Mutex<[Int32]>([])
        let request = Task {
            try await PhotosRequest<Void>.answer { number in
                cancelled.withLock { $0.append(number) }
            } to: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return 7
            }
        }
        await #expect(throws: CancellationError.self) { try await request.value }
        #expect(cancelled.withLock { $0 } == [7])
    }

    /// Photos may have saved the copy just before it went out of view.
    @Test func aCopyThatMayBeThereIsNotSaidToBeMissing() {
        let original = LibraryItem(id: "original")
        var record = CopyRecord(
            id: UUID(), original: original.id, kind: .still, startedAt: .now, originalState: ItemState(original))
        record.end = .interrupted
        #expect(record.outcome(nil).contains("No smaller copy was made."))
        record.copy = "copy"
        #expect(!record.outcome(nil).contains("No smaller copy was made."))
    }

    @Test func aVideoTheAppCannotLookIntoIsNotSaidToSaveNothing() {
        var offer = CopyOffer()
        offer.exclusion = .noSaving
        #expect(offer.exclusionLine == CopyExclusion.noSaving.line)
        offer.isUnread = true
        #expect(offer.exclusionLine != CopyExclusion.noSaving.line)
    }
}
