#if os(iOS)
import AVFoundation
import CryptoKit
import LookTwiceCore
import Photos
import Synchronization

/// Reads files that are on this device. Network access is off in every request, so Photos fails one that
/// would need a download.
public struct PhotoKitFiles: ItemFiles {
    public init() {}

    public func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        let files = try files(of: item)
        guard let file = files.first, files.count == 1 else { throw .notOneFile }
        return try await digest(of: file)
    }

    public func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        guard let still = try files(of: livePhoto).first(where: { $0.type == .photo }) else { throw .unavailable }
        return try await digest(of: still)
    }

    public func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        let length = Mutex<Int64>(0)
        for file in try files(of: item) {
            try await read(file) { data in length.withLock { $0 += Int64(data.count) } }
        }
        return length.withLock { $0 }
    }

    public func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        guard let asset = PHAsset.inView(video) else { throw .unavailable }
        do {
            var lengths: [Int64] = []
            let movie = try await asset.video(.original).asset
            for track in try await movie.load(.tracks) { lengths.append(try await track.load(.totalSampleDataLength)) }
            // AVFoundation gives 0 for a length it does not know.
            return lengths.isEmpty || lengths.contains(0) ? nil : lengths.reduce(0, +)
        } catch {
            throw ItemFileError(error)
        }
    }

    private func files(of item: ItemID) throws(ItemFileError) -> [PHAssetResource] {
        let files = PHAsset.inView(item).map(PHAssetResource.assetResources) ?? []
        guard !files.isEmpty else { throw .unavailable }
        return files
    }

    private func digest(of file: PHAssetResource) async throws(ItemFileError) -> FileDigest {
        let digest = Mutex(RunningDigest())
        try await read(file) { data in digest.withLock { $0.add(data) } }
        return digest.withLock { $0.result }
    }

    private func read(_ file: PHAssetResource, _ take: @escaping @Sendable (Data) -> Void) async throws(ItemFileError) {
        do { try await file.read(take) } catch { throw ItemFileError(error) }
    }
}

extension PHAssetResource {
    /// Passes the file through `take`, piece by piece and in order, and keeps nothing of it. Photos answers once it has
    /// handed over the last piece. A piece that cannot be taken ends the read.
    /// - Parameter download: hears how much of a download from iCloud is done, from 0 to 1. Without it Photos may not
    ///   download.
    func read(
        download: (@Sendable (Double) -> Void)? = nil, _ take: @escaping @Sendable (Data) throws -> Void
    ) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = download != nil
        options.progressHandler = download
        let manager = PHAssetResourceManager.default()
        try await PhotosRequest<Void>.answer(cancel: manager.cancelDataRequest) { answer in
            manager.requestData(for: self, options: options) { @Sendable piece in
                do { try take(piece) } catch { answer(.failure(error)) }
            } completionHandler: { @Sendable error in
                answer(error.map(Result.failure) ?? .success(()))
            }
        }
    }
}

/// The length and digest of bytes that come in pieces.
struct RunningDigest {
    private var length: Int64 = 0
    private var hash = SHA256()

    mutating func add(_ data: Data) {
        length += Int64(data.count)
        hash.update(data: data)
    }

    var result: FileDigest {
        FileDigest(length: length, digest: hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
#endif
