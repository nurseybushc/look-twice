import XCTest

/// A test that drives the app from outside.
///
/// XCTest hears that an app has started or ended on a thread that gets no processor while the machine is busy, as in
/// the first minutes of a simulator. After a while it reports a failure, although the app did as it was told. Such a
/// report is dropped, and the test looks at the app instead. As an expected failure it would end the test without a
/// word, and a test that has done nothing would count as passed.
class UITestCase: XCTestCase {
    @MainActor fileprivate static var dropsLateNews = false
    private static let lateNews = ["Failed to terminate", "does not have a process ID"]

    nonisolated override func record(_ issue: XCTIssue) {
        // XCTest can report from another thread as well, but never this.
        let isLateNews = Self.lateNews.contains { issue.compactDescription.contains($0) }
        if isLateNews, MainActor.assumeIsolated({ Self.dropsLateNews }) { return }
        super.record(issue)
    }
}

@MainActor extension XCUIApplication {
    /// Starts the app anew.
    func start(file: StaticString = #filePath, line: UInt = #line) {
        end(file: file, line: line)
        change(to: .runningForeground, file, line) { launch() }
    }

    func end(file: StaticString = #filePath, line: UInt = #line) {
        change(to: .notRunning, file, line) { terminate() }
    }

    private func change(to state: State, _ file: StaticString, _ line: UInt, _ order: () -> Void) {
        UITestCase.dropsLateNews = true
        order()
        UITestCase.dropsLateNews = false
        let failure = state == .notRunning ? "The app did not end." : "The app did not start."
        XCTAssertTrue(wait(for: state, timeout: 180), failure, file: file, line: line)
    }
}
