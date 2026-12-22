import LookTwiceCore
import SwiftUI

/// The library month by month, newest first.
struct MonthsScreen: View {
    @Environment(Session.self) private var session
    /// Until the months were whole once, a number here could be that of half a month.
    @State private var wereWhole = false

    var body: some View {
        content
            .title(of: .months)
            .onChange(of: session.hasWholeLibrary, initial: true) { _, isWhole in
                if isWhole { wereWhole = true }
            }
    }

    @ViewBuilder private var content: some View {
        let review = session.overview.months
        let isEmpty = review.months.isEmpty && review.undated == 0
        if !session.hasWholeLibrary, isEmpty || !wereWhole {
            GatheringView()
        } else if !isEmpty {
            List {
                ForEach(Year.all(review.months)) { year in
                    Section {
                        ForEach(year.months) { MonthRow(month: $0) }
                    } header: {
                        Text(year.name)
                    }
                }
                if review.undated > 0 {
                    Section {
                        Text("\(review.undated) items have no date, so they are in no month.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .readableRows()
        } else {
            ContentUnavailableView {
                Label("No months yet", systemImage: Place.months.symbol)
            } description: {
                if session.status.access == .limited {
                    Text("This app sees only the photos you choose.")
                } else {
                    Text("Your photos will be listed here by the month they were taken in.")
                }
            }
        }
    }
}

private struct Year: Identifiable {
    let name: String
    var months: [MonthReview.Month]

    /// Its newest month, because two years can share a number.
    var id: Date { months[0].start }

    static func all(_ months: [MonthReview.Month]) -> [Year] {
        months.reduce(into: []) { years, month in
            let name = month.start.formatted(.dateTime.year())
            if years.last?.name == name {
                years[years.count - 1].months.append(month)
            } else {
                years.append(Year(name: name, months: [month]))
            }
        }
    }
}

private struct MonthRow: View {
    let month: MonthReview.Month

    var body: some View {
        NavigationLink(value: Step.month(month.month, start: month.start)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(month.start.formatted(.dateTime.month(.wide))).font(.headline)
                FlowLayout(spacing: 8) {
                    if month.isDone { Mark(name: "Done", symbol: "checkmark.circle.fill", tint: .green) }
                    if !month.left.isEmpty {
                        Text("\(month.left.count) of \(month.left.count + month.reviewed) left")
                    } else if month.isDone {
                        Text("\(month.reviewed) items reviewed")
                    }
                    if month.locked > 0 { Text("\(month.locked) locked") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

extension MonthReview.Month {
    /// The user went through all of it. A month of locked items only had nothing to go through.
    var isDone: Bool { left.isEmpty && reviewed > 0 }

    var name: String { start.formatted(.dateTime.month(.wide).year()) }
}
