import LookTwiceCore
import SwiftUI

// What Core reports, in words. Each value has its words in one place, so one thing is called the same on
// every screen and a translator meets it once.

nonisolated extension StaleReason {
    /// Why a queued item needs another look.
    var line: LocalizedStringResource {
        switch self {
        case .edited: "It changed in Photos after you queued it."
        case .favorited: "You marked it as a favorite after you queued it."
        case .becameProtected: "It became protected after you queued it."
        case .changedWhileProtected: "You queued it although it is protected, and it has changed in Photos since."
        // The lock may be gone again. While it is there it has a line of its own.
        case .becameLocked: "It was locked after you queued it."
        case .keeperUnavailable: "Its keeper can’t be found any more."
        case .keeperEdited: "Its keeper changed in Photos after you queued this."
        case .keeperQueued: "Its keeper is marked for deletion too."
        case .keeperIsItsCopy: "Its keeper is a smaller copy of it."
        case .regrouped: "Its group has changed, and it has another keeper now or none."
        case .lastOfGroup: "Every photo of its group is queued, so this one is held back."
        case .copyUnavailable: "Its smaller copy can’t be found any more."
        case .copyChanged: "Its smaller copy no longer counts as a replacement."
        }
    }
}

nonisolated extension Lock {
    var line: LocalizedStringResource {
        switch self {
        case .rawUntested: "RAW photos can’t be deleted in this version."
        case .burstUntested: "Burst photos can’t be deleted in this version."
        case .unresolvedAttempt: "Photos has not answered a request to delete it."
        case .otherHalfUnresolved: "Photos has not answered a request to delete its copy or its original."
        case .copyJob: "A smaller copy of it is being made."
        }
    }
}

nonisolated extension Set<Lock> {
    /// The lock that matters most, for a place with room for one line.
    var line: LocalizedStringResource? { self.min()?.line }
}

nonisolated extension Protection {
    var name: LocalizedStringResource {
        switch self {
        case .favorite: "Favorite"
        case .edited: "Edited"
        case .raw: "RAW"
        case .burstPick: "Picked in its burst"
        }
    }

    var symbol: String {
        switch self {
        case .favorite: "heart.fill"
        case .edited: "slider.horizontal.3"
        case .raw: "camera.aperture"
        case .burstPick: "checkmark.circle"
        }
    }
}

nonisolated extension Set<Protection> {
    /// The question before a protected item is queued all the same. It names every reason to keep the item,
    /// because the answer covers all of them.
    var overrideQuestion: String {
        let reasons = sorted().map { protection -> LocalizedStringResource in
            switch protection {
            case .favorite: "This is one of your favorites."
            case .edited: "You edited this. Its original goes with it."
            case .raw: "This is a RAW photo. Every file in it goes."
            case .burstPick: "You picked this photo in its burst."
            }
        }
        return (reasons + ["Queue it anyway?"]).map { String(localized: $0) }.joined(separator: " ")
    }
}

nonisolated extension DecisionRefusal {
    var line: LocalizedStringResource {
        switch self {
        case .unavailable: "This can’t be found in your library any more."
        case .locked(let locks): locks.line ?? "It can’t be deleted right now."
        case .needsOverride: "This is protected, so it is only queued when you ask for it by itself."
        case .keeperQueued: "The keeper of this group is marked for deletion. Keep it or choose another first."
        case .regrouped: "This group has changed. Look at it again."
        case .notAReplacement(let standing): standing.line
        }
    }
}

nonisolated extension DecisionEffect {
    /// What a tap did besides the obvious.
    var lines: [LocalizedStringResource] {
        var lines: [LocalizedStringResource] = []
        if !released.isEmpty {
            lines.append("Its other version left the queue. A copy and its original are never deleted together.")
        }
        if !skippedProtected.isEmpty { lines.append("\(skippedProtected.count) protected photos were left out.") }
        if !skippedLocked.isEmpty {
            lines.append("\(skippedLocked.count) photos that can’t be deleted right now were left out.")
        }
        let orphaned = stale.values.count { $0 == .keeperQueued }
        if orphaned > 0 { lines.append("\(orphaned) photos were queued against this one and need another look now.") }
        if stale.values.contains(.lastOfGroup) {
            lines.append("Every photo of this group is queued now, so its keeper is held back.")
        }
        return lines
    }
}

nonisolated extension DecisionSource {
    /// The heading of its part of the queue.
    var name: LocalizedStringResource {
        switch self {
        case .groups: "From similar photos"
        case .compare: "From Compare"
        case .videos: "From videos"
        case .screenRecordings: "From screen recordings"
        case .screenshots: "From screenshots"
        case .livePhotos: "From Live Photos"
        case .utility: "From utility images"
        case .months: "From months"
        case .copies: "From smaller copies"
        }
    }
}

nonisolated extension HoldReason {
    var line: LocalizedStringResource {
        switch self {
        case .stale(let reason): reason.line
        case .locked(let locks): locks.line ?? "It can’t be deleted right now."
        case .copyBeingChecked: "Its smaller copy was touched and is being read again."
        }
    }
}

nonisolated extension ReviewRefusal {
    var line: LocalizedStringResource {
        switch self {
        case .nothingToSend: "None of these can be deleted right now."
        case .mixesRAW: "RAW photos are deleted in a batch of their own."
        case .rawGoesLast: "RAW photos go last. Delete or keep the rest of the queue first."
        }
    }
}

nonisolated extension SendRefusal {
    /// Why Confirm sent nothing.
    var line: LocalizedStringResource {
        switch self {
        case .noOpenReview: "This list is no longer open. Go back to the queue and review it again."
        case .attemptUnresolved: "Photos has not answered the last request yet, so nothing else is sent."
        case .needsSharedLibraryTick: "Tick the statement about your Shared Library first."
        case .changed: "Something in this list changed, so nothing was sent. The photos are back in the queue."
        case .journalFailed: "The request could not be written down on this device, so nothing was sent. Check that there is some space left."
        case .deletesSwitchedOff: "This version can’t delete from your library yet. Nothing was sent."
        }
    }
}
