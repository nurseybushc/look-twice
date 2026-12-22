import Foundation

/// Photos access as the user last set it.
public enum PhotosAccess: String, Codable, Sendable, CaseIterable {
    case notAsked, declined, restricted, limited, full

    /// How much of the library the app can see. Access shrinks when this goes down.
    public var reach: Int {
        switch self {
        case .notAsked, .declined, .restricted: 0
        case .limited: 1
        case .full: 2
        }
    }
}

/// Everything the app reads from the Photos library. PhotoKit answers in the app, and a fake answers in
/// the sample tour and in tests.
///
/// The reads are synchronous so the delete queue can recheck a list, journal the attempt and lock its
/// photos without a suspension point. An item missing from an answer cannot be fetched. That never
/// proves it was deleted: it may be hidden, or outside a limited selection.
public protocol PhotoLibrary: Sendable {
    func access() -> PhotosAccess
    /// Every item in view, including every photo of a burst. Hidden items and shared albums are not in view.
    func identifiers() -> [ItemID]
    func items(_ ids: Set<ItemID>) -> [ItemID: LibraryItem]
    /// Every item in view whose capture date is within a second of one of these dates.
    func items(capturedNear dates: Set<Date>) -> [LibraryItem]
    func historyToken() -> HistoryToken?
    /// What changed since the token was taken.
    func history(since token: HistoryToken) throws(HistoryUnavailable) -> LibraryHistory
    /// A notice for every change while the app runs. One consumer at a time.
    func notices() -> AsyncStream<LibraryNotice>
}

public struct HistoryToken: Hashable, Codable, Sendable {
    public let data: Data
    public init(data: Data) { self.data = data }
}

/// The token expired, or Photos has no details for part of the history.
public struct HistoryUnavailable: Error, Hashable, Sendable {
    public init() {}
}

public struct LibraryHistory: Hashable, Sendable {
    /// Every item added, changed or removed since the token.
    public var touched: Set<ItemID>
    public var token: HistoryToken

    public init(touched: Set<ItemID>, token: HistoryToken) {
        self.touched = touched
        self.token = token
    }
}

/// What Photos says when the library changes while the app is running.
public struct LibraryNotice: Hashable, Sendable {
    /// Every item it names: added, changed, or no longer in view.
    public var touched: Set<ItemID>
    /// What kind of change it was, for the items Photos classified.
    public var kinds: [ItemID: ChangeKind]
    /// Photos named every changed item. When it did not, the app compares everything again.
    public var isComplete: Bool

    public init(touched: Set<ItemID>, kinds: [ItemID: ChangeKind] = [:], isComplete: Bool = true) {
        self.touched = touched
        self.kinds = kinds
        self.isComplete = isComplete
    }

    public static let withoutDetails = LibraryNotice(touched: [], isComplete: false)
}

/// The one way a photo leaves the library. The app links the real one only while the real-delete gate is open.
public protocol PhotoDeleter: Sendable {
    /// Sends one change request that deletes these photos, which makes iOS ask the user.
    /// It returns when Photos answers. That can take as long as the user does, and it can be never.
    func delete(_ items: [ItemID]) async -> DeleteAnswer
}

public enum DeleteAnswer: Hashable, Sendable {
    case success
    /// The user chose Don't Allow.
    case refused
    case failed(DeleteFailure)
}

/// Why a request was not carried out.
public enum DeleteFailure: Hashable, Sendable {
    /// The app has no access to Photos, so it asked nothing.
    case noAccess
    /// Photos did not return these, or lets no app delete them. So the app asked nothing.
    case notDeletable(Set<ItemID>)
    /// Photos answered with an error, and named the items it is about if it could.
    case error(about: Set<ItemID>)
}
