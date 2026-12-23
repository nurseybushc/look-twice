import LookTwiceCore
import SwiftUI

/// What can be made of the items in a sheet.
///
/// For that the app looks into the file of a video, and a look can't be called off. So it looks at one item at a time,
/// and passes over what has left the screen by then.
@Observable
final class Offers {
    typealias Answer = Result<CopyOffer, CopyRefusal>

    /// What an answer goes by. Once this has changed, the item is looked at again.
    struct Subject: Equatable {
        private let state: ItemState
        private let locks: Set<Lock>
        /// iOS shows the albums at full access only.
        private let access: PhotosAccess

        init(_ row: AssetRow, in session: Session) {
            state = row.state
            access = session.status.access
            // That a copy of it is being made is no news to the sheet that has just started it.
            locks = session.locks(on: row).subtracting([.copyJob])
        }
    }

    private var known: [ItemID: (answer: Answer, subject: Subject?)] = [:]
    /// Each with the view that asked. The next screen is up before the rows of the last one are gone, and one that goes
    /// must not take the question of the other with it.
    @ObservationIgnored private var waiting: [(item: ItemID, asker: UUID)] = []
    @ObservationIgnored private var isLooking = false
    /// When a row last got a reason or lost it. That has moved the rows below it.
    @ObservationIgnored private(set) var lastMove: ContinuousClock.Instant?

    /// The last answer, also while a newer one is on its way.
    subscript(item: ItemID) -> Answer? { known[item]?.answer }

    /// Whether the app has yet to look at this item as it is now.
    func isOpen(_ row: AssetRow, in session: Session) -> Bool { known[row.id]?.subject != Subject(row, in: session) }

    func ask(about rows: [AssetRow], for asker: UUID, in session: Session) {
        for row in rows {
            // A refusal is about that moment only.
            if case .success? = self[row.id], !isOpen(row, in: session) { continue }
            waiting.append((row.id, asker))
        }
        guard !isLooking, !waiting.isEmpty else { return }
        isLooking = true
        Task { [weak self] in
            // It ends with the sheet that holds the answers.
            while let self, let item = waiting.first?.item {
                // One look answers everyone who has asked by now.
                waiting.removeAll { $0.item == item }
                await look(at: item, in: session)
            }
            self?.isLooking = false
        }
    }

    /// Asks once more where the video was not on this device. The user may have opened it in Photos meanwhile, as they
    /// were told to, and nothing about the item says so.
    func askAgain(about rows: [AssetRow], for asker: UUID, in session: Session) {
        let unread = rows.filter { if case .success(let offer)? = self[$0.id] { offer.isUnread } else { false } }
        for row in unread { known[row.id]?.subject = nil }
        ask(about: unread, for: asker, in: session)
    }

    func passOver(_ asker: UUID) { waiting.removeAll { $0.asker == asker } }

    private func look(at item: ItemID, in session: Session) async {
        guard let row = session.index.rows[item] else { return }
        let subject = Subject(row, in: session), before = reason(for: row, in: session)
        do throws(CopyRefusal) {
            known[item] = (.success(try await session.engine.copies.offer(for: item)), subject)
        } catch {
            known[item] = (.failure(error), subject)
        }
        if reason(for: row, in: session) != before { lastMove = .now }
    }
}

extension View {
    /// Has these items looked at while this is on screen: again when one of them has changed, and after a return to the
    /// app when a file was not on this device.
    func asks(_ offers: Offers, about rows: [AssetRow]) -> some View { modifier(Asks(offers: offers, rows: rows)) }
}

private struct Asks: ViewModifier {
    let offers: Offers
    let rows: [AssetRow]
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var phase
    @State private var asker = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear(perform: ask)
            .onChange(of: rows.map { Offers.Subject($0, in: session) }, ask)
            .onChange(of: phase) {
                if phase == .active { offers.askAgain(about: rows, for: asker, in: session) }
            }
            .onDisappear { offers.passOver(asker) }
    }

    private func ask() { offers.ask(about: rows, for: asker, in: session) }
}

extension Offers {
    /// Why nothing can be made of an item. nil also while nobody has looked at it.
    func reason(for row: AssetRow, in session: Session) -> LocalizedStringResource? {
        switch self[row.id] {
        // Which lock it is says more than that there is one.
        case .success(let offer)? where offer.exclusion == .locked: session.locks(on: row).line ?? offer.exclusionLine
        case .success(let offer)?: offer.exclusionLine
        case .failure(let refusal)?: refusal.line
        case nil: nil
        }
    }
}
