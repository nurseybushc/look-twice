import LookTwiceCore
import LookTwicePhotos
import SwiftUI
import Testing

/// The person who holds the device. A test asks them on a screen of its own, over whatever the app shows.
@MainActor enum Person {
    private static var window: UIWindow?

    static let iCloudPhotos = Task {
        await says("Is iCloud Photos on? Settings says so, under your name, iCloud, Photos.", ["On", "Off"])
    }

    /// Has something done, and returns when it is.
    static func does(_ step: String, to item: LookTwiceCore.LibraryItem? = nil) async throws {
        if await says(step, ["Continue", "Leave this test out"], about: item) != "Continue" {
            try Test.cancel("The person left this out.")
        }
    }

    /// Asks this beside a picture of what it is about, and waits for one of the answers.
    static func says(
        _ question: String, _ answers: [String], about item: LookTwiceCore.LibraryItem? = nil
    ) async -> String {
        var picture: CGImage?
        if let item { picture = await PhotoKitImages().thumbnail(of: item.id, longEdge: 512) }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = UIWindow(windowScene: scenes[0])
        let (taps, tapped) = AsyncStream.makeStream(of: String.self)
        window.rootViewController = UIHostingController(
            rootView: Question(text: question, item: item, picture: picture, answers: answers) { tapped.yield($0) })
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        self.window = window
        defer { self.window = nil }
        // A stream, because a button can be tapped twice before its screen is gone.
        for await tap in taps { return tap }
        return ""
    }
}

private struct Question: View {
    let text: String
    let item: LookTwiceCore.LibraryItem?
    let picture: CGImage?
    let answers: [String]
    let answer: (String) -> Void

    var body: some View {
        VStack(spacing: 24) {
            if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(maxHeight: 320) }
            if let item {
                Text("\(item.fileName ?? "")\n\(item.capturedAt?.formatted() ?? "No date")").font(.footnote)
            }
            Text(text).font(.title3)
            ForEach(answers, id: \.self) { name in
                Button(name) { answer(name) }.buttonStyle(.borderedProminent)
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
