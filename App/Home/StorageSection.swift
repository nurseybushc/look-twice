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
            // The size goes underneath as soon as it would squeeze the name.
            ViewThatFits(in: .horizontal) {
                HStack {
                    names
                    Spacer(minLength: 12)
                    SizeText(size: size)
                }
                VStack(alignment: .leading, spacing: 3) {
                    names
                    SizeText(size: size)
                }
            }
            if let share { ProgressView(value: min(share, 1)).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(share.map { Text("\(percent($0)) of the total") } ?? Text(verbatim: ""))
    }

    private func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

    private var names: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
            Text(count).font(.subheadline).foregroundStyle(.secondary)
        }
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
