/// A size worked out from pixel size, duration and media type, for an item whose files nobody has measured.
///
/// It puts a list in a useful order until something better is known. The codec, the bitrate and the frame rate
/// all matter and none of them is known here, so a single video can take many times what this says.
enum SizeEstimate {
    // Bytes for each pixel.

    /// Apple gives about 25 MB for a ProRAW photo of 12 megapixels and 75 MB for one of 48, which is 2.1 and
    /// 1.5 bytes (support.apple.com/119916). This lies between.
    private static let raw = 1.8
    /// The same page puts ProRAW at 10 to 12 times a HEIF or JPEG file, so a twelfth to a tenth of 2.1 bytes.
    private static let still = 0.19
    /// Apple gives no figure. A screenshot is a PNG, which loses nothing: plain areas take almost no room and
    /// pictures a lot. This is our own guess between the two.
    private static let screenshot = 0.3

    /// The part of a camera video's rate that a screen recording takes. Apple gives no figure. Most of a screen
    /// stands still from one frame to the next, so this is our own guess.
    private static let screenRecording = 0.5

    /// iOS says under Settings, Camera, Record Video what a minute of HEVC takes at 30 frames a second: 40 MB at
    /// 720p, 60 MB at 1080p, 170 MB at 4K. All three lie on one line.
    private static func video(seconds: Double, pixels: Double) -> Double { seconds * (390_000 + 0.295 * pixels) }

    /// A Live Photo's video runs from 1.5 seconds before the picture to 1.5 seconds after it
    /// (support.apple.com/104966). Photos does not say its pixel size, so it is taken for 1080p.
    private static let livePhotoVideo = video(seconds: 3, pixels: 1920 * 1080)

    static func bytes(of item: LibraryItem) -> Int64 {
        let pixels = Double(item.pixelWidth) * Double(item.pixelHeight)
        let bytes: Double
        if item.media == .video {
            bytes = video(seconds: item.duration, pixels: pixels)
                * (item.traits.contains(.screenRecording) ? screenRecording : 1)
        } else if item.isRAW {
            bytes = pixels * raw
        } else if item.traits.contains(.screenshot) {
            bytes = pixels * screenshot
        } else {
            bytes = pixels * still + (item.isLive ? livePhotoVideo : 0)
        }
        // A damaged video can report any duration, and converting an endless one, or one that is not a number,
        // would crash the app each time it reads the library. Nothing in a photo library takes a terabyte.
        return Int64(Double.minimum(Double.maximum(bytes, 0), 1e12))
    }
}
