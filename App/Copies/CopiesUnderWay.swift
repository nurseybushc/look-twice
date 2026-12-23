import LookTwiceCore
import SwiftUI

/// The copy being made, and what waits after it.
struct CopiesUnderWay: View {
    @Environment(Session.self) private var session

    var body: some View {
        let runner = session.copyRunner
        Section {
            // Each job has a row of its own, or a finger on Cancel would stop the next one.
            if let job = runner.current ?? runner.over.last?.job { RunningRow(job: job).id(job.id) }
            ForEach(runner.waiting) { job in
                let name = session.index.rows[job.item]?.spokenName
                Reflow(spacing: 12) {
                    JobSubject(item: job.item, kind: job.kind).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Take out") { runner.takeOut(job.item) }
                        .buttonStyle(.roomy)
                        .accessibilityLabel(name.map { Text("Take out, \($0)") } ?? Text("Take out"))
                }
            }
        } header: {
            Text("Being made")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !runner.waiting.isEmpty {
                    Text("\(runner.waiting.count) more wait their turn. They are forgotten when the app quits.")
                }
                // Nothing pauses a copy of a sample.
                if !session.isSample {
                    Text(
                        "The screen stays on while a copy is written. Work pauses when you lock this device or leave the app, in Low Power Mode and when the device gets hot. A copy that was cut short starts again from the beginning."
                    )
                }
            }
        }
    }
}

private struct RunningRow: View {
    let job: CopyRunner.Job
    @Environment(Session.self) private var session
    /// Photos is usually done with a save within seconds.
    @State private var takesLong = false

    var body: some View {
        let runner = session.copyRunner, step = runner.step
        let canStop = step?.canStop ?? true
        VStack(alignment: .leading, spacing: 10) {
            JobSubject(item: job.item, kind: job.kind)
            ProgressView(value: step?.done ?? 0) {
                Text(runner.isCancelling && canStop ? "Stopping" : step?.line ?? "Just a moment").font(.subheadline)
            }
            if step?.waitsForPower == true { PauseLine() }
            if takesLong {
                Text(
                    "Photos has not answered yet. If no answer comes, restart this device. Look Twice looks for the copy when it next opens."
                )
                .font(.subheadline)
            }
            // It stays in its place, or the rows below would move up when the copy is on its way to Photos.
            Button("Cancel", action: runner.cancel)
                .buttonStyle(.roomy)
                .disabled(runner.current == nil || runner.isCancelling || !canStop)
                .key(.cancelCopy)
        }
        .task(id: step == .saving) {
            takesLong = false
            if step == .saving, (try? await Task.sleep(for: .seconds(20))) != nil { takesLong = true }
        }
    }
}

nonisolated extension CopyProgress.Step {
    /// How much of the file is here, from 0 to 1. The steps that follow can't be measured. A spinner for them would be
    /// higher than the bar, and move the rows below it.
    fileprivate var done: Double {
        switch self {
        case .preparing: 0
        case .downloading(let done), .exporting(let done): done
        case .checking, .saving, .verifying: 1
        }
    }

    /// Until the file is on its way to Photos.
    var canStop: Bool {
        switch self {
        case .preparing, .downloading, .exporting, .checking: true
        case .saving, .verifying: false
        }
    }

    /// Core pauses only the writing of the file.
    fileprivate var waitsForPower: Bool {
        switch self {
        case .preparing, .downloading, .exporting: true
        case .checking, .saving, .verifying: false
        }
    }
}
