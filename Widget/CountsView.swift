import LookTwiceCore
import SwiftUI
import WidgetKit

/// The three counts, or how to get some.
struct CountsView: View {
    @Environment(\.widgetFamily) private var family
    let counts: SharedCounts?

    var body: some View {
        if let counts {
            // A tap beside the lines goes the same way as a tap on the small widget, which is one button as a whole.
            CountList(counts: counts, isSmall: family == .systemSmall)
                .widgetURL(counts.queued > 0 ? .queue : .months)
        } else {
            Text("Open Look Twice to see your counts here.").font(.headline).minimumScaleFactor(0.3)
        }
    }
}

struct CountList: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let counts: SharedCounts
    let isSmall: Bool

    var body: some View {
        // As large as the user wants the text, or as there is room for. The line at the foot goes before that.
        ViewThatFits {
            ForEach(DynamicTypeSize.allCases.filter { $0 <= textSize }.reversed(), id: \.self) { size in
                VStack(alignment: .leading, spacing: 4) {
                    lines
                    Text(isSmall ? "When last open" : "When Look Twice was last open")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .dynamicTypeSize(size)
                VStack(spacing: 4) { lines }.dynamicTypeSize(size)
            }
        }
    }

    @ViewBuilder private var lines: some View {
        line(counts.queued, isSmall ? "Queue" : "Delete queue", "tray.full", .queue)
            .accessibilityLabel("\(counts.queued) items in the delete queue")
        line(counts.monthsLeft, isSmall ? "Months left" : "Months to review", "calendar", .months)
            .accessibilityLabel("\(counts.monthsLeft) months left to review")
        line(counts.skipped, isSmall ? "Left out" : "Photos left out", "square.on.square.dashed", .coverage)
            .accessibilityLabel("\(counts.skipped) photos left out of the comparison")
    }

    @ViewBuilder
    private func line(_ count: Int, _ name: LocalizedStringKey, _ symbol: String, _ link: URL) -> some View {
        let line = CountLine(count: count, name: name, symbol: symbol, isSmall: isSmall)
        if isSmall { line } else { Link(destination: link) { line } }
    }
}

private struct CountLine: View {
    let count: Int
    let name: LocalizedStringKey
    let symbol: String
    let isSmall: Bool
    @ScaledMetric private var column = 24.0

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(Color.secondary).frame(width: column).widgetAccentable()
            Text(name).font(isSmall ? .subheadline : .body).frame(maxWidth: .infinity, alignment: .leading)
            Text(count, format: .number).font(isSmall ? .headline : .title3.bold()).monospacedDigit().widgetAccentable()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.3)
        // Not the color of a link.
        .foregroundStyle(Color.primary)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
    }
}

extension URL {
    // The app takes these in `AppModel.open`.
    fileprivate static let queue = URL(string: "looktwice://queue")!
    fileprivate static let months = URL(string: "looktwice://months")!
    fileprivate static let coverage = URL(string: "looktwice://coverage")!
}
