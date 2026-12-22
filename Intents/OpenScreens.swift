import AppIntents
import LookTwiceCore

// Each of these opens a screen and does nothing else, as a link does. What becomes of a photo is decided there.

struct OpenMonths: AppIntent {
    static let title: LocalizedStringResource = "Open the month review"
    static let description = IntentDescription("Opens your photos month by month.")
    static let openAppWhenRun = true

    @Dependency var model: AppModel

    func perform() async throws -> some IntentResult {
        await model.open(.months)
        return .result()
    }
}

struct OpenDeleteQueue: AppIntent {
    static let title: LocalizedStringResource = "Open the delete queue"
    static let description = IntentDescription(
        "Opens what you marked for deletion, so that you can look at it once more.")
    static let openAppWhenRun = true

    @Dependency var model: AppModel

    func perform() async throws -> some IntentResult {
        await model.open(.queue)
        return .result()
    }
}

struct OpenLargestItems: AppIntent {
    static let title: LocalizedStringResource = "Open a list of largest items"
    static let description = IntentDescription("Opens one kind of item, the largest first.")
    static let openAppWhenRun = true

    @Parameter(title: "List", optionsProvider: OfferedLists()) var list: LargestItems
    @Dependency var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Open the largest \(\.$list)") }

    func perform() async throws -> some IntentResult {
        await model.open(list.place)
        return .result()
    }
}

enum LargestItems: String, AppEnum {
    case videos, screenRecordings, screenshots, livePhotos, utility

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "List of largest items"
    static let caseDisplayRepresentations: [LargestItems: DisplayRepresentation] = [
        .videos: "Videos", .screenRecordings: "Screen recordings", .screenshots: "Screenshots",
        .livePhotos: "Live Photos", .utility: "Utility images",
    ]

    var place: Place {
        switch self {
        case .videos: .videos
        case .screenRecordings: .screenRecordings
        case .screenshots: .screenshots
        case .livePhotos: .livePhotos
        case .utility: .utility
        }
    }
}

/// A list whose gate is closed is not offered. A shortcut made with another version can still name it, and then the
/// app opens where it was.
struct OfferedLists: DynamicOptionsProvider {
    func results() async throws -> [LargestItems] {
        let gates = Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json"))
        return LargestItems.allCases.filter { $0 != .utility || gates.utilityList }
    }
}
