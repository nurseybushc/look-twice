import SwiftUI

extension View {
    /// Shows what the last tap did at the foot of this screen, clear of the screen’s own actions. Each screen of
    /// a stack has this, so the line stays in its column of a wide window.
    func messages(isOnCover: Bool = false) -> some View { modifier(Messages(isOnCover: isOnCover)) }
}

private struct Messages: ViewModifier {
    /// On the final review, which covers everything else.
    let isOnCover: Bool

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(ActionBarHeight.self, alignment: .bottom) { barHeight in
                if navigator.isCovered == isOnCover, let message = session.message {
                    MessageLine(message: message) { if session.message == message { session.message = nil } }
                        .padding(.bottom, 8 + barHeight)
                        .id(message.id)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: session.message)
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
        .frame(maxWidth: 560)
        .padding(.horizontal)
        .task {
            // Long enough to notice it and to read it through.
            try? await Task.sleep(for: .seconds(4 + Double(message.text.count) / 15))
            if !Task.isCancelled { dismiss() }
        }
    }
}
