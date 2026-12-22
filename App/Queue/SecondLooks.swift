import LookTwiceCore
import SwiftUI

/// Days and months the list would empty. It can only give a reason to keep, so it blocks nothing.
struct GapsNotice: View {
    let gaps: MemoryGaps
    let heard: AccessibilityFocusState<ReviewPart?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Take a second look")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(heard, equals: .gaps)
            ForEach(gaps.named) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "calendar").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(entry.line)
                }
            }
            if gaps.unnamed > 0 {
                Text("It does the same to \(gaps.unnamed) more days or months, as far as this app can see.")
            }
            Text("Screenshots and screen recordings don’t count here. To keep an item, go back to the queue.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            // As high as the roomy buttons, whose style a link does not take.
            NavigationLink(value: ReviewStep.gaps) { Text("Show the photos").frame(minHeight: 30) }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every day and month the list would empty, with its photos.
struct GapsScreen: View {
    let review: FinalReview
    @Environment(Session.self) private var session

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(review.gaps.entries) { entry in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(entry.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(entry.line)
                        ItemGrid(items: entry.items) { row in
                            NavigationLink(value: ReviewStep.item(row.id)) {
                                ItemPicture(item: row.id)
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(.rect(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(session.spokenName(of: row))
                            .accessibilityInputLabels([row.spokenName])
                        }
                    }
                }
            }
            .frame(maxWidth: 700)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Second look")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One item of the list, as large as it fits. The list is frozen, so there is nothing to decide here.
struct ReviewItemScreen: View {
    let review: FinalReview
    let entry: Snapshot.Entry

    @Environment(Session.self) private var session
    @State private var original = Original()
    @State private var zoom = Zoom()
    @State private var height = 0.0

    var body: some View {
        let row = review.row(of: entry)
        ScrollView {
            VStack(spacing: 16) {
                ItemViewer(row: row, original: original, zoom: $zoom).frame(height: height * 0.55)
                Group {
                    OriginalButtons(row: row, original: original)
                    facts(row)
                }
                .padding(.horizontal)
            }
            .padding(.bottom)
        }
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .navigationTitle(Text(row.typeName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
        .onDisappear { original.close() }
    }

    private func facts(_ row: AssetRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.dateText).font(.headline).accessibilityLabel(session.spokenName(of: row))
            SizeText(size: row.size)
            if entry.item.isRAW { Text(entry.item.files.compactMap(\.name).formatted()) }
            if let only = OnlyHere(entry, rows: session.index.rows, gates: session.engine.gates) { Text(only.note) }
            SupportOf(decision: entry.decision)
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}
