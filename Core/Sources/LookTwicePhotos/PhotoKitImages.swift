#if os(iOS)
import AVFoundation
import ImageIO
import LookTwiceCore
import Photos
import UIKit

/// Pictures and players for the screens. Everything but a thumbnail may make iOS download from iCloud, so
/// a screen asks for it only when the user does.
public struct PhotoKitImages: ItemImages {
    public init() {}

    /// The best picture on this device: a sharp one, else a blurred one, else none.
    public func thumbnail(of item: ItemID, longEdge: Int) async -> CGImage? {
        guard let asset = PHAsset.inView(item) else { return nil }
        let size = CGSize(width: longEdge, height: longEdge)
        if let sharp = try? await asset.picture(size, .highQualityFormat) { return sharp }
        return try? await asset.picture(size, .fastFormat)
    }

    /// The picture as Photos shows it, edits included, decoded at its own size. A video has a still one.
    public func fullImage(of item: ItemID) async throws -> CGImage {
        guard let asset = PHAsset.inView(item) else { throw ItemFileError.unavailable }
        guard asset.mediaType == .image else {
            return try await asset.picture(PHImageManagerMaximumSize, .highQualityFormat, mayDownload: true)
        }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        let manager = PHImageManager.default()
        let data = try await PhotosRequest<Data>.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestImageDataAndOrientation(for: asset, options: options) { @Sendable data, _, _, info in
                answer(data.map(Result.success) ?? .failure(ItemFileError(info)))
            }
        }
        // A thumbnail with no size limit is the whole picture, turned the right way up and decoded here.
        let whole = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let picture = CGImageSourceCreateThumbnailAtIndex(
                source, CGImageSourceGetPrimaryImageIndex(source), whole as CFDictionary)
        else { throw ItemFileError.failed("This picture cannot be read.") }
        return picture
    }

    /// The Live Photo with its motion and sound, at full quality.
    public func livePhoto(of item: ItemID) async throws -> PHLivePhoto {
        guard let asset = PHAsset.inView(item) else { throw ItemFileError.unavailable }
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let manager = PHImageManager.default()
        return try await PhotosRequest.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestLivePhoto(
                for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .aspectFit, options: options
            ) { @Sendable livePhoto, info in
                answer(livePhoto.map(Result.success) ?? .failure(ItemFileError(info)))
            }
        }
    }

    /// The video as Photos shows it, at full quality.
    public func playerItem(of item: ItemID) async throws -> AVPlayerItem {
        guard let asset = PHAsset.inView(item) else { throw ItemFileError.unavailable }
        let options = PHVideoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let manager = PHImageManager.default()
        return try await PhotosRequest.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestPlayerItem(forVideo: asset, options: options) { @Sendable player, info in
                answer(player.map(Result.success) ?? .failure(ItemFileError(info)))
            }
        }
    }
}

extension PHAsset {
    /// A picture of the item that fits this size, the right way up.
    /// - Parameter quality: sharp or none, or whatever there is. Photos answers once in both of these modes.
    ///   In its default mode it answers several times, and the last answer may never come.
    func picture(
        _ size: CGSize, _ quality: PHImageRequestOptionsDeliveryMode, exactly: Bool = false, mayDownload: Bool = false
    ) async throws -> CGImage {
        let options = PHImageRequestOptions()
        options.deliveryMode = quality
        options.resizeMode = exactly ? .exact : .fast
        options.isNetworkAccessAllowed = mayDownload
        let manager = PHImageManager.default()
        let picture = try await PhotosRequest<UIImage>.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestImage(for: self, targetSize: size, contentMode: .aspectFit, options: options) {
                @Sendable picture, info in
                answer(picture.map(Result.success) ?? .failure(ItemFileError(info)))
            }
        }
        guard let upright = picture.upright else { throw ItemFileError.unavailable }
        return upright
    }
}

extension UIImage {
    /// Its pixels, turned the way it is meant to be seen.
    fileprivate var upright: CGImage? {
        if imageOrientation == .up { return cgImage }
        return UIGraphicsImageRenderer(size: size, format: imageRendererFormat).image { _ in draw(at: .zero) }.cgImage
    }
}
#endif
