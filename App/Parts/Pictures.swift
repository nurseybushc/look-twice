import AVFoundation
import LookTwiceCore
import Photos
import SwiftUI

/// Pictures, and what plays. Photos answers for the real library, and bundled files for the sample one.
protocol ItemMedia: Sendable {
    /// Never downloads.
    func thumbnail(of item: ItemID, longEdge: Int) async -> CGImage?
    /// The user asked for it, so iOS may download it.
    func fullImage(of item: ItemID) async throws -> CGImage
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
    private static let step = 128

    init(_ media: any ItemMedia) {
        self.media = media
        cache.totalCostLimit = 80_000_000
    }

    /// A picture whose long edge is about this many pixels. nil when this device holds none.
    func thumbnail(of row: AssetRow, longEdge: Int) async -> CGImage? {
        let size = Self.size(for: longEdge), key = Self.key(row, size)
        if let known = cache.object(forKey: key) { return known }
        guard let image = await media.thumbnail(of: row.id, longEdge: size) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// The best picture in memory that is no larger than this, for the moment until the right one is read.
    func known(of row: AssetRow, longEdge: Int) -> CGImage? {
        stride(from: Self.size(for: longEdge), to: 0, by: -Self.step).lazy
            .compactMap { self.cache.object(forKey: Self.key(row, $0)) }.first
    }

    /// Rounded up in steps, so rows of nearly the same height share one picture.
    private static func size(for longEdge: Int) -> Int {
        min(max(step, (longEdge + step - 1) / step * step), longestEdge)
    }

    private static func key(_ row: AssetRow, _ size: Int) -> NSString {
        "\(row.id) \(row.state.modifiedAt?.timeIntervalSinceReferenceDate ?? 0) \(size)" as NSString
    }
}

/// An item's picture, filling the space it is given. It never downloads anything.
struct ItemPicture: View {
    let item: ItemID
    var contentMode = ContentMode.fill

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var scale
    /// With its item. A view that goes on to another photo must not show the last one under its name.
    @State private var found: (item: ItemID, image: CGImage?)?
    @State private var side = 0.0

    var body: some View {
        let found = found?.item == item ? found : nil
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image = found == nil ? known : found?.image {
                    Image(decorative: image, scale: scale).resizable().aspectRatio(contentMode: contentMode)
                } else if found != nil {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                }
            }
            .clipped()
            // Clipping hides what sticks out and leaves it in reach of a finger and of VoiceOver.
            .contentShape([.interaction, .accessibility], .rect)
            .onGeometryChange(for: Double.self) { max($0.size.width, $0.size.height) } action: { side = $0 }
            // Each request has a view of its own. SwiftUI leaves out what `task(id:)` and `onChange` would do from the
            // third change within one frame on, as when a layout settles, and the picture would stay the first one.
            .background {
                Color.clear
                    .task {
                        guard let row, side > 0 else { return }
                        let image = await session.pictures.thumbnail(of: row, longEdge: Int(side * scale))
                        // A request for an earlier size or item can be answered after the one that replaced it.
                        if !Task.isCancelled { self.found = (row.id, image) }
                    }
                    .id(Request(item: item, state: row?.state, side: side))
                    // The last one leaves at once, whatever is animated.
                    .transition(.identity)
            }
            // The row or card around it says what it is.
            .accessibilityHidden(true)
    }

    private var row: AssetRow? { session.index.rows[item] }
    private var known: CGImage? { row.flatMap { session.pictures.known(of: $0, longEdge: Int(side * scale)) } }

    private struct Request: Hashable {
        let item: ItemID
        let state: ItemState?
        let side: Double
    }
}
