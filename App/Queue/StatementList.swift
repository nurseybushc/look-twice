import LookTwiceCore
import SwiftUI

/// Every statement that holds for the list, in full and in order.
struct StatementList: View {
    let review: FinalReview
    let heard: AccessibilityFocusState<ReviewPart?>.Binding
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("What deleting means")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(heard, equals: .statements)
            if session.isSample { Text("These are only samples. For your own photos and videos, this is what holds:") }
            ForEach(review.statements, id: \.self) { StatementView(statement: $0, review: review) }
            Text(review.aboutConfirm)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One statement, with the items it is about.
struct StatementView: View {
    let statement: ReviewStatement
    @Bindable var review: FinalReview
    @Environment(Session.self) private var session
    /// Symbols differ in width, and the text beside them starts on one line.
    @ScaledMetric private var symbolWidth = 26.0

    var body: some View {
        if statement.needsTick {
            Tick(isOn: $review.isTicked, shape: "square") { Text(statement.line).multilineTextAlignment(.leading) }
                // Not while it may still be out of sight.
                .key(review.hasRead ? .tick : nil)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: statement.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: symbolWidth)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text(statement.line)
                    details
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        switch statement {
        case .originalsWithCopy(let untested, let mentionsPersonalLibrary):
            if mentionsPersonalLibrary { Text(SafetyWords.personalLibraryOnly) }
            ForEach(untested, id: \.self) { about($0.original) { SafetyWords.untested($0) } }
        case .onlyVersions(let copies):
            ForEach(copies, id: \.self) { about($0) { "\($0)" } }
        default:
            EmptyView()
        }
    }

    /// The statement names the item, and the picture shows which one that is.
    @ViewBuilder private func about(_ item: ItemID, _ line: (String) -> LocalizedStringResource) -> some View {
        if let entry = review.list.entries.first(where: { $0.item.id == item }) {
            let row = review.row(of: entry)
            HStack(alignment: .top, spacing: 12) {
                ItemPicture(item: item).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 8))
                // The item it names comes last, and the row would cut it off to save a line.
                Text(line(row.spokenName)).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(line(session.spokenName(of: row))))
        }
    }
}
