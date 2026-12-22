import AVFoundation
import LookTwiceCore
import Photos
import SwiftUI

/// Pictures, and what plays. Photos answers for the real library, and bundled files for the sample one.
protocol ItemMedia: ItemImages {
    /// The original with its motion and sound. The user asked for it, so iOS may download it.
    func livePhoto(of item: ItemID) async throws -> PHLivePhoto
    /// The user asked for it, so iOS may download it.
    func playerItem(of item: ItemID) async throws -> AVPlayerItem
}

/// The pictures of one session, with the latest ones kept in memory.
final class Pictures {
    let media: any ItemMedia
    private let cache = NSCache<NSString, CGImage>()
    /// More than any preview on the device has to give. Beyond it there is the original, for whoever asks.
    private static let longestEdge = 2048

    init(_ media: any ItemMedia) {
        self.media = media
        cache.totalCostLimit = 80_000_000
    }

    /// A picture whose long edge is about this many pixels. nil when this device holds none.
    func thumbnail(of row: AssetRow, longEdge: Int) async -> CGImage? {
        // Rounded up in steps, so rows of nearly the same height share one picture.
        let size = min(max(128, (longEdge + 127) / 128 * 128), Self.longestEdge)
        let key = "\(row.id) \(row.state.modifiedAt?.timeIntervalSinceReferenceDate ?? 0) \(size)" as NSString
        if let known = cache.object(forKey: key) { return known }
        guard let image = await media.thumbnail(of: row.id, longEdge: size) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

/// An item's picture, filling the space it is given. It never downloads anything.
struct ItemPicture: View {
    let item: ItemID
    var contentMode = ContentMode.fill

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?
    @State private var isMissing = false
    @State private var side = 0.0

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: scale).resizable().aspectRatio(contentMode: contentMode)
                } else if isMissing {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                }
            }
            .clipped()
            // Clipping hides what sticks out and leaves it in reach of a finger and of VoiceOver.
            .contentShape([.interaction, .accessibility], .rect)
            .onGeometryChange(for: Double.self) { max($0.size.width, $0.size.height) } action: { side = $0 }
            .task(id: Request(item: item, state: row?.state, side: side)) {
                guard let row, side > 0 else { return }
                let found = await session.pictures.thumbnail(of: row, longEdge: Int(side * scale))
                // A request for an earlier size or item can be answered after the one that replaced it.
                guard !Task.isCancelled else { return }
                image = found
                isMissing = image == nil
            }
            // The row or card around it says what it is.
            .accessibilityHidden(true)
    }

    private var row: AssetRow? { session.index.rows[item] }

    private struct Request: Equatable {
        let item: ItemID
        let state: ItemState?
        let side: Double
    }
}
