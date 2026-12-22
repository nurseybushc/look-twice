import LookTwiceCore
import SwiftUI

extension TriageList.Kind {
    init?(_ place: Place) {
        switch place {
        case .videos: self = .videos
        case .screenRecordings: self = .screenRecordings
        case .screenshots: self = .screenshots
        case .livePhotos: self = .livePhotos
        case .utility: self = .utility
        default: return nil
        }
    }

    var emptyName: LocalizedStringResource {
        switch self {
        case .videos: "No videos"
        case .screenRecordings: "No screen recordings"
        case .screenshots: "No screenshots"
        case .livePhotos: "No Live Photos"
        case .utility: "No utility images"
        }
    }

    func countName(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .videos: "\(count) videos"
        case .screenRecordings: "\(count) screen recordings"
        case .screenshots: "\(count) screenshots"
        case .livePhotos: "\(count) Live Photos"
        case .utility: "\(count) utility images"
        }
    }
}

nonisolated extension Protection {
    /// Why an item is asked about before it is queued.
    var line: LocalizedStringResource {
        switch self {
        case .favorite: "Protected because it is one of your favorites."
        case .edited: "Protected because you edited it. Its original goes with it."
        case .raw: "Protected because it is a RAW photo. Every file in it goes together."
        case .burstPick: "Protected because you picked it in its burst."
        }
    }
}
