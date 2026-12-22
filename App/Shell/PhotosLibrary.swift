import LookTwiceCore

extension OwnLibrary {
    // Filled in once the Photos adapters are here.
    static let photos = OwnLibrary(open: { throw CancellationError() }, askForAccess: {}, chooseMore: {})
}
