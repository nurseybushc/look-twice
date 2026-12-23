import DriverKit
import Foundation
import Synchronization

// Reads one script per line and writes one trace per line, in the same order. README.md describes both.

/// Writes each answer once all the ones before it are out.
final class Output: Sendable {
    private let state = Mutex((next: 0, waiting: [Int: String]()))

    func write(_ answer: String, at place: Int) {
        state.withLock {
            $0.waiting[place] = answer
            while let answer = $0.waiting.removeValue(forKey: $0.next) {
                print(answer)
                $0.next += 1
            }
            // Whoever sent the line may be waiting for its answer before sending another.
            fflush(stdout)
        }
    }
}

let output = Output()
/// So many scripts are played or wait their turn at once.
let places = ProcessInfo.processInfo.activeProcessorCount * 2
let free = DispatchSemaphore(value: places)
var number = 0
while let line = readLine() {
    free.wait()
    Task.detached { [number] in
        output.write(await answer(to: line), at: number)
        free.signal()
    }
    number += 1
}
for _ in 0..<places { free.wait() }
