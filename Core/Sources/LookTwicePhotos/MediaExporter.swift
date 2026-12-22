#if os(iOS)
import AVFoundation
import LookTwiceCore
import Photos
import Synchronization

/// Writes smaller copies to a temporary file, and reads what a copy and its original hold.
public struct MediaExporter: CopyExporter {
    public init() {}

    public func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts {
        guard let asset = PHAsset.inView(item) else { throw .unavailable }
        do { return try await MediaFacts(of: asset.video(.current).asset) } catch { throw ItemFileError(error) }
    }

    public func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        guard let asset = PHAsset.inView(original) else { throw ItemFileError.unavailable }
        do {
            switch kind {
            case .video1080: try await export(asset, AVAssetExportPresetHEVC1920x1080, to: file, progress)
            case .videoOwnSize: try await export(asset, AVAssetExportPresetHEVCHighestQuality, to: file, progress)
            case .still: try await writeStill(of: asset, to: file, progress)
            }
        } catch AVError.operationInterrupted {
            throw ExportInterrupted()
        } catch {
            try Task.checkCancellation()
            throw ItemFileError(error)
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
        _ asset: PHAsset, _ preset: String, to file: URL, _ progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        let video: Video
        do {
            video = try await asset.video(.current) { progress(.downloading($0)) }
        } catch {
            if ItemFileError(error) == .noSpace { throw error }
            // The headers name no error for a video that could not be downloaded. But the video is still only in iCloud
            // then, and a request that may not download says so.
            video = try await asset.video(.current)
        }
        // Without facts about the original its copy could not be checked, so there is no point in making one.
        guard let facts = try? await MediaFacts(of: video.asset) else { throw ItemFileError.unreadable }
        guard facts.dynamicRange.canBeCopied else { throw ItemFileError.logOrRAW }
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
            for await case .exporting(let done) in states { progress(.exporting(done.fractionCompleted)) }
        }()
        // Cancelling the task cancels the export.
        try await session.export(to: file, as: .mov)
    }

    /// Writes the Live Photo's original photo file, byte for byte. Photos can write it by itself, but not cancel that.
    private func writeStill(
        of asset: PHAsset, to file: URL, _ progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        guard let still = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo }) else {
            throw ItemFileError.unavailable
        }
        try Data().write(to: file)
        let output = Mutex<FileHandle?>(try FileHandle(forWritingTo: file))
        // Photos may hand over another piece after a cancel, and by then the file is closed.
        defer {
            output.withLock {
                try? $0?.close()
                $0 = nil
            }
        }
        try await still.read(download: { progress(.downloading($0)) }) { piece in
            try output.withLock { try $0?.write(contentsOf: piece) }
        }
    }
}
#endif
