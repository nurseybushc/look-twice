import LookTwiceCore
import SwiftUI

/// Every smaller copy: the one being made, those ready to stand beside their original, and the rest.
struct CopiesScreen: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @State private var asking: Asking?

    var body: some View {
        Group {
            if session.status.access == .full { list } else { NeedsFullAccess() }
        }
        .title(of: .copies)
        // Handed over by name: in the wide layout a sheet gets nothing from the screen it belongs to.
        .sheet(item: $asking) { MakeCopySheet(items: $0.items).environment(session).environment(navigator) }
    }

    private var list: some View {
        let runner = session.copyRunner
        let ready = session.overview.copies.filter(\.isReplacement)
        let ended = session.overview.copies.filter { $0.end != nil && !runner.holds($0.originals[0]) }
        let others = session.overview.copies.filter { !$0.isReplacement && $0.end == nil && $0.status != .running }
        return List {
            if !runner.items.isEmpty { CopiesUnderWay() }
            if !ready.isEmpty {
                Section("Ready to compare") { ForEach(ready) { ReadyRow(entry: $0) } }
            }
            if !ended.isEmpty || !runner.refused.isEmpty {
                Section("Not made") {
                    ForEach(runner.refused) { refused in
                        UnmadeRow(item: refused.job.item, kind: refused.job.kind, lines: [refused.reason.line]) {
                            tryAgain(refused.job.item)
                        } dismiss: {
                            runner.dismiss(refused.id)
                        }
                    }
                    ForEach(ended) { entry in
                        if let record = entry.record, let end = record.end {
                            UnmadeRow(item: record.original, kind: record.kind, name: end.name, lines: end.lines) {
                                tryAgain(record.original)
                            } dismiss: {
                                Task { await session.dismissCopyJob(record.id) }
                            }
                        }
                    }
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { OtherCopyRow(entry: $0, hasKey: others.count(where: \.offersCheckAgain) == 1) }
                } header: {
                    Text("Other copies")
                } footer: {
                    Text("These copies are in your library like any other item. Keep them, or delete them.")
                }
            }
        }
        // The end of a job takes its row away and puts another one elsewhere, and a check makes a row higher or lower.
        // The user may be about to tap one below.
        .settles(after: [
            runner.items as AnyHashable, runner.refused.map(\.id), runner.checkRefusals, ready, ended, others,
        ])
        .overlay {
            if runner.isEmpty, session.overview.copies.isEmpty {
                if session.isGathering { GatheringView() } else { noCopies }
            }
        }
        .actionBar {
            Button("Make smaller copies") { asking = Asking(items: []) }
                .key(.makeCopy)
                .buttonStyle(.roomy(prominent: true, wide: true))
        }
    }

    private var noCopies: some View {
        Explanation(
            title: "No smaller copies yet", symbol: Place.copies.symbol,
            lines: [
                "Keep a video at a lower size, or a Live Photo as a still. The copy is made beside the original, and you compare the two before you decide anything."
            ])
    }

    /// Asks everything again, because the item may have changed since.
    private func tryAgain(_ item: ItemID) { asking = Asking(items: [item]) }

    /// What the sheet is about: these items, or none when the user picks them there.
    private struct Asking: Identifiable {
        let items: [ItemID]
        let id = UUID()
    }
}

/// Copies take part in the original's albums, and iOS shows those only at full access.
struct NeedsFullAccess: View {
    var body: some View {
        Explanation(
            title: "Your whole library is needed", symbol: "lock",
            lines: [
                CopyRefusal.needsFullAccess.line,
                "To change that, open the Settings app, go to Apps, Look Twice, Photos, and choose Full Access.",
            ]
        )
        .actionBar { SystemSettingsButton().buttonStyle(.roomy(prominent: true, wide: true)) }
    }
}

/// Why there is nothing on a screen. The system's own view for this does not scroll, and the largest text
/// needs more than one screen.
struct Explanation: View {
    let title: LocalizedStringResource
    let symbol: String
    let lines: [LocalizedStringResource]
    @State private var height = 0.0

    var body: some View {
        // A scroll view that is told to center what fits also starts in the middle of what does not.
        ScrollView { words.frame(minHeight: height) }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
    }

    private var words: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(lines, id: \.key) { Text($0).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .padding()
        .frame(maxWidth: .infinity)
    }
}

nonisolated extension CopyListEntry {
    /// Set when the job saved nothing.
    var end: CopyRecord.End? { if case .ended(let end) = status { end } else { nil } }

    /// The copy has passed its checks. Once something touches it, it is ready only after its file was read again.
    var hasPassed: Bool { isReplacement || status == .pair(.awaitingDigest) }
}
