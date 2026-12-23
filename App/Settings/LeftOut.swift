import LookTwiceCore
import SwiftUI

nonisolated extension Gates {
    /// The settings say it, and so does the tour beside its question.
    static let deletesAreOff: LocalizedStringResource =
        "Deleting from your own library is switched off. Only sample photos can be deleted."

    /// What this version does not do yet, one line for each gate that is closed.
    var leftOut: [LocalizedStringResource] {
        var lines: [LocalizedStringResource] = []
        if !realDeletes { lines.append(Self.deletesAreOff) }
        if offeredLevels.isEmpty {
            lines.append("Look-alike groups are switched off.")
        } else {
            for level in GroupingLevel.allCases where levels[level] == nil { lines.append(level.leftOutLine) }
        }
        if faceBandWidth == nil { lines.append("Faces do not count when a keeper is suggested.") }
        if !onlyHere { lines.append("Groups do not point out a photo that shows more faces than its keeper.") }
        if !utilityList { lines.append("The list of utility images is hidden.") }
        if !copyJobs { lines.append(CopyRefusal.switchedOff.line) }
        if !rawQueueing { lines.append(Lock.rawUntested.line) }
        if !burstQueueing { lines.append(Lock.burstUntested.line) }
        return lines
    }
}

nonisolated extension GroupingLevel {
    fileprivate var leftOutLine: LocalizedStringResource {
        switch self {
        case .strict: "The Strict level for look-alike groups is not offered."
        case .standard: "The Standard level for look-alike groups is not offered."
        case .relaxed: "The Relaxed level for look-alike groups is not offered."
        }
    }
}
