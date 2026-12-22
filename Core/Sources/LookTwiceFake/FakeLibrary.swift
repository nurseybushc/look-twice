import CryptoKit
import Foundation
import LookTwiceCore
import Synchronization

/// A Photos library in memory. The sample tour runs on it, and so do the tests and the test driver.
///
/// It answers the way Photos does where that matters to the contracts: a hidden item cannot be told from
/// a deleted one, a change to one item can be reported late, and a request can end without an answer.
public final class FakeLibrary: PhotoLibrary, Sendable {
    public struct Entry: Hashable, Sendable {
        public var item: LibraryItem
        /// The bytes of its original file.
        public var content: Data
        public var placement = Placement()
        public var isHidden = false
        /// Part of the user's selection at limited access.
        public var isSelected = true
        /// The original file is on this device and not only in iCloud.
        public var isOnDevice = true
    }

    struct State {
        var entries: [ItemID: Entry] = [:]
        var access = PhotosAccess.full
        /// Moves with every change, and dates each one.
        var tick = 0
        var changes: [(tick: Int, item: ItemID)] = []
        /// Tokens taken before this tick no longer work.
        var historyStart = 0
        var issued = 0
        var pending: [LibraryNotice] = []
        var holdsNotices = false
        var reader: AsyncStream<LibraryNotice>.Continuation?
        var requests: [[ItemID]] = []
        /// The items of each request without an answer, by its number.
        var asked: [Int: Set<ItemID>] = [:]
        var prompt: @Sendable ([ItemID]) async -> PromptChoice = { _ in .delete }
        var saving = SaveBehavior()
    }

    let state: Mutex<State>

    public init(access: PhotosAccess = .full) { state = Mutex(State(access: access)) }

    // MARK: PhotoLibrary

    public func access() -> PhotosAccess { state.withLock { $0.access } }

    public func identifiers() -> [ItemID] {
        state.withLock { state in state.entries.values.filter { state.shows($0) }.map(\.item.id).sorted() }
    }

    public func items(_ ids: Set<ItemID>) -> [ItemID: LibraryItem] {
        state.withLock { state in
            ids.reduce(into: [:]) { found, id in
                if let entry = state.entries[id], state.shows(entry) { found[id] = entry.item }
            }
        }
    }

    public func items(capturedNear dates: Set<Date>) -> [LibraryItem] {
        state.withLock { state in
            state.entries.values.filter { entry in
                guard state.shows(entry), let captured = entry.item.capturedAt else { return false }
                return dates.contains { abs($0.timeIntervalSince(captured)) < 1 }
            }.map(\.item).sorted { $0.id < $1.id }
        }
    }

    public func historyToken() -> HistoryToken? {
        state.withLock { HistoryToken(data: Data(String($0.tick).utf8)) }
    }

    public func history(since token: HistoryToken) throws(HistoryUnavailable) -> LibraryHistory {
        let found: LibraryHistory? = state.withLock { state in
            // Below full access the app gets no history from Photos either.
            guard state.access == .full, let since = Int(String(decoding: token.data, as: UTF8.self)),
                since >= state.historyStart
            else { return nil }
            return LibraryHistory(
                touched: Set(state.changes.filter { $0.tick > since }.map(\.item)),
                token: HistoryToken(data: Data(String(state.tick).utf8)))
        }
        guard let found else { throw HistoryUnavailable() }
        return found
    }

    public func notices() -> AsyncStream<LibraryNotice> {
        AsyncStream { reader in state.withLock { $0.reader = reader } }
    }

    // MARK: What happens in Photos

    /// Every item, in view or not.
    public var entries: [ItemID: Entry] { state.withLock { $0.entries } }
    public subscript(id: ItemID) -> Entry? { state.withLock { $0.entries[id] } }

    public func add(_ item: LibraryItem, content: Data? = nil, placement: Placement = Placement()) {
        change([item.id]) { state in
            var item = item
            item.modifiedAt = item.modifiedAt ?? state.date
            let content = content ?? Data(item.id.rawValue.utf8)
            state.entries[item.id] = Entry(item: item, content: content, placement: placement)
        }
    }

    /// An edit changes what the item shows. The original file stays inside it.
    public func edit(_ id: ItemID) { update(id, .content) { $0.isEdited = true } }
    public func revert(_ id: ItemID) { update(id, .content) { $0.isEdited = false } }
    public func setFavorite(_ isFavorite: Bool, _ id: ItemID) { update(id, .metadata) { $0.isFavorite = isFavorite } }
    /// The user picks a photo of a burst, or takes that back.
    public func setPicked(_ isPicked: Bool, _ id: ItemID) { update(id, .metadata) { $0.isBurstPick = isPicked } }
    public func setDate(_ date: Date?, _ id: ItemID) { update(id, .metadata) { $0.capturedAt = date } }
    /// Changes something the app does not store, as adding a caption would.
    public func touch(_ id: ItemID) { update(id, .metadata) { _ in } }

    /// Replaces the item's file without an edit, so only its digest shows it.
    public func replaceContent(_ content: Data, of id: ItemID) {
        update(id, .metadata) { _ in }
        state.withLock { $0.entries[id]?.content = content }
    }

    /// A delete in Photos, on this device or another.
    public func remove(_ ids: Set<ItemID>) {
        change(ids) { state in for id in ids { state.entries[id] = nil } }
    }

    public func setHidden(_ isHidden: Bool, _ id: ItemID) {
        change([id]) { $0.entries[id]?.isHidden = isHidden }
    }

    public func setSelected(_ isSelected: Bool, _ id: ItemID) {
        change([id]) { $0.entries[id]?.isSelected = isSelected }
    }

    public func setOnDevice(_ isOnDevice: Bool, _ id: ItemID) {
        state.withLock { $0.entries[id]?.isOnDevice = isOnDevice }
    }

    /// iOS reports an access change without saying which items went out of view.
    public func setAccess(_ access: PhotosAccess) {
        change([], notice: .withoutDetails) { $0.access = access }
    }

    /// The history no longer reaches back to any token given out so far.
    public func loseHistory() {
        state.withLock {
            $0.tick += 1
            $0.historyStart = $0.tick
        }
    }

    /// Every identifier changes, as when the store is carried to another device.
    /// - Returns: the new identifier of each item.
    @discardableResult
    public func replaceIdentifiers() -> [ItemID: ItemID] {
        var renamed: [ItemID: ItemID] = [:]
        change([], notice: .withoutDetails) { state in
            // An item added since the last time can have the name that another one had before it.
            let entries = state.entries
            state.entries = [:]
            for (id, var entry) in entries {
                let new = ItemID(id.rawValue + "'")
                entry.item = entry.item.withID(new)
                state.entries[new] = entry
                renamed[id] = new
            }
            // A request holds on to its items, whatever they are called.
            state.asked = state.asked.mapValues { Set($0.compactMap { renamed[$0] }) }
            state.historyStart = state.tick
        }
        return renamed
    }

    // MARK: Late notices

    /// Keeps notices back until `takeNotices`, so a change can reach the app after it has acted.
    public func holdNotices(_ hold: Bool = true) { state.withLock { $0.holdsNotices = hold } }

    /// The notices kept back, oldest first.
    /// - Parameter item: only those that name this item.
    public func takeNotices(for item: ItemID? = nil) -> [LibraryNotice] {
        state.withLock { state in
            guard let item else {
                defer { state.pending = [] }
                return state.pending
            }
            let taken = state.pending.filter { $0.touched.contains(item) }
            state.pending.removeAll { $0.touched.contains(item) }
            return taken
        }
    }

    // MARK: Changing

    private func update(_ id: ItemID, _ kind: ChangeKind, _ body: (inout LibraryItem) -> Void) {
        change([id], kind: kind) { state in
            guard var entry = state.entries[id] else { return }
            body(&entry.item)
            entry.item.modifiedAt = state.date
            if kind == .content { entry.item.contentChangedAt = state.date }
            state.entries[id] = entry
        }
    }

    func change(
        _ items: Set<ItemID>, kind: ChangeKind? = nil, notice: LibraryNotice? = nil, _ body: (inout State) -> Void
    ) {
        state.withLock { state in
            state.tick += 1
            body(&state)
            for item in items { state.changes.append((state.tick, item)) }
            let kinds = kind.map { kind in Dictionary(uniqueKeysWithValues: items.map { ($0, kind) }) } ?? [:]
            let notice = notice ?? LibraryNotice(touched: items, kinds: kinds)
            if state.holdsNotices { state.pending.append(notice) } else { state.reader?.yield(notice) }
        }
    }
}

extension FakeLibrary.State {
    /// What the app's fetches return. Hidden items are never among them.
    func shows(_ entry: FakeLibrary.Entry) -> Bool {
        switch access {
        case .full: !entry.isHidden
        case .limited: !entry.isHidden && entry.isSelected
        case .notAsked, .declined, .restricted: false
        }
    }

    /// The time of the present change. It never repeats, so every change moves a modification date.
    var date: Date { Date(timeIntervalSinceReferenceDate: 700_000_000 + Double(tick)) }
}

extension LibraryItem {
    func withID(_ id: ItemID) -> LibraryItem {
        LibraryItem(
            id: id, media: media, traits: traits, capturedAt: capturedAt, modifiedAt: modifiedAt,
            contentChangedAt: contentChangedAt, pixelWidth: pixelWidth, pixelHeight: pixelHeight, duration: duration,
            isFavorite: isFavorite, isEdited: isEdited, burst: burst, isBurstPick: isBurstPick, files: files)
    }
}

// MARK: - Deleting

/// What the user does with the iOS prompt, or what goes wrong with it.
public enum PromptChoice: Sendable {
    case delete
    case dontAllow
    case fail(DeleteFailure)
    /// The request never answers. `removing` says whether Photos deleted the items all the same.
    case noAnswer(removing: Bool)
}

extension FakeLibrary: PhotoDeleter {
    /// Decides every delete request from here on.
    public func onPrompt(_ choose: @escaping @Sendable ([ItemID]) async -> PromptChoice) {
        state.withLock { $0.prompt = choose }
    }

    /// Every list the app has asked to delete, in order.
    public var requests: [[ItemID]] { state.withLock { $0.requests } }

    public func delete(_ items: [ItemID]) async -> DeleteAnswer {
        let (number, prompt) = state.withLock { state in
            state.requests.append(items)
            state.asked[state.requests.count] = Set(items)
            return (state.requests.count, state.prompt)
        }
        let choice = await prompt(items)
        let asked = state.withLock { $0.asked.removeValue(forKey: number) ?? [] }
        switch choice {
        case .delete:
            remove(asked)
            return .success
        case .dontAllow: return .refused
        case .fail(let failure): return .failed(failure)
        case .noAnswer(let removing):
            if removing { remove(asked) }
            return await forever()
        }
    }

    /// Suspends for good, as a request does whose answer never comes.
    func forever<Answer>() async -> Answer {
        await withUnsafeContinuation { (_: UnsafeContinuation<Answer, Never>) in }
    }
}
