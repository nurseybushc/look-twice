import LookTwiceCore
import SwiftUI

// What Core reports, in words. Each value has its words in one place, so one thing is called the same on
// every screen and a translator meets it once.

nonisolated extension StaleReason {
    /// Why a queued item needs another look. The reason stays when its cause is gone again, so each line tells what
    /// happened and none says what is so now.
    var line: LocalizedStringResource {
        switch self {
        case .edited: "It changed in Photos after you queued it."
        case .favorited: "It was marked as a favorite after you queued it."
        case .becameProtected: "It became protected after you queued it."
        case .changedWhileProtected: "You queued it although it was protected, and it changed in Photos after that."
        case .becameLocked: "It was locked after you queued it."
        case .keeperUnavailable: "Its keeper could not be found at some point after you queued this."
        case .keeperEdited: "Its keeper changed in Photos after you queued this."
        case .keeperQueued: "Its keeper was marked for deletion after you queued this."
        case .keeperIsItsCopy: "Its keeper turned out to be a smaller copy of it."
        case .regrouped: "Its group changed after you queued this."
        case .lastOfGroup: "Every photo of its group was queued, so this one needs another look."
        case .copyUnavailable: "Its smaller copy could not be found at some point after you queued this."
        case .copyChanged: "Its smaller copy stopped counting as a replacement after you queued this."
        }
    }
}

nonisolated extension Lock {
    /// Why nothing can be done with one item or several right now. Only for a lock that is looked up at that moment.
    var line: LocalizedStringResource {
        switch self {
        case .rawUntested: "RAW photos can’t be deleted in this version."
        case .burstUntested: "Burst photos can’t be deleted in this version."
        case .unresolvedAttempt: "Photos has not answered the last delete request yet."
        case .otherHalfUnresolved: "Photos has not answered a request to delete the copy or the original."
        case .copyJob: "A smaller copy is being made."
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

    /// Why an item is asked about before it is queued.
    var line: LocalizedStringResource {
        switch self {
        case .favorite: "Protected because it is one of your favorites."
        case .edited: "Protected because you edited it. Its original goes with it."
        case .raw: "Protected because it is a RAW photo. Every file in it goes together."
        case .burstPick: "Protected because you picked it in its burst."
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
        (sorted().map(\.line) + ["Queue it anyway?"]).map { String(localized: $0) }.joined(separator: " ")
    }
}

nonisolated extension DecisionRefusal {
    var line: LocalizedStringResource {
        switch self {
        case .unavailable: "What you chose can’t be found in your library any more."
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
            lines.append(
                """
                The other version of what you queued has left the queue. A copy and its original are never deleted \
                together.
                """)
        }
        if !skippedProtected.isEmpty { lines.append("\(skippedProtected.count) protected photos were left out.") }
        if !skippedLocked.isEmpty {
            lines.append("\(skippedLocked.count) photos that can’t be deleted right now were left out.")
        }
        let orphaned = stale.values.count { $0 == .keeperQueued }
        if orphaned > 0 { lines.append("You queued the keeper of \(orphaned) photos, so they need another look now.") }
        if stale.values.contains(.lastOfGroup) {
            lines.append("Every photo of a group is queued now, so its keeper is held back.")
        }
        if stale.values.contains(.copyUnavailable) {
            lines.append("Its smaller copy can’t be found any more, so it needs another look.")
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
    /// Why an item is held back, at the moment the app finds that out.
    var line: LocalizedStringResource {
        switch self {
        case .stale(let reason): reason.line
        case .locked(let locks): locks.line ?? "It can’t be deleted right now."
        case .copyBeingChecked:
            """
            Something touched its smaller copy, so that copy is read again before it counts. If it is only in iCloud, \
            open it in Photos first.
            """
        }
    }

    /// The same later on, while the list it was left out of is on screen. A lock can be gone by then.
    func line(now locks: Set<Lock>) -> LocalizedStringResource {
        guard case .locked(let earlier) = self else { return line }
        return earlier.intersection(locks).line ?? "It was locked when you opened this list."
    }
}

nonisolated extension ReviewRefusal {
    var line: LocalizedStringResource {
        switch self {
        case .nothingToSend: "Nothing in this batch can be deleted right now."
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
        // It can be in the list, or a keeper or copy that the list rests on.
        case .changed: "Something changed after this list was opened, so nothing was sent. Go back to the queue and review it again."
        case .journalFailed: "The request could not be written down on this device, so nothing was sent. Check that there is some space left."
        case .deletesSwitchedOff: "This version can’t delete from your library yet."
        }
    }
}
