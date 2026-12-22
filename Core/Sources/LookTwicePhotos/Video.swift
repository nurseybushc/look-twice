#if os(iOS)
import AVFoundation
import LookTwiceCore
import Photos

/// A video as Photos hands it over. AVFoundation does not mark its classes as safe to pass on, but these
/// are made for one request and Photos keeps no hold on them.
struct Video: @unchecked Sendable {
    let asset: AVAsset
    let audioMix: AVAudioMix?
}

extension PHAsset {
    /// The video itself, at full quality. Without `mayDownload` it has to be on this device.
    func video(_ version: PHVideoRequestOptionsVersion, mayDownload: Bool) async throws -> Video {
        guard mediaType == .video else { throw ItemFileError.unavailable }
        let options = PHVideoRequestOptions()
        options.version = version
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = mayDownload
        let manager = PHImageManager.default()
        return try await PhotosRequest.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestAVAsset(forVideo: self, options: options) { @Sendable asset, audioMix, info in
                answer(asset.map { .success(Video(asset: $0, audioMix: audioMix)) } ?? .failure(ItemFileError(info)))
            }
        }
    }
}
#endif
