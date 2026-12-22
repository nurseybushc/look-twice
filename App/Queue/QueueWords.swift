import LookTwiceCore
import SwiftUI

/// What a number of items is called: photos or videos when they are all of one kind.
nonisolated enum ItemNoun {
    case photos, videos, items

    init(_ media: some Sequence<LookTwiceCore.LibraryItem.Media>) {
        switch Set(media) {
        case [.photo]: self = .photos
        case [.video]: self = .videos
        default: self = .items
        }
    }

    func count(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos: "\(count) photos"
        case .videos: "\(count) videos"
        case .items: "\(count) items"
        }
    }

    func review(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos: "Review \(count) photos"
        case .videos: "Review \(count) videos"
        case .items: "Review \(count) items"
        }
    }

    /// Only for what Photos has confirmed.
    func removed(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos: "Removed \(count) photos"
        case .videos: "Removed \(count) videos"
        case .items: "Removed \(count) items"
        }
    }
}

nonisolated extension ItemSize {
    /// What several items take together. One estimate makes the whole number an estimate.
    static func total(of sizes: [ItemSize]) -> ItemSize {
        let source: Source =
            if sizes.contains(where: \.isEstimate) { .estimate }
            else if sizes.contains(where: { $0.source == .measured }) { .measured }
            else { .exact }
        return ItemSize(bytes: sizes.reduce(0) { $0 + $1.bytes }, source: source)
    }
}

nonisolated extension MemoryGaps.Entry {
    var name: String {
        switch span {
        case .day: start.formatted(.dateTime.day().month(.wide).year())
        case .month: start.formatted(.dateTime.month(.wide).year())
        }
    }

    var line: LocalizedStringResource {
        "This list removes every photo and video from \(name) that this app can see."
    }
}

nonisolated extension OnlyHere {
    var note: LocalizedStringResource { "\(faces) faces here, \(keeperFaces) in the keeper" }
}

nonisolated extension ReviewStatement {
    var symbol: String {
        switch self {
        case .everyDevice: "icloud"
        case .recentlyDeleted: "clock"
        case .sharedLibrary: "person.2"
        case .livePhotos: "livephoto"
        case .rawPhotos: "camera.aperture"
        case .originalsWithCopy: "arrow.down.right.and.arrow.up.left"
        case .onlyVersions: "1.circle"
        case .supportMayBeGone: "questionmark.circle"
        }
    }
}

extension Mark {
    /// The marks of an item on a screen where every item is queued, which leaves out the one that says so.
    /// The files of a RAW photo get a line of their own there, because a delete takes them all.
    static func besidesQueued(for row: AssetRow, in session: Session) -> [Mark] {
        let marks = all(for: row, in: session).dropFirst(session.queue.decisions[row.id] == nil ? 0 : 1)
        return marks.map { $0.symbol == Protection.raw.symbol ? .protected(.raw) : $0 }
    }
}
