extension Sequence<UInt8> {
    /// Two characters per byte. A large library has thousands of groups to name after every change, and
    /// `String(format:)` would take most of that time.
    package var hex: String {
        let digits = Array("0123456789abcdef".utf8)
        var characters: [UInt8] = []
        for byte in self {
            characters.append(digits[Int(byte >> 4)])
            characters.append(digits[Int(byte & 15)])
        }
        return String(decoding: characters, as: UTF8.self)
    }
}
