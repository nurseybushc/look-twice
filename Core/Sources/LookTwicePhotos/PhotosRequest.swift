#if os(iOS)
import AVFoundation
import LookTwiceCore
import Photos
import Synchronization

/// Waits for the answer to one request to Photos, and cancels the request with the task.
///
/// Photos can answer before it has even returned the request's number, and after a cancel it may not
/// answer at all. So the first answer counts, and a cancel is an answer of its own.
final class PhotosRequest<Answer: Sendable>: Sendable {
    private struct State {
        var waiting: CheckedContinuation<Answer, any Error>?
        var number: Int32?
        var hasFailed = false
    }

    private let state = Mutex(State())
    private let cancel: @Sendable (Int32) -> Void

    private init(cancel: @escaping @Sendable (Int32) -> Void) { self.cancel = cancel }

    /// - Parameters:
    ///   - cancel: cancels the request with this number.
    ///   - send: makes the request, passes its answer on, and returns its number.
    static func answer(
        cancel: @escaping @Sendable (Int32) -> Void,
        to send: (_ answer: @escaping @Sendable (Result<Answer, any Error>) -> Void) -> Int32
    ) async throws -> Answer {
        let request = PhotosRequest(cancel: cancel)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { request.start(send, for: $0) }
        } onCancel: {
            request.finish(.failure(CancellationError()))
        }
    }

    private func start(
        _ send: (@escaping @Sendable (Result<Answer, any Error>) -> Void) -> Int32,
        for waiting: CheckedContinuation<Answer, any Error>
    ) {
        let isCancelled = state.withLock { state in
            state.waiting = waiting
            return state.hasFailed
        }
        if isCancelled { return finish(.failure(CancellationError())) }
        let number = send { self.finish($0) }
        let hasFailed = state.withLock { state in
            state.number = number
            return state.hasFailed
        }
        if hasFailed { cancel(number) }
    }

    /// A failure need not come from Photos. When a piece of a file finds no room here, the rest of it is still being
    /// read, or even downloaded, so a request that failed is cancelled.
    private func finish(_ answer: Result<Answer, any Error>) {
        let (waiting, number) = state.withLock { state in
            if case .failure = answer { state.hasFailed = true }
            return (state.waiting.take(), state.hasFailed ? state.number.take() : nil)
        }
        if let number { cancel(number) }
        waiting?.resume(with: answer)
    }
}

extension ItemFileError {
    /// What Photos, AVFoundation or the file system says went wrong. For a file that is only in iCloud Photos asks for
    /// network access when it has none, and reports a network error when the download fails.
    init(_ error: any Error) {
        self =
            switch error {
            case let error as ItemFileError: error
            case PHPhotosError.networkAccessRequired, PHPhotosError.networkError: .notOnDevice
            case PHPhotosError.notEnoughSpace, AVError.diskFull, CocoaError.fileWriteOutOfSpace, POSIXError.ENOSPC:
                .noSpace
            default: .failed(error.localizedDescription)
            }
    }

    /// Why a request for a picture or a video came back with none.
    init(_ info: [AnyHashable: Any]?) {
        let error = (info?[PHImageErrorKey] as? any Error).map { ItemFileError($0) }
        // A download that ran out of space leaves the file in iCloud too.
        if info?[PHImageResultIsInCloudKey] as? Bool == true, error != .noSpace {
            self = .notOnDevice
        } else {
            self = error ?? .unavailable
        }
    }
}
#endif
