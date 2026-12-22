import Foundation

/// A journal in one file, an entry per line. An entry is on disk when `append` returns.
public struct FileJournal: JournalStorage {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func read() throws -> [Data] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            // The only error that means an empty log. Any other could hide an attempt that is still open.
            return []
        }
        // Every whole entry ends in a newline, so whatever follows the last one was cut short.
        return data.split(separator: Self.newline, omittingEmptySubsequences: false).dropLast().map { Data($0) }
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
                try Self.writeAll(descriptor, Self.line(entry))
                try Self.flush(descriptor)
                if whole == 0 { try flushFolder() }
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
                try Self.writeAll(descriptor, Data(entries.map(Self.line).joined()))
                try Self.flush(descriptor)
            }
            guard rename(draft.path, file.path) == 0 else { throw Self.failure() }
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
        // The new log is in place, so this has not failed. At worst, a power cut brings the old one back, whole.
        try? flushFolder()
    }

    private static let newline = UInt8(ascii: "\n")

    /// JSON escapes the line breaks inside an entry. One left in would cut the entry in two.
    private static func line(_ entry: Data) -> Data {
        precondition(!entry.contains(newline))
        return entry + [newline]
    }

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

    /// A new or renamed file is only on disk once its name in the folder is.
    private func flushFolder() throws {
        let folder = open(file.deletingLastPathComponent().path, O_RDONLY)
        guard folder >= 0 else { throw Self.failure() }
        defer { close(folder) }
        try Self.flush(folder)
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
