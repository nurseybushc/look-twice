import AppIntents

/// A shell until there are review screens for Shortcuts to open. No Shortcut queues, copies, confirms or
/// deletes.
struct OpenLookTwice: AppIntent {
    static let title: LocalizedStringResource = "Open Look Twice"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult { .result() }
}
