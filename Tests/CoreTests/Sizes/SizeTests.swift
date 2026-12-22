import Foundation
import LookTwiceCore
import Testing

/// What is known about an item's size without reading a file.
@Suite struct SizeTests {
    private func item(
        _ media: LibraryItem.Media = .photo, _ traits: LibraryItem.Traits = [], _ width: Int = 4032,
        _ height: Int = 3024, seconds: Double = 0, isRAW: Bool = false, lengths: [Int64?] = [nil]
    ) -> LibraryItem {
        LibraryItem(
            id: "item", media: media, traits: traits, pixelWidth: width, pixelHeight: height, duration: seconds,
            files: lengths.map { LibraryFile(role: .other, name: nil, type: "", isRAW: isRAW, byteCount: $0) })
    }

    @Test func oneFileWithoutALengthMakesTheSizeAnEstimate() {
        #expect(SizeProvider.size(of: item(lengths: [100])) == .known(100))
        #expect(SizeProvider.size(of: item(.photo, .live, lengths: [100, 50, 7])) == .known(157))
        for lengths in [[nil], [100, nil], [nil, 50, 7], []] as [[Int64?]] {
            #expect(SizeProvider.size(of: item(lengths: lengths)).source == .estimate)
        }
    }

    /// iOS never reports a length for some files, and the item takes at least what the others do.
    @Test func anEstimateIsNeverBelowWhatSomeFilesReport() {
        #expect(SizeProvider.size(of: item(lengths: [900_000_000, nil])) == .estimated(900_000_000))
        #expect(SizeProvider.size(of: item(lengths: [1, nil])) == SizeProvider.size(of: item()))
    }

    /// What iOS says in the camera settings about a minute of HEVC video at 30 frames a second, and what Apple's
    /// support page says about a ProRAW photo.
    @Test func estimatesAreCloseToTheFiguresAppleGives() {
        let figures: [(LibraryItem, Double)] = [
            (item(.video, [], 1280, 720, seconds: 60), 40),
            (item(.video, [], 1920, 1080, seconds: 60), 60),
            (item(.video, [], 3840, 2160, seconds: 60), 170),
            (item(isRAW: true), 25),
            (item(.photo, [], 8064, 6048, isRAW: true), 75),
        ]
        for (item, megabytes) in figures {
            let estimate = Double(SizeProvider.size(of: item).bytes) / 1_000_000
            #expect(abs(estimate - megabytes) < megabytes / 5)
        }
    }

    @Test func everyKindIsEstimatedInItsOwnWay() {
        func bytes(_ item: LibraryItem) -> Int64 { SizeProvider.size(of: item).bytes }
        // A Live Photo is a photo and a video, and a RAW file is far larger than the photo made from it.
        #expect(bytes(item(.photo, .live)) > bytes(item()))
        #expect(bytes(item(isRAW: true)) > 5 * bytes(item()))
        // Most of a screen stands still.
        #expect(bytes(item(.video, .screenRecording, seconds: 60)) < bytes(item(.video, seconds: 60)))
        #expect(bytes(item(.photo, .screenshot, 1290, 2796)) > 0)
        #expect(bytes(item(.photo, .screenshot, 1290, 2796)) != bytes(item(.photo, [], 1290, 2796)))
        // Twice as long is twice as large.
        #expect(abs(bytes(item(.video, seconds: 60)) - 2 * bytes(item(.video, seconds: 30))) <= 1)
    }

    /// A damaged video can report anything, and the index asks for the size of every item.
    @Test(arguments: [Double.nan, .infinity, -.infinity, -5, 0, .greatestFiniteMagnitude])
    func noDurationStopsTheIndex(seconds: Double) {
        let size = SizeProvider.size(of: item(.video, seconds: seconds))
        #expect(size.source == .estimate)
        #expect((0...1_000_000_000_000).contains(size.bytes))
    }
}
