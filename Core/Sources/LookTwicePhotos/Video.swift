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
    /// The video itself, at full quality.
    /// - Parameter download: hears how much of a download from iCloud is done, from 0 to 1. Without it the video has to
    ///   be on this device.
    func video(
        _ version: PHVideoRequestOptionsVersion, download: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Video {
        guard mediaType == .video else { throw ItemFileError.unavailable }
        let options = PHVideoRequestOptions()
        options.version = version
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = download != nil
        if let download { options.progressHandler = { @Sendable done, _, _, _ in download(done) } }
        let manager = PHImageManager.default()
        return try await PhotosRequest.answer(cancel: manager.cancelImageRequest) { answer in
            manager.requestAVAsset(forVideo: self, options: options) { @Sendable asset, audioMix, info in
                answer(asset.map { .success(Video(asset: $0, audioMix: audioMix)) } ?? .failure(ItemFileError(info)))
            }
        }
    }
}
#endif
