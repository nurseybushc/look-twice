import AppIntents

/// Returns a number the app shared when it was last open, and says it. The app is not opened for it.
struct GetCount: AppIntent {
    static let title: LocalizedStringResource = "Get a count"
    static let description = IntentDescription(
        "Returns a number from the last time Look Twice was open: items in the delete queue, months left to review, or photos left out of the comparison.")

    @Parameter(title: "Count") var count: CountKind
    @Dependency var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Get the number of \(\.$count)") }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let counts = await model.sharedCounts else { throw NothingShared() }
        switch count {
        case .queued:
            return .result(
                value: counts.queued,
                dialog: "When Look Twice was last open, \(counts.queued) items were in the delete queue.")
        case .monthsLeft:
            return .result(
                value: counts.monthsLeft,
                dialog: "When Look Twice was last open, \(counts.monthsLeft) months were left to review.")
        case .skipped:
            return .result(
                value: counts.skipped,
                dialog: "When Look Twice was last open, \(counts.skipped) photos were left out of the comparison.")
        }
    }
}

enum CountKind: String, AppEnum {
    case queued, monthsLeft, skipped

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Count"
    static let caseDisplayRepresentations: [CountKind: DisplayRepresentation] = [
        .queued: "Items in the delete queue", .monthsLeft: "Months left to review",
        .skipped: "Photos left out of the comparison",
    ]
}

/// The app was not open yet, or can’t see the library any more. A zero would say that there is nothing to do.
struct NothingShared: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "There are no counts yet. Open Look Twice first." }
}
