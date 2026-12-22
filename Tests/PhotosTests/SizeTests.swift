import LookTwiceCore
import LookTwicePhotos
import Testing

@testable import LookTwice

extension OnFixtures {
    /// The three ways to a size: what iOS reports, what the app reads, and what a video's own index says.
    @Suite struct Sizes {
        private let photos = PhotoKitFiles()

        /// Photos keeps a file as it was. The check of a still copy, byte for byte, stands on this.
        @Test func aMeasuredSizeIsTheLengthOfTheFilesAndTheirBytesAreTheSame() async throws {
            let files = try Fixtures.files()
            for item in Fixtures.items() {
                let seeded = item.files.compactMap { file in file.name.flatMap { files[$0] } }
                guard seeded.count == item.files.count, !seeded.isEmpty else { continue }
                var length: Int64 = 0
                for file in seeded { length += try await MediaExporter().digest(ofFile: file).length }
                #expect(try await photos.measuredLength(of: item.id) == length, "\(item.fileName ?? "")")
                if let only = seeded.first, seeded.count == 1 {
                    let digest = try await MediaExporter().digest(ofFile: only)
                    #expect(try await photos.digest(of: item.id) == digest, "\(item.fileName ?? "")")
                }
            }
        }

        /// iOS reports a length from version 27 on.
        @Test(arguments: Kind.allCases) func whatIOSReportsIsWhatTheAppReads(of kind: Kind) async throws {
            let item = try kind.find()
            let reported = item.files.compactMap(\.byteCount)
            if reported.isEmpty { try Test.cancel("iOS reports no size here.") }
            #expect(reported.count == item.files.count)
            #expect(try await length(of: item) == reported.reduce(0, +))
        }

        /// The tracks leave out the rest of the file, so their size can only be too small.
        @Test(arguments: [Kind.video, .recording, .slowMotion, .cinematic, .editedVideo])
        func aTrackSizeNeverExceedsTheMeasuredSize(of kind: Kind) async throws {
            let item = try kind.find()
            let whole = try await length(of: item)
            guard let tracks = try await photos.trackLength(of: item.id) else {
                try Test.cancel("This video does not say how long its tracks are.")
            }
            #expect(tracks > 0)
            #expect(tracks <= whole)
            // A copy is held to this number when the whole original cannot be measured.
            if [.video, .recording].contains(kind) {
                #expect(try await MediaExporter().facts(of: item.id).trackLength == tracks)
            }
        }

        /// An item in iCloud shows a preview, and no read of its file brings it down.
        @Test func anItemThatIsNotOnThisDeviceSaysSo() async throws {
            for item in Fixtures.items() {
                do throws(ItemFileError) {
                    _ = try await photos.measuredLength(of: item.id)
                } catch {
                    #expect(error == .notOnDevice, "\(item.fileName ?? "")")
                    if item.media == .video {
                        await #expect(throws: ItemFileError.notOnDevice) {
                            try await MediaExporter().facts(of: item.id)
                        }
                    }
                    #expect(await PhotoKitImages().thumbnail(of: item.id, longEdge: 512) != nil)
                    // Neither of the two has downloaded it.
                    await #expect(throws: ItemFileError.notOnDevice) { try await photos.measuredLength(of: item.id) }
                    return
                }
            }
            try Test.cancel("Every item is on this device.")
        }

        private func length(of item: LibraryItem) async throws -> Int64 {
            do throws(ItemFileError) {
                return try await photos.measuredLength(of: item.id)
            } catch .notOnDevice {
                try Test.cancel("\(item.fileName ?? "") is only in iCloud.")
            }
        }
    }
}
