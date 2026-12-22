import Foundation
import ImageIO

/// Decodes picture files, one at a time and on a thread of its own.
///
/// When iOS decodes a HEIC in software, the thread that asked for it waits until others have done the work. All tasks
/// share a few threads. If each of them waited like that, none would be left for the work, and the app would stand
/// still for good.
public actor PictureDecoder {
    public static let shared = PictureDecoder()

    private let queue = DispatchSerialQueue(label: "PictureDecoder")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// The picture a file holds, turned the right way up and ready to draw. It is never larger than the original.
    /// - Parameter longEdge: the most pixels on its longer side. Without any limit ImageIO makes a JPEG or a PNG no
    ///   larger than 10,000 pixels, so this one is beyond the picture of any camera.
    public func picture(in file: Data, longEdge: Int = 100_000) throws -> CGImage {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longEdge,
        ]
        guard let source = CGImageSourceCreateWithData(file as CFData, nil),
            let picture = CGImageSourceCreateThumbnailAtIndex(
                source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
        else { throw ItemFileError.failed("This picture cannot be read.") }
        return picture
    }
}
