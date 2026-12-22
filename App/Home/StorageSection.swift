import LookTwiceCore
import SwiftUI

/// What takes space, by kind, largest first.
struct StorageSection: View {
    @Environment(Session.self) private var session

    var body: some View {
        let report = session.overview.report
        let kinds = ItemCategory.allCases
            .compactMap { kind in report.categories[kind].map { (kind: kind, total: $0) } }
            .filter { $0.total.count > 0 }
            .sorted { $0.total.size.bytes > $1.total.size.bytes }
        Section {
            ForEach(kinds, id: \.kind) { kind, total in
                StorageRow(
                    name: kind.name, count: kind.countLine(total.count), size: total.size,
                    share: Double(total.size.bytes) / Double(max(1, report.library.size.bytes)))
            }
            StorageRow(name: "Total", count: "\(report.library.count) items", size: report.library.size)
        } header: {
            Text("What takes space")
        } footer: {
            if report.library.hasEstimates {
                Text("iOS does not report the size of every item. A total with an estimate in it is an estimate too.")
            }
        }
    }
}

private struct StorageRow: View {
    let name: LocalizedStringResource
    let count: LocalizedStringResource
    let size: ItemSize
    /// Of the whole library. The total has none.
    var share: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Reflow {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                    Text(count).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The number and where it comes from stay on one line as long as they can.
                SizeText(size: size).layoutPriority(1)
            }
            if let share { ProgressView(value: min(share, 1)).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(share.map { Text("\($0.formatted(.percent.precision(.fractionLength(0)))) of the total") } ?? Text(verbatim: ""))
    }
}

extension ItemCategory {
    fileprivate var name: LocalizedStringResource {
        switch self {
        case .photos: "Photos"
        case .livePhotos: Place.livePhotos.name
        case .screenshots: Place.screenshots.name
        case .videos: Place.videos.name
        case .screenRecordings: Place.screenRecordings.name
        }
    }

    fileprivate func countLine(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photos, .livePhotos, .screenshots: "\(count) photos"
        case .videos, .screenRecordings: "\(count) videos"
        }
    }
}
