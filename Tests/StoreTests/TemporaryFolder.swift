import Foundation

/// A folder of a test's own. It goes when the test does.
final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(
        component: "store-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    private init(copying other: TemporaryFolder) throws { try FileManager.default.copyItem(at: other.url, to: url) }
    deinit { try? FileManager.default.removeItem(at: url) }

    /// The files as they are now, in another folder. That is what a kill at this moment leaves behind.
    func copy() throws -> TemporaryFolder { try TemporaryFolder(copying: self) }

    /// The bytes of every file, by its path in here.
    func contents() throws -> [String: Data] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).reduce(into: [:]) { files, path in
            let file = url.appending(path: path)
            if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                files[path] = try Data(contentsOf: file)
            }
        }
    }

    /// The files that hold this text anywhere, whatever else is in them.
    func files(holding text: String) throws -> [String] {
        try contents().filter { $0.value.range(of: Data(text.utf8)) != nil }.keys.sorted()
    }
}
