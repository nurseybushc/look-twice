import LookTwiceCore
import SwiftUI

/// How much of the library was compared, what was left out and why, and what that means.
struct CoverageScreen: View {
    @Environment(Session.self) private var session

    var body: some View {
        List {
            // Photos are compared once they have all been read.
            Section { if session.isReading { ReadingRow() } else { ScanProgress() } }
            // With nothing to compare for, no number here would mean anything.
            if !session.engine.gates.offeredLevels.isEmpty { CoverageNumbers() }
        }
        .readableRows()
        .navigationTitle("Compared photos")
        // A large title is cut off at the largest text sizes.
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CoverageNumbers: View {
    @Environment(Session.self) private var session

    var body: some View {
        let coverage = session.overview.report.coverage
        let reasons = AnalysisSkip.allCases.filter { coverage.skipped[$0, default: 0] > 0 }
        Section {
            LabeledContent("Compared", value: coverage.compared, format: .number)
            if coverage.waiting > 0 { LabeledContent("Waiting", value: coverage.waiting, format: .number) }
        } header: {
            Text("Photos")
        } footer: {
            if coverage.waiting > 0 {
                Text("Comparing stops in Low Power Mode, while the device is hot and while the app is not open. It goes on by itself.")
            }
        }
        if !reasons.isEmpty {
            Section {
                ForEach(reasons, id: \.self) { reason in
                    LabeledContent {
                        Text(coverage.skipped[reason, default: 0], format: .number)
                    } label: {
                        Text(reason.line)
                    }
                }
            } header: {
                Text("Photos left out")
            } footer: {
                if reasons.contains(.noLocalPreview) {
                    Text("Nothing is downloaded for this. A photo that is only in iCloud is compared once this device has a preview of it.")
                }
            }
        }
        if coverage.notApplicable > 0 {
            Section("Never compared") { LabeledContent("Videos", value: coverage.notApplicable, format: .number) }
        }
        Section("What this means") {
            Text("Groups can miss photos. A photo that was left out is in no group of look-alikes, even if it looks like another one.")
            Text("Photos are compared only with others taken at nearly the same time.")
            Text("Months and the lists don’t depend on this. They also show what was left out. Only an item without a date is in no month.")
        }
    }
}
