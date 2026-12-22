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

    /// Only for what Photos has confirmed. In the tour, the line below says whose items they were.
    func removed(_ count: Int, inTheTour isSample: Bool) -> LocalizedStringResource {
        switch self {
        case .photos where isSample: "Removed \(count) photos"
        case .videos where isSample: "Removed \(count) videos"
        case .items where isSample: "Removed \(count) items"
        case .photos: "Removed \(count) photos from your library"
        case .videos: "Removed \(count) videos from your library"
        case .items: "Removed \(count) items from your library"
        }
    }

    /// What was removed in the sample tour. No form says a number, so one and several are all a language needs.
    func samples(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos where count == 1: "This was a sample photo. Nothing in your own library was touched."
        case .photos: "These were sample photos. Nothing in your own library was touched."
        case .videos where count == 1: "This was a sample video. Nothing in your own library was touched."
        case .videos: "These were sample videos. Nothing in your own library was touched."
        case .items: "These were sample items. Nothing in your own library was touched."
        }
    }
}

nonisolated extension Attempt {
    /// While Photos has not answered. The next start of the app ends the wait. But where Photos is stuck, the next
    /// request gets no answer either until the device is restarted.
    var line: LocalizedStringResource {
        """
        A request to delete \(items.count) items is open. Until Photos answers, nothing else is sent. If no answer \
        comes, restart this device. Look Twice checks these items when it next opens.
        """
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
