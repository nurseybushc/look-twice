import LookTwiceCore
import WidgetKit

/// Shares the counts of the user's own library with the widget and with Shortcuts.
///
/// It goes by what the engine published last and not by what the screens show. They can be a moment behind, and a
/// number from a library that is gone must not come back.
final class CountsWriter {
    private let engine: ReviewEngine
    private let container: CountsContainer
    private let pause: Duration
    private var sharing: Task<Void, Never>?
    private var isOutOfDate = false
    private var wasReplaced = false
    /// Two rounds can end in another order than they began in, and then only the later one counts.
    private var begun = 0
    private var settled = 0

    /// - Parameter pause: a scan changes the numbers all the time, and nobody sees the widget while the app is open.
    init(_ engine: ReviewEngine, in container: CountsContainer, atMostEvery pause: Duration = .seconds(5)) {
        self.engine = engine
        self.container = container
        self.pause = pause
    }

    /// The library or the queue changed. This comes before any screen shows it.
    /// - Parameter status: what the screens are about to go by.
    func follow(_ status: EngineStatus) {
        guard status.isReady else { return }
        let isReplaced = status.app.notices.contains(.libraryReplaced)
        // The token goes with everything else that was stored: when access is lost, and when the library turns out to
        // be another one. That one can be small enough to be read before its missing token was seen here.
        if status.app.historyToken == nil || isReplaced && !wasReplaced { clear() }
        wasReplaced = isReplaced

        isOutOfDate = true
        guard sharing == nil else { return }
        sharing = Task { [weak self] in
            while let self, isOutOfDate {
                isOutOfDate = false
                if await share() { try? await Task.sleep(for: pause) }
            }
            self?.sharing = nil
        }
    }

    /// When this returns, what is shared is no older than the call.
    /// - Returns: false while the library is being read, because no number is right before that.
    @discardableResult
    func share() async -> Bool {
        begun += 1
        let round = begun
        // The status first, so that the rows are never older than what it says about them.
        let status = engine.status.value
        let index = engine.index.state.value
        let queue = engine.queue.updates.value
        guard status.app.historyToken != nil, index.reading == nil else { return false }
        let counts = await Self.count(index, queue, status)
        if round > settled {
            settled = round
            write(counts)
        }
        return true
    }

    /// In a large library this takes longer than a frame, so it happens away from the screen.
    @concurrent private static func count(
        _ index: IndexState, _ queue: QueueState, _ status: EngineStatus
    ) async -> SharedCounts {
        SharedCounts(
            queue: queue,
            months: MonthReview(rows: index.rows, queue: queue, progress: status.app.months, calendar: .current),
            report: StorageReport(rows: index.rows, queue: queue))
    }

    /// Every round under way is about what was there before, so none of them writes any more.
    private func clear() {
        settled = begun
        write(nil)
    }

    /// iOS redraws a widget only so often, so it is asked to only when a number changed.
    private func write(_ counts: SharedCounts?) {
        guard container.counts != counts else { return }
        container.counts = counts
        WidgetCenter.shared.reloadAllTimelines()
    }
}
