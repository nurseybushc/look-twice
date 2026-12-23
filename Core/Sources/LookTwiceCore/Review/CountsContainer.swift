import Foundation

/// The defaults of the App Group, where the app leaves its counts for the widget and for Shortcuts.
///
/// No counts are not three zeros. They mean that nothing can be said before the app was open again.
public struct CountsContainer {
    private static let key = "counts"
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults) { self.defaults = defaults }

    /// nil in a build that is in no App Group, as an unsigned one. Its defaults would open all the same, share
    /// nothing, and fill the log with complaints.
    /// - Parameter bundle: the app or the widget. Its Info.plist names the group.
    public init?(of bundle: Bundle) {
        guard let group = bundle.object(forInfoDictionaryKey: "AppGroup") as? String,
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
            let defaults = UserDefaults(suiteName: group)
        else { return nil }
        self.init(defaults)
    }

    /// nil when nothing was shared, when it was cleared, and when another version left something unreadable.
    public var counts: SharedCounts? {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SharedCounts.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key) }
    }
}
