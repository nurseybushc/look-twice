import Foundation

/// A journal in one file, an entry per line. An entry is on disk when `append` returns.
public struct FileJournal: JournalStorage {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func read() throws -> [Data] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        // Every whole entry ends in a newline, so whatever follows the last one was cut short.
        guard let end = data.lastIndex(of: Self.newline) else { return [] }
        return data[...end].split(separator: Self.newline).map { Data($0) }
    }

    public func append(_ entry: Data) throws {
        try write(to: file) { descriptor in
            // A crash can leave half an entry behind. Cut it off, or the next entry would join onto it.
            let length = lseek(descriptor, 0, SEEK_END)
            guard length >= 0 else { throw Self.failure() }
            let whole = try Self.wholeLength(descriptor, length)
            if whole != length, ftruncate(descriptor, whole) != 0 { throw Self.failure() }
            guard lseek(descriptor, whole, SEEK_SET) == whole else { throw Self.failure() }
            do {
                try Self.writeAll(descriptor, entry + [Self.newline])
                try Self.flush(descriptor)
            } catch {
                // The caller treats a failed write as one that never happened, so the file must agree.
                ftruncate(descriptor, whole)
                throw error
            }
        }
    }

    public func replace(with entries: [Data]) throws {
        let draft = file.appendingPathExtension("draft")
        try? FileManager.default.removeItem(at: draft)
        do {
            try write(to: draft) { descriptor in
                try Self.writeAll(descriptor, Data(entries.map { $0 + [Self.newline] }.joined()))
                try Self.flush(descriptor)
            }
            guard rename(draft.path, file.path) == 0 else { throw Self.failure() }
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
        // The rename itself is only on disk once the folder is.
        let folder = open(file.deletingLastPathComponent().path, O_RDONLY)
        if folder >= 0 {
            _ = fcntl(folder, F_FULLFSYNC)
            close(folder)
        }
    }

    private static let newline = UInt8(ascii: "\n")

    private func write(to url: URL, _ body: (Int32) throws -> Void) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_RDWR | O_CREAT, 0o600)
        guard descriptor >= 0 else { throw Self.failure() }
        defer { close(descriptor) }
        try body(descriptor)
    }

    private static func writeAll(_ descriptor: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let written = Foundation.write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw failure()
                }
                offset += written
            }
        }
    }

    /// `fsync` alone leaves the bytes in the drive's cache.
    private static func flush(_ descriptor: Int32) throws {
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        guard fsync(descriptor) == 0 else { throw failure() }
    }

    /// The length up to and including the last newline.
    private static func wholeLength(_ descriptor: Int32, _ length: off_t) throws -> off_t {
        var end = length
        var buffer = [UInt8](repeating: 0, count: 4096)
        while end > 0 {
            let start = max(0, end - off_t(buffer.count))
            let count = pread(descriptor, &buffer, Int(end - start), start)
            guard count == Int(end - start) else { throw failure() }
            if let last = buffer[..<count].lastIndex(of: newline) { return start + off_t(last) + 1 }
            end = start
        }
        return 0
    }

    private static func failure() -> any Error { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
