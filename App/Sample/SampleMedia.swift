import AVFoundation
import ImageIO
import LookTwiceCore
import LookTwiceFake
import Photos

/// Pictures and films of the sample library, read from its files.
nonisolated struct SampleMedia: ItemMedia {
    private struct Film { let url, smaller, motion: URL? }

    private let library: FakeLibrary
    /// By the name of the original file, which is also how a copy names its original.
    private let films: [String: Film]

    init(library: FakeLibrary, manifest: SampleManifest) {
        self.library = library
        films = manifest.items.reduce(into: [:]) { films, item in
            func url(_ name: String?) -> URL? { name.flatMap { try? Bundle.main.sample($0) } }
            films[item.file] = Film(url: url(item.file), smaller: url(item.smaller), motion: url(item.motion))
        }
    }

    @concurrent func thumbnail(of item: ItemID, longEdge: Int) async -> CGImage? {
        guard let entry = library[item] else { return nil }
        if entry.item.media == .video {
            guard let film = film(of: entry.item) else { return nil }
            let frames = AVAssetImageGenerator(asset: AVURLAsset(url: film))
            frames.appliesPreferredTrackTransform = true
            frames.maximumSize = CGSize(width: longEdge, height: longEdge)
            return try? await frames.image(at: .zero).image
        }
        return picture(entry.content, longEdge: longEdge)
    }

    @concurrent func fullImage(of item: ItemID) async throws -> CGImage {
        if let entry = library[item], entry.item.media == .photo, let image = picture(entry.content, longEdge: 8192) {
            return image
        }
        guard let frame = await thumbnail(of: item, longEdge: 8192) else { throw ItemFileError.unavailable }
        return frame
    }

    @concurrent func livePhoto(of item: ItemID) async throws -> PHLivePhoto {
        guard let name = library[item]?.item.fileName, let film = films[name], let still = film.url,
            let motion = film.motion
        else { throw ItemFileError.unavailable }
        return try await withCheckedThrowingContinuation { answer in
            PHLivePhoto.request(
                withResourceFileURLs: [still, motion], placeholderImage: nil, targetSize: .zero, contentMode: .aspectFit
            ) { photo, facts in
                // A quick, rough version comes first. The last call brings the whole one or an error.
                if facts[PHLivePhotoInfoIsDegradedKey] as? Bool == true { return }
                if let photo { answer.resume(returning: photo) } else { answer.resume(throwing: ItemFileError.unavailable) }
            }
        }
    }

    func playerItem(of item: ItemID) async throws -> AVPlayerItem {
        guard let item = library[item]?.item, let film = film(of: item) else { throw ItemFileError.unavailable }
        return AVPlayerItem(url: film)
    }

    /// The file a video plays. A copy plays the smaller version of what it was made from.
    private func film(of item: LibraryItem) -> URL? {
        guard let name = item.fileName else { return nil }
        guard let copy = CopyName(name) else { return films[name]?.url }
        return films[copy.original]?.smaller ?? films[copy.original]?.url
    }

    private func picture(_ data: Data, longEdge: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longEdge,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
