import SwiftUI

/// One line at the foot of the screen about what a tap did. It leaves by itself, so it never carries
/// anything the user could not find again on the screen it is about.
struct MessageLine: View {
    let message: Message
    let dismiss: () -> Void
    @Environment(Navigator.self) private var navigator

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(message.text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color(.separator)) }
        .frame(maxWidth: 560)
        .padding(.horizontal)
        // Clear of the tab bar and of the screen's own actions.
        .padding(.bottom, 64 + (navigator.bars.values.max() ?? 0))
        .task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { dismiss() }
        }
    }
}
