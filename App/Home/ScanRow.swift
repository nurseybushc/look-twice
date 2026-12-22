import LookTwiceCore
import SwiftUI

extension Session {
    /// The library is being read from the start, so numbers and lists still grow. The token is stored once the
    /// whole index is, so without one a library with no items is not an empty one yet.
    var isReading: Bool {
        !status.isReady || index.reading != nil || (index.rows.isEmpty && status.app.historyToken == nil)
    }
}

/// How far the first read has come.
struct ReadingRow: View {
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reading your library").font(.headline)
            if let reading = session.index.reading {
                ProgressView(value: Double(reading.done), total: Double(max(1, reading.total)))
                    .accessibilityHidden(true)
                Text("\(reading.done) of \(reading.total) items").font(.subheadline)
            } else {
                ProgressView().accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How far the comparison has come. It opens the screen that says what was left out.
struct ScanRow: View {
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: Step.coverage) { ScanProgress() }
    }
}

struct ScanProgress: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let coverage = session.overview.report.coverage
        VStack(alignment: .leading, spacing: 8) {
            if session.engine.gates.offeredLevels.isEmpty {
                Text("Look-alike groups are switched off").font(.headline)
                Text("This version does not compare photos.").font(.subheadline)
            } else if coverage.waiting > 0 {
                Text("Comparing photos").font(.headline)
                ProgressView(value: Double(coverage.compared), total: Double(coverage.compared + coverage.waiting))
                    .accessibilityHidden(true)
                Text("\(coverage.compared) compared, \(coverage.waiting) waiting, \(coverage.allSkipped) left out")
                    .font(.subheadline)
            } else {
                Text("Photos compared").font(.headline)
                Text("\(coverage.compared) compared, \(coverage.allSkipped) left out").font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
        .onChange(of: coverage.waiting > 0) { _, isWaiting in
            if !isWaiting, navigator.place == .home {
                AccessibilityNotification.Announcement(String(localized: "Photos compared")).post()
            }
        }
    }
}
