import LookTwiceCore
import SwiftUI

/// One item by itself: as large as it fits, what is known about it, and what can be done with it.
struct ItemScreen: View {
    let item: ItemID
    let source: DecisionSource

    @Environment(Session.self) private var session

    var body: some View {
        if let row = session.index.rows[item] {
            ItemPage(row: row, source: source)
        } else {
            Missing(title: "This can’t be found in your library any more.")
        }
    }
}

/// What a screen shows once the thing it was about is out of view.
struct Missing: View {
    let title: LocalizedStringResource
    @Environment(Navigator.self) private var navigator

    var body: some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { Image(systemName: "photo.badge.exclamationmark") }
        } actions: {
            Button("Go back") { navigator.back() }.buttonStyle(.roomy).controlSize(.large)
        }
        // It can take the place of a screen while the user is on it.
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }
}

private struct ItemPage: View {
    let row: AssetRow
    let source: DecisionSource

    @Environment(Session.self) private var session
    @Environment(\.verticalSizeClass) private var height
    @State private var original = Original()
    @State private var zoom = Zoom()
    /// Here and not beside its button, because that one is drawn anew when a phone is turned.
    @State private var measuring = Measuring()
    @State private var space = CGSize.zero

    var body: some View {
        Group {
            if height == .compact {
                HStack(spacing: 0) {
                    viewer
                    ScrollView { details.padding(.vertical) }
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        viewer.frame(height: viewerHeight)
                        details
                    }
                    .padding(.bottom)
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            }
        }
        .navigationTitle(Text(row.typeName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !original.isPlaying { ToolbarItem { ZoomButtons(zoom: $zoom) } } }
        .actionBar { buttons }
        // What was read is of the item as it was before.
        .onChange(of: row.state.contentChangedAt) { original.close() }
        .onDisappear { original.close() }
    }

    /// Room for the whole picture, and some of the facts still in sight.
    private var viewerHeight: Double {
        min(space.height * 0.6, max(space.height * 0.35, space.width / row.ratio))
    }

    private var viewer: some View { ItemViewer(row: row, original: original, zoom: $zoom) }

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            OriginalButtons(row: row, original: original)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            ItemStanding(row: row)
            ItemFacts(row: row, measuring: measuring)
            ItemRelations(row: row, source: source)
            MakeCopyButton(row: row).buttonStyle(.roomy)
        }
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }

    @ViewBuilder private var buttons: some View {
        DecisionButton(row: row, source: source, hasKeys: true)
        let locks = session.locks(on: row)
        // Without any button the bar would be an empty line. An item in an open request can't be kept either.
        if locks.contains(.unresolvedAttempt) || (session.queue.decisions[row.id] == nil && !locks.isEmpty) {
            Label("Locked", systemImage: "lock.fill").foregroundStyle(.secondary).frame(minHeight: 44)
        }
    }
}

extension Original {
    /// A film or a Live Photo is on screen, which no zoom reaches.
    var isPlaying: Bool {
        switch state {
        case .film, .livePhoto: true
        default: false
        }
    }
}
