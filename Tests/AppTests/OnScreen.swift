import SwiftUI
import Testing

@testable import LookTwice

/// A screen in a window of its own, for what shows only once it is drawn: what a key does, and which picture is there.
final class OnScreen {
    /// Tests that run from a command line have no application around them, and no window to draw in.
    static let isPossible = UIApplication.shared.isKind(of: UIApplication.self)

    let window: UIWindow
    private let drawings = Drawings()

    init(_ view: some View) async throws {
        func scene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        }
        // The application can still be on its way up.
        while scene() == nil { try await Task.sleep(for: .milliseconds(10)) }
        window = UIWindow(windowScene: scene()!)
        window.traitOverrides.horizontalSizeClass = .compact
        window.rootViewController = UIHostingController(rootView: view.background { Counter(drawings: drawings) })
        window.isHidden = false
    }

    /// The app's own screens on these photos.
    convenience init(_ album: Album) async throws {
        try await self.init(
            RootView().environment(album.model).environment(album.navigator).environment(album.session))
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    // MARK: Waiting

    /// Gives up when the time limit cancels the test, and says what was still to come.
    func until(
        _ what: String = "What the test waited for", sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () -> Bool
    ) async throws {
        while !isSo() {
            do { try await Task.sleep(for: .milliseconds(10)) } catch {
                Issue.record("\(what) did not come. On screen: \(paints())", sourceLocation: sourceLocation)
                throw error
            }
        }
    }

    /// Until what has changed is drawn. That takes more than one drawing, because one change leads to the next, and the
    /// keys come last. It counts them, because a busy machine takes its time.
    func untilDrawn(sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<3 {
            drawings.asked += 1
            try await Task.sleep(for: .milliseconds(20))
            try await until("A drawing", sourceLocation: sourceLocation) { drawings.done == drawings.asked }
        }
        try await until("The end of a transition", sourceLocation: sourceLocation) { !isMoving }
    }

    /// Whether one screen is still making way for another.
    private var isMoving: Bool {
        func moves(_ controller: UIViewController) -> Bool {
            controller.transitionCoordinator != nil || controller.children.contains(where: moves)
        }
        return window.rootViewController.map(moves) ?? false
    }

    // MARK: Keys

    func press(
        _ key: String, _ modifiers: UIKeyModifierFlags = [], sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try await untilDrawn(sourceLocation: sourceLocation)
        try await until("The key", sourceLocation: sourceLocation) { command(key, modifiers) != nil }
        let (command, controller) = try #require(command(key, modifiers), sourceLocation: sourceLocation)
        let action = try #require(command.action, sourceLocation: sourceLocation)
        let target = controller.target(forAction: action, withSender: command) as? NSObject
        _ = try #require(target, "Nothing takes the key.", sourceLocation: sourceLocation)
            .perform(action, with: command)
    }

    /// Whether anything on the screen has this key now.
    func takes(_ key: String, _ modifiers: UIKeyModifierFlags = []) -> Bool { command(key, modifiers) != nil }

    private func command(_ key: String, _ modifiers: UIKeyModifierFlags) -> (UIKeyCommand, UIViewController)? {
        func commands(of controller: UIViewController) -> [(UIKeyCommand, UIViewController)] {
            (controller.keyCommands ?? []).map { ($0, controller) } + controller.children.flatMap(commands)
        }
        return window.rootViewController.map(commands)?.first { $0.0.input == key && $0.0.modifierFlags == modifiers }
    }

    // MARK: Views

    /// Whether something on the screen says that it is still at work.
    var isSpinning: Bool {
        func spins(_ view: UIView) -> Bool { view is UIActivityIndicatorView || view.subviews.contains(where: spins) }
        return spins(window)
    }

    // MARK: Colors

    /// Which of these colors are on the screen, from top to bottom.
    func paints() -> [Paint] {
        spots().reduce(into: []) { found, paint in if !found.contains(paint) { found.append(paint) } }
    }

    /// The color of every spot that has one, from top to bottom. The more spots, the larger the picture.
    func spots() -> [Paint] {
        let picture = picture()
        return stride(from: 0, to: picture.height, by: 4).flatMap { y in
            stride(from: 0, to: picture.width, by: 4).compactMap { x in
                let color = picture[x, y]
                return Paint.allCases.first { $0.isLike(color) }
            }
        }
    }

    /// What the window shows, with a pixel for each point.
    func picture() -> Picture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return Picture(image.cgImage!)
    }

    struct Picture {
        let width: Int
        let height: Int
        private var bytes: [UInt8]

        init(_ image: CGImage) {
            (width, height) = (image.width, image.height)
            bytes = Array(repeating: 0, count: width * height * 4)
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        /// Red, green and blue, each from 0 to 1.
        subscript(x: Int, y: Int) -> [Double] {
            let start = (y * width + x) * 4
            return bytes[start..<start + 3].map { Double($0) / 255 }
        }
    }
}

@Observable private final class Drawings {
    var asked = 0
    @ObservationIgnored var done = 0
}

private struct Counter: View {
    let drawings: Drawings

    var body: some View {
        // Not in `onChange`, which SwiftUI leaves out when too many changes come within one frame.
        let _ = drawings.done = drawings.asked
        Color.clear.frame(width: 0, height: 0)
    }
}

/// Colors that nothing in the app has, so that a picture is known again on the screen.
enum Paint: CaseIterable {
    case magenta, green, yellow, cyan

    /// Red, green and blue.
    private var parts: [Double] {
        switch self {
        case .magenta: [1, 0, 1]
        case .green: [0, 1, 0]
        case .yellow: [1, 1, 0]
        case .cyan: [0, 1, 1]
        }
    }

    func isLike(_ color: [Double]) -> Bool { zip(parts, color).allSatisfy { abs($0 - $1) < 0.1 } }

    var image: CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor(red: parts[0], green: parts[1], blue: parts[2], alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }.cgImage!
    }
}
