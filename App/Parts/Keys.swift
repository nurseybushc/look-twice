import SwiftUI

/// The keys of every action, in one table, so that no two actions on a screen share one. The app has no
/// text field, so single letters are free. A button takes its key with `key(_:)`.
extension KeyboardShortcut {
    static let delete = KeyboardShortcut(.delete, modifiers: [])
    static let keep = KeyboardShortcut("k", modifiers: [])
    static let undo = KeyboardShortcut("z")
    static let next = KeyboardShortcut(.rightArrow, modifiers: [])
    static let previous = KeyboardShortcut(.leftArrow, modifiers: [])
    static let play = KeyboardShortcut(.space, modifiers: [])
    /// Where two videos can play, the second one's.
    static let playOther = KeyboardShortcut(.space, modifiers: .shift)
    static let zoomIn = KeyboardShortcut("+")
    static let zoomOut = KeyboardShortcut("-")
    static let fullQuality = KeyboardShortcut("f", modifiers: [])
    /// While a picture is zoomed in. The arrows by themselves go on to another photo.
    static let showLeft = KeyboardShortcut(.leftArrow, modifiers: .option)
    static let showRight = KeyboardShortcut(.rightArrow, modifiers: .option)
    static let showAbove = KeyboardShortcut(.upArrow, modifiers: .option)
    static let showBelow = KeyboardShortcut(.downArrow, modifiers: .option)

    static let makeKeeper = KeyboardShortcut("m", modifiers: [])
    static let compare = KeyboardShortcut("c", modifiers: [])
    static let queueOthers = KeyboardShortcut(.delete)
    static let keepAll = KeyboardShortcut("k")
    static let moveBack = KeyboardShortcut("b")

    /// Not Command-M, which puts a window into the Dock.
    static let measure = KeyboardShortcut("s", modifiers: [])
    static let makeCopy = KeyboardShortcut("n")
    static let cancelCopy = KeyboardShortcut(".")
    static let checkAgain = KeyboardShortcut("r")
    static let queueOriginal = KeyboardShortcut(.delete)
    static let keepBoth = KeyboardShortcut("k")

    /// Between what is still to review and what was reviewed.
    static let otherShelf = KeyboardShortcut("r", modifiers: [])
    static let settings = KeyboardShortcut(",")
    /// Command-1 for the first place of the app, and so on. The tenth has Command-0.
    static func place(_ number: Int) -> KeyboardShortcut {
        KeyboardShortcut(KeyEquivalent(Character("\(number % 10)")))
    }

    static let yes = KeyboardShortcut("y", modifiers: [])
    static let no = KeyboardShortcut("n", modifiers: [])

    /// And back in, once all are out.
    static let leaveAllOut = KeyboardShortcut("l", modifiers: [])
    static let review = KeyboardShortcut(.return)
    static let showPhotos = KeyboardShortcut("p", modifiers: [])
    static let tick = KeyboardShortcut("t", modifiers: [])
    /// Not plain Return: nobody should confirm a delete by leaning on a key.
    static let confirm = KeyboardShortcut(.return, modifiers: [.command, .shift])
}

extension EnvironmentValues {
    /// Whether this screen is the one in front.
    @Entry var takesKeys = true
}

extension View {
    /// The key of a button while its screen is in front. It does what a tap on the button does at that moment.
    ///
    /// SwiftUI looks through all of the window, the screens further down and in other tabs too, and presses the first
    /// button that has the key. That one can belong to a photo nobody sees.
    ///
    /// The key lies behind the button, where a menu does not look. An item of a menu takes `keyboardShortcut` itself.
    func key(_ key: KeyboardShortcut?) -> some View { modifier(FrontKey(key: key)) }

    /// For what a sheet shows: the screen below it takes no keys while the sheet is open.
    /// - Parameter isOpen: where the navigator notes that.
    func takesKeysFromBelow(
        noting isOpen: ReferenceWritableKeyPath<Navigator, Bool> = \.hasSheet
    ) -> some View { modifier(SheetKeys(isOpen: isOpen)) }
}

private struct FrontKey: ViewModifier {
    let key: KeyboardShortcut?
    /// Another one each time the button is drawn, since what it does may have changed.
    let drawing = UUID()
    @Environment(\.takesKeys) private var takesKeys

    func body(content: Content) -> some View {
        content.background {
            // SwiftUI keeps the action a key was given first, and with it the photo that was on screen then. So the key
            // belongs to a twin of the button that nobody sees, and each drawing makes another one. The last one leaves
            // at once, whatever is animated.
            if let key {
                // Under another screen it stays, and only its key goes. SwiftUI can overlook that a button left when it
                // had only just come, and its key would go on working.
                content.keyboardShortcut(takesKeys ? key : nil).hidden().id(drawing).transition(.identity)
            }
        }
    }
}

private struct SheetKeys: ViewModifier {
    let isOpen: ReferenceWritableKeyPath<Navigator, Bool>
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        content
            .environment(\.takesKeys, true)
            .onAppear { navigator[keyPath: isOpen] = true }
            .onDisappear { navigator[keyPath: isOpen] = false }
    }
}
