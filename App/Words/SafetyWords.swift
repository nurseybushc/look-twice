import LookTwiceCore
import SwiftUI

// The statements of the final review, its three notices that ask for a second look, and what is said when something that
// a delete rested on is gone. Their English is in Safety.xcstrings and nowhere else: a person approves each sentence,
// and a fluent reader checks it in every other language. What became of a request is told in the app's own words, below
// and in ResultScreen.swift.

nonisolated extension ReviewStatement {
    /// The statement itself. `details` names the items it is about.
    var line: LocalizedStringResource {
        switch self {
        case .everyDevice: LocalizedStringResource("statement.everyDevice", table: "Safety")
        case .recentlyDeleted: LocalizedStringResource("statement.recentlyDeleted", table: "Safety")
        case .sharedLibrary: LocalizedStringResource("statement.sharedLibrary", table: "Safety")
        case .livePhotos: LocalizedStringResource("statement.livePhoto", table: "Safety")
        case .rawPhotos: LocalizedStringResource("statement.raw", table: "Safety")
        case .originalsWithCopy: LocalizedStringResource("statement.originalWithCopy", table: "Safety")
        case .onlyVersions: LocalizedStringResource("statement.onlyVersion", table: "Safety")
        case .supportMayBeGone: LocalizedStringResource("statement.supportMayBeGone", table: "Safety")
        }
    }

    var needsTick: Bool { if case .sharedLibrary(true) = self { true } else { false } }
}

nonisolated enum SafetyWords {
    /// Follows the statement about an original with a copy, once for each copy that is no tested replacement.
    static func untested(_ item: String) -> LocalizedStringResource {
        LocalizedStringResource("statement.untestedCopy \(item)", table: "Safety")
    }
    /// Follows the same statement for a user who shares a library.
    static let personalLibraryOnly = LocalizedStringResource("statement.personalLibraryOnly", table: "Safety")
    /// On the result screen, when something the batch rested on was already gone.
    static func missingSupports(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("result.missingSupports \(count)", table: "Safety")
    }

    // MARK: Second looks

    /// - Parameter time: a day or a month.
    static func emptied(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("secondLook.emptied \(time)", table: "Safety")
    }
    /// Follows the days and months that are named.
    static func alsoEmptied(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("secondLook.alsoEmptied \(count)", table: "Safety")
    }
    static let notCounted = LocalizedStringResource("secondLook.notCounted", table: "Safety")
    static func onlyHere(_ faces: Int, inKeeper: Int) -> LocalizedStringResource {
        LocalizedStringResource("secondLook.onlyHere \(faces) \(inKeeper)", table: "Safety")
    }
    /// Beside the button that plays the original.
    static let silentStill = LocalizedStringResource("secondLook.silentStill", table: "Safety")
}

nonisolated extension AttemptSummary {
    /// What is said of the items that were out of sight when the request ended without a yes.
    var notCheckableLine: LocalizedStringResource {
        "\(notCheckable) items could not be checked. They may be deleted, hidden or out of this app’s reach. Look in Photos, under Recently Deleted and Hidden."
    }
}

nonisolated extension Notice {
    var title: LocalizedStringResource {
        switch self {
        case .attemptSettled: "A request ended without an answer"
        case .keptItemMissing: LocalizedStringResource("notice.keptItemMissing.title", table: "Safety")
        case .copyMayBeSaved: "A copy may have been saved"
        case .libraryReplaced: "This is a different photo library"
        }
    }

    var line: LocalizedStringResource {
        switch self {
        // The app could not read what it had written down about the request.
        case .attemptSettled(let attempt) where attempt.count == 0:
            "What this app noted about it can’t be read any more. To see whether anything was deleted, look in Photos, under Recently Deleted."
        case .attemptSettled(let attempt) where attempt.notCheckable > 0:
            attempt.notCheckableLine
        case .attemptSettled:
            "Nothing had been deleted when this app checked. Everything on its list was still in your library."
        case .keptItemMissing(_, let sentAt, let count, let missing):
            LocalizedStringResource(
                "notice.keptItemMissing \(missing) \(count) \(sentAt.formatted(date: .long, time: .shortened))",
                table: "Safety")
        case .copyMayBeSaved:
            "Photos access changed while a smaller copy was being made. If it was saved, you will find it in Photos."
        case .libraryReplaced:
            "Everything this app had noted about the old one was erased, so it reads your photos again from the start."
        }
    }
}
