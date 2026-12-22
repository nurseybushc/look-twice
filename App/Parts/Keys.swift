import SwiftUI

/// The keys of every action, in one table, so that no two actions on a screen share one. The app has no
/// text field, so single letters are free.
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

    static let makeKeeper = KeyboardShortcut("m", modifiers: [])
    static let compare = KeyboardShortcut("c", modifiers: [])
    static let queueOthers = KeyboardShortcut(.delete)
    static let keepAll = KeyboardShortcut("k")
    static let moveBack = KeyboardShortcut("b")

    static let measure = KeyboardShortcut("m")
    static let makeCopy = KeyboardShortcut("n")
    static let checkAgain = KeyboardShortcut("r")
    static let queueOriginal = KeyboardShortcut(.delete)
    static let keepBoth = KeyboardShortcut("k")

    static let review = KeyboardShortcut(.return)
    /// Not plain Return: nobody should confirm a delete by leaning on a key.
    static let confirm = KeyboardShortcut(.return, modifiers: [.command, .shift])
}
