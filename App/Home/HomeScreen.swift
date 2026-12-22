import LookTwiceCore
import SwiftUI

/// Which library this is, how far it was read, what there is to review and what takes space. Each part is
/// there only when it has something to say.
struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        List {
            NoticeSection()
            LibraryBanner()
            if session.isGathering {
                Section { ReadingRow() }
            } else if session.index.rows.isEmpty {
                EmptyLibrary()
            }
            // The lists can be used while the rest is still being read.
            if !session.index.rows.isEmpty {
                if !session.isGathering { Section { ScanRow() } }
                ReviewSection()
                StorageSection()
            }
        }
        .readableRows()
        .title(of: .home)
        .toolbar {
            // The wide layout has it in the sidebar.
            if width == .compact {
                Button { navigator.open(.place(.settings)) } label: {
                    Label { Text(Place.settings.name) } icon: { Image(systemName: Place.settings.symbol) }
                }
                .accessibilityIdentifier(Place.settings.rawValue)
            }
        }
        // Here and not in the rows, so that each is said once, also while the row is scrolled out of view.
        .onChange(of: session.overview.report.coverage.waiting > 0) { _, isWaiting in
            // Nothing waits either while everything is read again.
            if !isWaiting, !session.isGathering, !session.engine.gates.offeredLevels.isEmpty {
                announce("Photos compared")
            }
        }
        .onChange(of: model.library?.status.app.notices.map(\.id)) { old, new in
            guard let known = new?.first(where: { old?.contains($0) != true }) else { return }
            if let notice = model.library?.status.app.notices.first(where: { $0.id == known }) { announce(notice.title) }
        }
        .sheet(isPresented: Binding { needsSharedLibraryAnswer } set: { _ in }) {
            // Handed over by name: in the wide layout a sheet gets no environment from the screen it belongs to.
            SharedLibrarySheet().environment(session).environment(navigator)
        }
    }

    /// Settings are erased with the store, so this can come up again long after the welcome screen. It waits
    /// until Home itself is in view.
    private var needsSharedLibraryAnswer: Bool {
        !session.isSample && session.status.isReady && session.status.app.sharesLibrary == nil
            && !model.showsWelcome && navigator.place == .home && navigator.path.isEmpty
    }

    private func announce(_ line: LocalizedStringResource) {
        if navigator.place == .home { AccessibilityNotification.Announcement(String(localized: line)).post() }
    }
}

/// What the user has to know about their own library, also while the sample photos are on screen.
private struct NoticeSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let library = model.library {
            ForEach(library.status.app.notices.sorted { $0.rank < $1.rank }) { notice in
                Section {
                    Banner(title: notice.title, line: notice.line, symbol: notice.symbol, tint: .orange) {
                        Button("OK") { Task { await library.engine.dismiss(notice) } }
                    }
                }
            }
        }
    }
}

private struct EmptyLibrary: View {
    @Environment(Session.self) private var session

    var body: some View {
        Section {
            ContentUnavailableView {
                Label("Nothing to review", systemImage: "photo.on.rectangle.angled")
            } description: {
                if session.isSample {
                    Text("No sample photos are left. They are back the next time the app opens.")
                } else if session.status.access == .limited {
                    Text("None of the photos you chose is in your library now. Choose more to see them here.")
                } else {
                    Text("There are no photos or videos in your library. New ones show up here by themselves.")
                }
            }
        }
    }
}

nonisolated extension Notice {
    /// A kept photo that is gone comes first: it is the one thing here that may still need the user.
    fileprivate var rank: Int {
        switch self {
        case .keptItemMissing: 0
        case .attemptSettled: 1
        case .copyMayBeSaved: 2
        case .libraryReplaced: 3
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .keptItemMissing: "exclamationmark.triangle.fill"
        case .attemptSettled: "questionmark.circle"
        case .copyMayBeSaved: "arrow.down.right.and.arrow.up.left"
        case .libraryReplaced: "photo.on.rectangle.angled"
        }
    }
}
