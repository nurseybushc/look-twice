import LookTwiceCore
import SwiftUI

/// The copy being made, and what waits after it.
struct CopiesUnderWay: View {
    @Environment(Session.self) private var session

    var body: some View {
        let runner = session.copyRunner
        Section {
            if let job = runner.current { RunningRow(job: job) }
            ForEach(runner.waiting) { job in
                Reflow(spacing: 12) {
                    JobSubject(item: job.item, kind: job.kind).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Take out") { runner.takeOut(job.item) }
                        .buttonStyle(.roomy)
                        .accessibilityLabel(Text("Take out, \(session.index.rows[job.item]?.spokenName ?? "")"))
                }
            }
        } header: {
            Text("Being made")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !runner.waiting.isEmpty {
                    Text("\(runner.waiting.count) more wait their turn. They are forgotten when the app quits.")
                }
                Text(
                    "Work pauses when you leave the app, in Low Power Mode and when this device gets hot. A copy that was cut short starts again from the beginning."
                )
            }
        }
    }
}

private struct RunningRow: View {
    let job: CopyRunner.Job
    @Environment(Session.self) private var session

    var body: some View {
        let step = session.copying?.original == job.item ? session.copying?.step ?? .preparing : .preparing
        VStack(alignment: .leading, spacing: 10) {
            JobSubject(item: job.item, kind: job.kind)
            ProgressView(value: step.done) {
                Text(session.copyRunner.isCancelling ? "Stopping" : step.line).font(.subheadline)
            }
            PauseLine()
            if step.canStop {
                Button("Cancel") { session.copyRunner.cancel() }
                    .buttonStyle(.roomy)
                    .disabled(session.copyRunner.isCancelling)
            }
        }
    }
}

nonisolated extension CopyProgress.Step {
    /// How far along it is. nil for a step that can't be measured.
    fileprivate var done: Double? {
        switch self {
        case .downloading(let done), .exporting(let done): done
        case .preparing, .checking, .saving, .verifying: nil
        }
    }

    /// Until the file is on its way to Photos.
    fileprivate var canStop: Bool {
        switch self {
        case .preparing, .downloading, .exporting, .checking: true
        case .saving, .verifying: false
        }
    }
}
