import LookTwiceCore
import SwiftUI

/// The ways into the review, each with the number of things that wait there.
struct ReviewSection: View {
    @Environment(Session.self) private var session

    var body: some View {
        let overview = session.overview
        let groups = overview.groupsToReview.count
        let months = overview.months.monthsLeft
        Section("Review") {
            // A 0 would sound final while photos are still being compared.
            let isFinal = groups > 0 || !session.status.isAnalyzing
            PlaceLink(place: .similar, count: isFinal ? groups : nil, spokenCount: "\(groups) groups") {
                Text("Groups to review")
            }
            PlaceLink(place: .months, count: months, spokenCount: "\(months) months") { Text("Left to review") }
            ForEach(TriageList.Kind.allCases, id: \.self) { kind in
                if let total = overview.total(of: kind, in: session.index.rows), total.count > 0 {
                    PlaceLink(place: kind.place, count: total.count, spokenCount: kind.spoken(total.count)) {
                        SizeText(size: total.size)
                    }
                }
            }
            if !session.places(among: [.copies]).isEmpty {
                PlaceLink(place: .copies) { Text(copiesLine) }
            }
            QueueLink()
        }
    }

    private var copiesLine: LocalizedStringResource {
        if session.status.access != .full { return "Needs access to your whole library" }
        return session.copying == nil ? "For videos and Live Photos" : "A copy is being made"
    }
}

/// The size counts only what could be sent, so what needs another look has a line of its own.
private struct QueueLink: View {
    @Environment(Session.self) private var session

    var body: some View {
        let count = session.queue.decisions.count
        let queued = session.overview.report.queued
        let stale = session.queue.needingAnotherLook.count
        PlaceLink(place: .queue, count: count, spokenCount: "\(count) items") {
            if session.queue.unresolved != nil { Text("Waiting for Photos") }
            if count == 0 { Text("Nothing is queued") }
            if queued.count > 0 { SizeText(size: queued.size) }
            if stale > 0 { Text("\(stale) items need another look") }
        }
    }
}

nonisolated extension QueueState {
    /// An item in a request that Photos has not answered was sent, whatever has changed about it since. There is
    /// nothing to decide about it before the answer.
    var needingAnotherLook: [Decision] { stale.filter { !locks.unresolved.contains($0.item) } }
}

private struct PlaceLink<Lines: View>: View {
    let place: Place
    var count: Int?
    /// The number with its noun, because a bare one says little when it is read out.
    var spokenCount: LocalizedStringResource?
    @ViewBuilder let lines: Lines

    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var column = 28.0

    var body: some View {
        // Not a NavigationLink: that would also leave a place with a tab of its own on top of Home.
        Button { navigator.open(.place(place)) } label: {
            // Not a Label: in a list its longer lines run on under the symbol.
            Reflow(spacing: 12) {
                Image(systemName: place.symbol)
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: textSize.isAccessibilitySize ? nil : column)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                    VStack(alignment: .leading, spacing: 3) { lines }.font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let count, let spokenCount {
                    Text(count, format: .number).foregroundStyle(.secondary).accessibilityLabel(Text(spokenCount))
                }
                if !textSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .tint(.primary)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(place.rawValue)
        .accessibilityInputLabels([Text(place.name)])
    }
}

extension TriageList.Kind {
    fileprivate var place: Place {
        switch self {
        case .videos: .videos
        case .screenRecordings: .screenRecordings
        case .screenshots: .screenshots
        case .livePhotos: .livePhotos
        case .utility: .utility
        }
    }

    fileprivate func spoken(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .videos, .screenRecordings: "\(count) videos"
        case .screenshots, .livePhotos, .utility: "\(count) photos"
        }
    }
}

nonisolated extension Overview {
    /// The report has the total of every list but the utility images, which count under other kinds there.
    fileprivate func total(
        of kind: TriageList.Kind, in rows: [ItemID: AssetRow]
    ) -> (count: Int, size: ItemSize)? {
        let category: ItemCategory
        switch kind {
        case .videos: category = .videos
        case .screenRecordings: category = .screenRecordings
        case .screenshots: category = .screenshots
        case .livePhotos: category = .livePhotos
        case .utility:
            return lists[.utility].map { ($0.items.count, SizeTotal($0.items.compactMap { rows[$0]?.size }).size) }
        }
        return report.categories[category].map { ($0.count, $0.size) }
    }
}
