import Foundation

/// Where the project lives. The app only hands these to the browser, and never opens a connection itself.
nonisolated enum ProjectLinks {
    static let source = URL(string: "https://github.com/nurseybushc/look-twice")!
    static let privacyPolicy = URL(string: "https://github.com/nurseybushc/look-twice/blob/main/PRIVACY.md")!
}
