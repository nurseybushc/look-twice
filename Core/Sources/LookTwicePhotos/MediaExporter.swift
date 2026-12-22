#if os(iOS)
import AVFoundation
import LookTwiceCore
import Photos

/// Writes smaller copies to a temporary file, and reads what a copy and its original hold.
public struct MediaExporter: CopyExporter {
    public init() {}

    public func facts(of item: ItemID) async -> MediaFacts? {
        guard let video = try? await PHAsset.inView(item)?.video(.current, mayDownload: false) else { return nil }
        return try? await MediaFacts(of: video.asset)
    }

    public func write(
        _ kind: CopyKind, of original: ItemID, to file: URL, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let asset = PHAsset.inView(original) else { throw ItemFileError.unavailable }
        switch kind {
        case .video1080: try await export(asset, AVAssetExportPresetHEVC1920x1080, to: file, progress)
        case .videoOwnSize: try await export(asset, AVAssetExportPresetHEVCHighestQuality, to: file, progress)
        case .still: try await writeStill(of: asset, to: file)
        }
    }

    public func facts(ofFile file: URL) async throws -> MediaFacts { try await MediaFacts(of: AVURLAsset(url: file)) }

    public func digest(ofFile file: URL) async throws -> FileDigest {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var digest = RunningDigest()
        // Without the pool every piece stays in memory until the whole file is read.
        while try autoreleasepool(invoking: {
            guard let piece = try handle.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
            digest.add(piece)
            return true
        }) {
            try Task.checkCancellation()
        }
        return digest.result
    }

    /// Exports the video as Photos shows it, edits included.
    private func export(
        _ asset: PHAsset, _ preset: String, to file: URL, _ progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let video = try await asset.video(.current, mayDownload: true)
        // Without facts about the original its copy could not be checked, so there is no point in making one.
        guard try await MediaFacts(of: video.asset).dynamicRange.canBeCopied else {
            throw ItemFileError.failed("A smaller copy cannot hold Log or RAW video.")
        }
        guard let session = AVAssetExportSession(asset: video.asset, presetName: preset) else {
            throw ItemFileError.failed("This video cannot be exported.")
        }
        // A phone keeps spatial sound as an alternate of the stereo track, and an export drops alternates
        // unless it is told not to. It takes that or an audio mix, and raises an exception for both.
        if let audioMix = video.audioMix {
            session.audioMix = audioMix
        } else {
            session.audioTrackGroupHandling = .preserveAlternateTracks
        }
        // Whatever the export writes on the side goes when the job's own folder does.
        session.directoryForTemporaryFiles = file.deletingLastPathComponent()
        let states = session.states(updateInterval: 0.25)
        // A child of this call ends with it, so no progress is reported after the export is over.
        async let _: Void = {
            for await case .exporting(let done) in states { progress(done.fractionCompleted) }
        }()
        do {
            // Cancelling the task cancels the export, which then throws `CancellationError`.
            try await session.export(to: file, as: .mov)
        } catch AVError.operationInterrupted {
            throw ExportInterrupted()
        }
    }

    /// Writes the Live Photo's original photo file, byte for byte.
    private func writeStill(of asset: PHAsset, to file: URL) async throws {
        guard let still = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo }) else {
            throw ItemFileError.unavailable
        }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        // Photos has no way to cancel this write, so a cancelled job waits for it and stops then.
        try await PHAssetResourceManager.default().writeData(for: still, toFile: file, options: options)
        try Task.checkCancellation()
    }
}
#endif
