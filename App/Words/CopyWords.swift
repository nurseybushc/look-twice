import LookTwiceCore
import SwiftUI

nonisolated extension CopyKind {
    var name: LocalizedStringResource {
        switch self {
        case .video1080: "Smaller video, 1080p"
        case .videoOwnSize: "Smaller video, same size"
        case .still: "Still photo"
        }
    }

    var line: LocalizedStringResource {
        switch self {
        case .video1080: "HEVC at 1080p. The picture gets smaller."
        case .videoOwnSize: "HEVC at the size it has now."
        case .still: "The Live Photo’s own photo, without its motion and sound."
        }
    }
}

nonisolated extension CopyStanding {
    /// How a copy stands toward its original.
    var name: LocalizedStringResource {
        switch self {
        case .replacement: "Checked"
        case .awaitingDigest: "Waiting to be read again"
        case .notChecked: "Not checked"
        case .failed: "Failed its check"
        case .changed: "Changed since its check"
        case .fromEarlierVersion: "Made from an earlier version"
        case .unfinished: "Still being made"
        }
    }

    var line: LocalizedStringResource {
        switch self {
        case .replacement: "This copy passed both checks."
        case .awaitingDigest: "Something touched this copy, so its file is read again before it counts. If it is only in iCloud, open it in Photos first."
        case .notChecked: "This pair is known from the copy’s file name only. No check of the copy is on record."
        case .failed: "This copy failed its check, so it does not replace its original."
        case .changed: "This copy changed after its check, so it does not replace its original."
        case .fromEarlierVersion: "The original changed after this copy was made."
        case .unfinished: "This copy is still being made."
        }
    }
}

nonisolated extension CopyRefusal {
    /// Why a job did not start. It stands in the list for as long as the user leaves it there.
    var line: LocalizedStringResource {
        switch self {
        case .switchedOff: "Smaller copies are switched off in this version."
        case .needsFullAccess: "Smaller copies need access to your whole library, because iOS hides albums otherwise."
        case .anotherJobRuns: "Another copy is being made. One runs at a time."
        case .unavailable: "This could not be found in your library."
        case .locked(let locks): locks.line ?? "It is in use right now."
        case .notOffered: "No smaller copy was offered for this."
        case .needsOverride: "This video is edited, and the copy makes the edits permanent."
        case .journalFailed: "The job could not be written down on this device, so it did not start. Check that there is some space left."
        }
    }
}

nonisolated extension CopyOffer {
    /// Why no copy is offered.
    var exclusionLine: LocalizedStringResource? {
        isUnread
            ? "This video is not on this device, so the app can’t see whether a copy would be smaller. Open it in Photos first."
            : exclusion?.line
    }
}

nonisolated extension CopyExclusion {
    var line: LocalizedStringResource {
        switch self {
        case .noSmallerKind: "Smaller copies are for videos and Live Photos."
        case .slowMotion: "Slow-motion videos are left out."
        case .cinematic: "Cinematic videos are left out."
        case .spatial: "Spatial videos are left out."
        case .liveEffect: "Live Photos with an effect are left out."
        case .logOrRAW: "Log and RAW videos are left out, because a smaller copy would lose what they are for."
        case .editedLivePhoto: "Edited Live Photos are left out, because no single file holds the edit and the rest."
        case .unreadable: "The app can’t read everything in this video, so it could not check a copy of it."
        case .locked: "It is in use right now."
        case .noSaving: "A copy would save little or nothing."
        case .unnamed: "Its file name can’t carry the mark that ties a copy to its original."
        }
    }
}

nonisolated extension CopyLoss {
    /// What will not carry over, said before the job starts.
    var line: LocalizedStringResource {
        switch self {
        case .motionAndSound: "The motion and the sound do not carry over."
        case .albums(let titles): "The copy can’t join these albums: \(titles.formatted())."
        case .captionAndKeywords: "A caption or keywords you added in Photos may not carry over."
        }
    }
}

nonisolated extension CopyFault {
    /// What a copy did not keep, or what went wrong.
    var line: LocalizedStringResource {
        switch self {
        case .notDownloaded: "The original could not be downloaded from iCloud."
        case .logOrRAW: CopyExclusion.logOrRAW.line
        case .unreadable: CopyExclusion.unreadable.line
        case .exportFailed: "The file could not be written."
        case .noSpace: "There was not enough space on this device."
        case .originalUnread: "The original could not be read again, so the copy could not be checked."
        case .notSmaller: "The copy would save too little."
        case .duration: "Its length differs."
        case .pixelSize, .stillSize: "Its picture size differs."
        case .frameRate: "Its frame rate differs."
        case .hdr: "Its HDR format differs."
        case .audio: "Its sound tracks differ."
        case .cameraTags: "Its camera details differ."
        case .stillBytes: "It is not the same file as the Live Photo’s own photo."
        case .originalUnavailable: "The original can’t be found any more."
        case .journalWriteFailed: "A step could not be written down on this device."
        case .saveFailed: "Photos did not save it."
        case .date: "Its date differs."
        case .place: "Its place differs."
        case .favorite: "Its favorite mark differs."
        case .albums: "It is missing from an album."
        case .stillFlags: "Its HDR or depth differs."
        case .fileName: "Photos does not report the name it was saved under."
        case .content: "Its file changed after it was saved."
        case .originalChanged: "The original changed while the copy was made."
        }
    }
}

nonisolated extension CopyRecord.End {
    /// How a job ended that saved nothing.
    var name: LocalizedStringResource {
        switch self {
        case .interrupted: "Interrupted"
        case .cancelled: "Cancelled"
        case .failed: "Failed"
        }
    }

    var lines: [LocalizedStringResource] {
        switch self {
        // The app closed, or it lost access to the whole library. If Photos saved the copy just before, the user has
        // hidden or deleted it since.
        case .interrupted: ["It was cut off before it was done, and no copy from it can be found."]
        case .cancelled: ["You stopped it. Nothing was saved."]
        case .failed(let faults):
            switch faults.first {
            // Photos was not asked for the name of a copy that it never got.
            case .fileName: [CopyExclusion.unnamed.line]
            case .duration, .pixelSize, .frameRate, .hdr, .audio, .cameraTags, .stillBytes:
                ["The new file does not match the original, so it was not saved."] + faults.prefix(1).map(\.line)
            case let fault: [fault?.line ?? "Nothing was saved."]
            }
        }
    }
}

nonisolated extension CopyProgress.Step {
    var line: LocalizedStringResource {
        switch self {
        case .preparing: "Getting ready"
        case .downloading: "Downloading the original from iCloud"
        case .exporting: "Writing the copy"
        case .checking: "Checking the file"
        case .saving: "Saving it to Photos"
        case .verifying: "Checking it in your library"
        }
    }
}

nonisolated extension CheckAgainRefusal {
    var line: LocalizedStringResource {
        switch self {
        case .switchedOff: "Smaller copies are switched off in this version."
        case .needsFullAccess: "Checking a copy needs access to your whole library."
        case .alreadyChecked: "This copy has been checked already."
        case .unavailable: "This copy could not be found."
        case .noOriginal: "Its original could not be found."
        case .livePhoto: "It is a Live Photo, so it is not a copy this app made."
        case .ambiguous: "Its name fits more than one item, so its original is not certain."
        case .madeFromEdited: "It was made from an edited original, and there is nothing to check it against."
        case .originalEdited: "Its original has been edited."
        case .notOnDevice: "One of the two files was not on this device. Open both in Photos first."
        case .unreadable: "One of the two files could not be read."
        case .changedMeanwhile: "Something changed while it was read. Try again."
        case .journalFailed: "The result could not be written down on this device."
        }
    }
}
