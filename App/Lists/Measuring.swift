import LookTwiceCore
import SwiftUI

/// Reads the files of items whose size is an estimate, one after another. It never downloads.
///
/// It ends with the screen that owns it, also when a window that is resized gets the other layout. What it has measured
/// by then stays.
@Observable
final class Measuring {
    struct Progress: Equatable {
        var done = 0
        let total: Int
    }

    struct Outcome: Equatable {
        var measured = 0
        var notOnDevice = 0
        var unreadable = 0

        var lines: [LocalizedStringResource] {
            var lines: [LocalizedStringResource] = []
            if measured > 0 { lines.append("\(measured) items were measured.") }
            if notOnDevice > 0 { lines.append("\(notOnDevice) items were not on this device and keep their estimate.") }
            if unreadable > 0 { lines.append("\(unreadable) items could not be read and keep their estimate.") }
            return lines
        }
    }

    /// nil while nothing is read.
    private(set) var progress: Progress?
    private(set) var outcome: Outcome?
    @ObservationIgnored private var reading: Task<Void, Never>?

    func start(_ items: [ItemID], in session: Session) {
        guard progress == nil, !items.isEmpty else { return }
        progress = Progress(total: items.count)
        outcome = nil
        reading = Task { [weak self] in
            var outcome = Outcome()
            for item in items where !Task.isCancelled {
                do throws(ItemFileError) {
                    try await session.engine.measure(item)
                    outcome.measured += 1
                } catch .notOnDevice {
                    outcome.notOnDevice += 1
                } catch .unavailable {
                    // It left the library meanwhile, and the list with it.
                } catch {
                    // A read that was stopped says nothing about the file.
                    if !Task.isCancelled { outcome.unreadable += 1 }
                }
                self?.progress?.done += 1
            }
            guard let self else { return }
            progress = nil
            self.outcome = outcome
            session.say(outcome.lines)
        }
    }

    func stop() { reading?.cancel() }

    deinit { reading?.cancel() }
}
