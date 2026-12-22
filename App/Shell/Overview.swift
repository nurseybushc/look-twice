import Foundation
import LookTwiceCore

/// The lists, the report and the months, as the screens show them. In a large library working them out
/// takes longer than a frame, so it happens away from the screen, a moment behind the index and the queue.
nonisolated struct Overview: Sendable {
    var lists: [TriageList.Kind: TriageList] = [:]
    var report = StorageReport(rows: [:], queue: QueueState())
    var months = MonthReview(rows: [:], queue: QueueState(), progress: [:], calendar: .current)
    var counts = SharedCounts()
    /// Newest first.
    var groupsToReview: [PhotoGroup.ID] = []
    /// Groups the user kept whole. Newest first.
    var groupsReviewed: [PhotoGroup.ID] = []
    /// Where each group stands among the queue's groups, so a card finds its own without a search.
    var groupPlaces: [PhotoGroup.ID: Int] = [:]
    /// Where each photo stands among those of its group that are in view, as the group screen counts them.
    var placesInGroup: [ItemID: (number: Int, count: Int)] = [:]
    /// Copies and copy jobs. Newest first.
    var copies: [CopyListEntry] = []

    init() {}

    @concurrent static func of(
        _ index: IndexState, _ queue: QueueState, _ status: EngineStatus, _ jobs: [CopyRecord], gates: Gates
    ) async -> Overview {
        var overview = Overview()
        overview.lists = Dictionary(
            uniqueKeysWithValues: TriageList.all(rows: index.rows, gates: gates).map { ($0.kind, $0) })
        overview.report = StorageReport(rows: index.rows, queue: queue)
        overview.months = MonthReview(
            rows: index.rows, queue: queue, progress: status.app.months, calendar: .current)
        overview.counts = SharedCounts(queue: queue, months: overview.months, report: overview.report)
        let groups = queue.groups
            .map { (group: $0, date: index.rows[$0.members[0]]?.capturedAt ?? .distantPast) }
            .sorted { ($1.date, $0.group.id.rawValue) < ($0.date, $1.group.id.rawValue) }
            .map(\.group)
        overview.groupsToReview = groups.filter { !$0.isReviewed }.map(\.id)
        overview.groupsReviewed = groups.filter(\.isReviewed).map(\.id)
        overview.groupPlaces = Dictionary(uniqueKeysWithValues: queue.groups.enumerated().map { ($1.id, $0) })
        for group in queue.groups {
            let inView = group.members.filter { index.rows[$0] != nil }
            // One alone is no group on any screen.
            for (place, item) in inView.enumerated() where inView.count > 1 {
                overview.placesInGroup[item] = (place + 1, inView.count)
            }
        }
        if gates.copyJobs {
            overview.copies = CopyListEntry.all(rows: index.rows, records: jobs, pairs: queue.pairs)
        }
        return overview
    }
}

extension Session {
    /// The name of an item by ear. The photos of a group were taken at nearly the same time, so their type and date
    /// don't tell them apart. The place in the group does, and it is the number the group screen shows.
    func spokenName(of row: AssetRow) -> String {
        guard let place = overview.placesInGroup[row.id] else { return row.spokenName }
        return "\(row.spokenName), \(String(localized: "\(place.number) of \(place.count)"))"
    }
}
