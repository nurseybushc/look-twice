import SwiftUI

extension View {
    /// Shows what the last tap did at the foot of this screen, clear of the screen’s own actions. Each screen of
    /// a stack has this, so the line stays in its column of a wide window.
    func messages() -> some View { modifier(Messages()) }
}

private struct Messages: ViewModifier {
    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(ActionBarHeight.self, alignment: .bottom) { barHeight in
                ZStack {
                    if let message = session.message {
                        MessageLine(message: message) { if session.message == message { session.message = nil } }
                            .padding(.bottom, 8 + barHeight)
                            .id(message.id)
                            .transition(.opacity)
                    }
                }
                // Around the line alone. A screen can change in the same moment, and a page that takes the line away as
                // it opens would let its pictures grow into place.
                .animation(.default, value: session.message)
            }
    }
}

/// One line about what a tap did. It leaves by itself, so it never carries anything the user could not find
/// again on the screen it is about.
private struct MessageLine: View {
    let message: Message
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(message.text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .accessibilityIdentifier("message")
            Button(action: dismiss) {
                Image(systemName: "xmark").foregroundStyle(.secondary).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color(.separator)) }
        .contentShape(.rect)
        .onTapGesture(perform: dismiss)
        // Larger, it would cover most of a small screen. VoiceOver has read it out.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .readable)
        .padding(.horizontal)
    }
}
