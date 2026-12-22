import LookTwiceCore
import SwiftUI

/// The picture that follows a finger: toward Delete on one side, toward Keep on the other. The buttons
/// under it lie on the same sides.
struct MonthCard: View {
    let row: AssetRow
    let original: Original
    @Binding var zoom: Zoom
    let isOnTop: Bool
    /// The way the user reads. The card itself lies in a space that is never mirrored.
    let direction: LayoutDirection
    let answer: (MonthAnswer) -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// How far the finger has gone. It falls back to nothing when the finger leaves, whatever comes of it.
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var pull = 0.0

    var body: some View {
        ItemViewer(row: row, original: original, zoom: $zoom)
            .rotationEffect(.degrees(reducesMotion ? 0 : pull / 40))
            .offset(x: reducesMotion ? 0 : pull)
            .overlay(alignment: .top) {
                if abs(pull) > 20 {
                    let meant = meant(by: pull)
                    PullLabel(answer: meant, isEnough: abs(pull) > Self.enough).padding()
                        .environment(\.layoutDirection, direction)
                }
            }
            // A finger on a zoomed picture moves the picture.
            .gesture(swipe, isEnabled: isOnTop && !zoom.canShrink && !original.isPlaying)
    }

    private static let enough = 100.0

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($pull) { drag, pull, _ in pull = drag.translation.width }
            .onEnded { drag in
                let way = drag.translation.width
                // A quick flick counts too.
                let end = drag.predictedEndTranslation.width
                if abs(way) > Self.enough || (abs(end) > 3 * Self.enough && way * end > 0) { answer(meant(by: way)) }
            }
    }

    private func meant(by pull: Double) -> MonthAnswer {
        (pull < 0) == (direction == .leftToRight) ? .delete : .keep
    }
}

/// What letting go would do. It is filled once the finger has gone far enough.
private struct PullLabel: View {
    let answer: MonthAnswer
    let isEnough: Bool

    var body: some View {
        Label { Text(answer.name) } icon: { Image(systemName: answer.symbol) }
            .font(.title3.bold())
            .foregroundStyle(isEnough ? Color(.systemBackground) : .primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(isEnough ? Color.primary : Color(.systemBackground), in: .capsule)
            .overlay { Capsule().strokeBorder(Color(.separator)) }
            .accessibilityHidden(true)
    }
}

extension MonthAnswer {
    var name: LocalizedStringResource {
        switch self {
        case .delete: "Delete"
        case .keep: "Keep"
        }
    }

    var symbol: String {
        switch self {
        case .delete: "trash"
        case .keep: "checkmark"
        }
    }
}

/// The last answer, and the item it was about. A card reads it as it leaves, when it is no longer updated.
final class CardWay {
    var last: (item: ItemID, answer: MonthAnswer)?
}

/// An answered card leaves toward its side, and any other one fades. With Reduce Motion iOS fades both.
struct CardTransition: Transition {
    let item: ItemID
    let way: CardWay
    let direction: LayoutDirection

    func body(content: Content, phase: TransitionPhase) -> some View {
        let answer = way.last.flatMap { $0.item == item ? $0.answer : nil }
        let side = answer.map { ($0 == .delete) == (direction == .leftToRight) ? -1.0 : 1.0 }
        content
            .visualEffect { card, space in
                card.offset(x: phase == .didDisappear ? (side ?? 0) * space.size.width : 0)
            }
            .opacity(phase == .willAppear || (phase == .didDisappear && side == nil) ? 0 : 1)
    }
}

/// The card is one thing for VoiceOver: what it is, where it stands in the month, and both answers.
struct CardAccess: ViewModifier {
    let row: AssetRow
    let position: Int
    let total: Int
    let original: Original
    let answer: (MonthAnswer) -> Void

    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        content
            // A film brings controls of its own.
            .accessibilityElement(children: original.isPlaying ? .contain : .ignore)
            .accessibilityLabel(row.spokenName)
            .accessibilityValue(value)
            .accessibilityInputLabels([Text(row.spokenName), Text(row.typeName)])
            .accessibilityAddTraits(.isImage)
            .accessibilityAction(named: Text("Delete")) { answer(.delete) }
            .accessibilityAction(named: Text("Keep")) { answer(.keep) }
    }

    private var value: String {
        let place = String(localized: "\(position) of \(total)")
        let marks = Mark.all(for: row, in: session).map { String(localized: $0.name) }
        let length = row.media == .video ? row.spokenDuration : nil
        let size = [row.size.text, row.size.mark].map { String(localized: $0) }
        return ([place] + marks + [length].compactMap(\.self) + size).formatted(.list(type: .and, width: .narrow))
    }
}
