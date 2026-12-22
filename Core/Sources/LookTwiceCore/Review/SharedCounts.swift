/// All that the widget and Shortcuts are told. It lies in a container outside the app's own, so it holds three
/// numbers and nothing that names a photo.
public struct SharedCounts: Hashable, Codable, Sendable {
    /// Items that hold a delete decision, also one that needs another look.
    public var queued = 0
    public var monthsLeft = 0
    /// Photos the similarity pass left out, for any reason.
    public var skipped = 0

    /// Nothing to report, as after losing Photos access.
    public init() {}

    public init(queue: QueueState, months: MonthReview, report: StorageReport) {
        queued = queue.decisions.count
        monthsLeft = months.monthsLeft
        skipped = report.coverage.allSkipped
    }
}
