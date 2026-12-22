import LookTwiceCore
import SwiftUI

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
            UnsavedLine()
        }
        .accessibilityElement(children: .combine)
    }
}

/// How far the comparison has come. It opens the screen that says what was left out.
struct ScanRow: View {
    var body: some View {
        NavigationLink(value: Step.coverage) { ScanProgress(saysWhyItPauses: true) }
    }
}

struct ScanProgress: View {
    /// The screen that this row opens says when comparing stops, whether it does right now or not.
    var saysWhyItPauses = false
    @Environment(Session.self) private var session

    var body: some View {
        let coverage = session.overview.report.coverage
        VStack(alignment: .leading, spacing: 8) {
            if session.engine.gates.offeredLevels.isEmpty {
                Text("Look-alike groups are switched off").font(.headline)
                Text("This version does not compare photos. Only bursts show as groups.").font(.subheadline)
            } else if coverage.waiting > 0 {
                Text("Comparing photos").font(.headline)
                ProgressView(value: Double(coverage.compared), total: Double(coverage.compared + coverage.waiting))
                    .accessibilityHidden(true)
                Text("\(coverage.compared) compared, \(coverage.waiting) waiting, \(coverage.allSkipped) left out")
                    .font(.subheadline)
                if saysWhyItPauses { PauseLine() }
            } else {
                Text("Photos compared").font(.headline)
                Text("\(coverage.compared) compared, \(coverage.allSkipped) left out").font(.subheadline)
            }
            UnsavedLine()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The app goes on with what it has in memory, and reads and compares again after the next launch.
private struct UnsavedLine: View {
    @Environment(Session.self) private var session

    var body: some View {
        if session.status.isUnsaved {
            Label {
                Text("This device seems to be short of space, so what was found can’t be saved. Your library is not affected, and making some room helps.")
            } icon: {
                Image(systemName: "externaldrive.badge.exclamationmark")
            }
            .font(.subheadline)
        }
    }
}
