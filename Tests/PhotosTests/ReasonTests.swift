import AVFoundation
import LookTwiceCore
import Photos
import Testing

@testable import LookTwice
@testable import LookTwicePhotos

/// Why something could not be read or written, from the error iOS gives to what the user is told. None of this needs a
/// library.
@Suite struct ReasonTests {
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

    @Test func aVideoTheAppCannotLookIntoIsNotSaidToSaveNothing() {
        var offer = CopyOffer()
        offer.exclusion = .noSaving
        #expect(offer.exclusionLine == CopyExclusion.noSaving.line)
        offer.isUnread = true
        #expect(offer.exclusionLine != CopyExclusion.noSaving.line)
    }
}
