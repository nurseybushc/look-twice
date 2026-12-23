import SwiftUI
import Testing

@testable import LookTwice

/// A screen in a window of its own, for what shows only once it is drawn: what a key does, and which picture is there.
final class OnScreen {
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

    /// A screen of the app, or all of them, on the user's own library.
    convenience init(_ view: some View = RootView(), in model: AppModel) async throws {
        try await self.init(view.environment(model).environment(model.navigator).environment(model.library))
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    // MARK: Waiting

    /// Says what was on screen instead.
    func until(
        _ what: String = "What the test waited for", sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () -> Bool
    ) async throws {
        try #require(
            await comes(isSo), "\(what) did not come. On screen: \(paints())", sourceLocation: sourceLocation)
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

    // MARK: What lies over what

    /// How many screens lie on top of each other, in the place that has the most.
    var depth: Int {
        func depths(_ controller: UIViewController) -> [Int] {
            [(controller as? UINavigationController)?.viewControllers.count ?? 0] + controller.children.flatMap(depths)
        }
        return window.rootViewController.map(depths)?.max() ?? 0
    }

    enum Layer { case question, sheet, cover, moving }

    /// What lies over the screens, the last one on top. While one comes or goes it is only `moving`, and iOS takes no
    /// other change then.
    var layers: [Layer] {
        sequence(first: window.rootViewController) { $0?.presentedViewController }.dropFirst().compactMap(\.self).map {
            if $0.transitionCoordinator != nil { return .moving }
            if $0 is UIAlertController { return .question }
            return [.fullScreen, .overFullScreen].contains($0.modalPresentationStyle) ? .cover : .sheet
        }
    }

    // MARK: Phones

    /// From the smallest one with a home indicator to the largest.
    nonisolated static let phones = [
        CGSize(width: 375, height: 812), CGSize(width: 393, height: 852), CGSize(width: 440, height: 956),
    ]
    nonisolated static let phoneOnItsSide = CGSize(width: 852, height: 393)

    /// Makes the window as large as this phone, with the room that iOS leaves for the camera and the home indicator.
    func resize(to phone: CGSize, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let isUpright = phone.height > phone.width
        window.frame.size = phone
        window.traitOverrides.verticalSizeClass = isUpright ? .regular : .compact
        // The window’s own margins follow its size.
        try await untilDrawn(sourceLocation: sourceLocation)
        let own = window.safeAreaInsets, side: Double = isUpright ? 0 : 59
        window.rootViewController?.additionalSafeAreaInsets = UIEdgeInsets(
            top: (isUpright ? 59 : 0) - own.top, left: side - own.left,
            bottom: (isUpright ? 34 : 21) - own.bottom, right: side - own.right)
        try await untilDrawn(sourceLocation: sourceLocation)
    }

    /// How many points of the page do not fit on the screen.
    func overflow(sourceLocation: SourceLocation = #_sourceLocation) throws -> Double {
        let page = try #require(lists.first, sourceLocation: sourceLocation)
        let bars = page.adjustedContentInset
        return page.contentSize.height + bars.top + bars.bottom - page.bounds.height
    }

    // MARK: Lists

    /// Everything that scrolls.
    var lists: [UIScrollView] {
        func lists(in view: UIView) -> [UIScrollView] {
            [view as? UIScrollView].compactMap(\.self) + view.subviews.flatMap(lists)
        }
        return lists(in: window)
    }

    /// The list on the screen, once it has rows.
    func rows(sourceLocation: SourceLocation = #_sourceLocation) async throws -> UICollectionView {
        func rows() -> UICollectionView? {
            lists.lazy.compactMap { $0 as? UICollectionView }.first { !$0.visibleCells.isEmpty }
        }
        try await until("The rows", sourceLocation: sourceLocation) { rows() != nil }
        return rows()!
    }

    /// Waits until a tap gets to the list, and sees that none does right after a change. A slow machine can miss that
    /// moment, so each change begins another one.
    func untilSettled(
        sourceLocation: SourceLocation = #_sourceLocation, after change: () async -> Void
    ) async throws {
        try await until("A list that takes a tap", sourceLocation: sourceLocation) { reachesList }
        var changes = 0
        repeat {
            changes += 1
            try #require(
                changes <= 100, "A tap got to the list after every change.", sourceLocation: sourceLocation)
            await change()
            for _ in 0..<20 where reachesList { try await Task.sleep(for: .milliseconds(10)) }
        } while reachesList
        try await until("The end of the moment", sourceLocation: sourceLocation) { reachesList }
    }

    /// Whether a tap gets to the list, or to the words of a group. In a wide window those stand on the right.
    var reachesList: Bool {
        var view = window.hitTest(CGPoint(x: window.bounds.width * 0.8, y: window.bounds.midY), with: nil)
        while let now = view, !(now is UIScrollView) { view = now.superview }
        return view != nil
    }

    // MARK: Keys

    /// - Parameter times: so fast that the screen stays the same in between.
    func press(
        _ key: String, _ modifiers: UIKeyModifierFlags = [], times: Int = 1,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try await untilDrawn(sourceLocation: sourceLocation)
        try await until("The key", sourceLocation: sourceLocation) { command(key, modifiers) != nil }
        let (command, controller) = try #require(command(key, modifiers), sourceLocation: sourceLocation)
        let action = try #require(command.action, sourceLocation: sourceLocation)
        let target = try #require(
            controller.target(forAction: action, withSender: command) as? NSObject, "Nothing takes the key.",
            sourceLocation: sourceLocation)
        for _ in 0..<times { target.perform(action, with: command) }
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
