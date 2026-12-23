import LookTwiceCore
import SwiftUI

extension TriageList.Kind {
    var place: Place {
        switch self {
        case .videos: .videos
        case .screenRecordings: .screenRecordings
        case .screenshots: .screenshots
        case .livePhotos: .livePhotos
        case .utility: .utility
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
        case .videos: ItemCategory.videos.countName(count)
        case .screenRecordings: ItemCategory.screenRecordings.countName(count)
        case .screenshots: ItemCategory.screenshots.countName(count)
        case .livePhotos: ItemCategory.livePhotos.countName(count)
        case .utility: "\(count) utility images"
        }
    }
}

extension ItemCategory {
    func countName(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos: "\(count) photos"
        case .livePhotos: "\(count) Live Photos"
        case .screenshots: "\(count) screenshots"
        case .videos: "\(count) videos"
        case .screenRecordings: "\(count) screen recordings"
        }
    }
}
