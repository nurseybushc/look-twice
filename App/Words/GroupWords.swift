import LookTwiceCore
import SwiftUI

nonisolated extension PhotoGroup.Reason {
    /// Why the group's keeper is the keeper.
    var keeperLine: LocalizedStringResource {
        switch self {
        case .chosenByUser: "You chose this keeper."
        case .field(.marked): "Suggested because you favorited or picked it."
        case .field(.edited): "Suggested because you edited it."
        case .field(.faces): "Suggested because its weakest face scores higher."
        case .field(.aesthetics): "Suggested because it scores higher overall."
        case .field(.pixels): "Suggested because it has more pixels."
        // The last two fields only break ties, so the line claims nothing about quality.
        case .field(.captureTime): "It ranks level with the next one. The later one is suggested."
        case .field(.identifier): "It ranks level with the next one."
        }
    }

    /// What the keeper has over another photo of its group.
    var otherLine: LocalizedStringResource {
        switch self {
        case .chosenByUser: "You chose another keeper."
        case .field(.marked): "You favorited or picked the keeper, not this one."
        case .field(.edited): "You edited the keeper, not this one."
        case .field(.faces): "The keeper’s weakest face scores higher."
        case .field(.aesthetics): "The keeper scores higher overall."
        case .field(.pixels): "The keeper has more pixels."
        case .field(.captureTime): "Ranks level with the keeper, which was taken later."
        case .field(.identifier): "Ranks level with the keeper."
        }
    }
}

nonisolated extension AssetRow {
    /// Its width and height.
    var pixels: String {
        [pixelWidth, pixelHeight].map { $0.formatted(.number.grouping(.never)) }.joined(separator: " × ")
    }
    var spokenPixels: LocalizedStringResource { "\(pixelWidth) by \(pixelHeight) pixels" }
}

nonisolated extension OnlyHere {
    /// A person may be in this photo only.
    var note: LocalizedStringResource { "\(faces) faces here, \(keeperFaces) in the keeper" }
}

nonisolated extension GroupingLevel {
    var name: LocalizedStringResource {
        switch self {
        case .strict: "Strict"
        case .standard: "Standard"
        case .relaxed: "Relaxed"
        }
    }

    var line: LocalizedStringResource {
        switch self {
        case .strict: "Groups only photos that look nearly alike."
        case .standard: "Groups shots of one moment."
        case .relaxed: "Groups looser look-alikes too, so look more closely."
        }
    }
}

nonisolated extension AnalysisSkip {
    /// Why photos were left out of the comparison.
    var line: LocalizedStringResource {
        switch self {
        case .noLocalPreview: "No preview on this device"
        case .excludedType: "Screenshots, bursts, RAW photos and photos with no date"
        case .copyOfItemInView: "Smaller copies whose original is here"
        case .failed: "Could not be read"
        }
    }
}
