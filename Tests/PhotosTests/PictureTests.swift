import AVFoundation
import LookTwiceCore
import LookTwicePhotos
import Testing

@testable import LookTwice

extension OnFixtures {
    /// Pictures for the screens, and what Vision reads from them.
    @Suite struct Pictures {
        private let images = PhotoKitImages()
        private let vision = VisionAnalyzer()

        /// The request for it never uses the network, so whatever comes back was on the device.
        @Test(arguments: Kind.allCases) func aPreviewIsThereWithoutADownload(of kind: Kind) async throws {
            let item = try kind.find()
            let picture = try #require(await images.thumbnail(of: item.id, longEdge: 512))
            let ratio = Double(item.pixelWidth) / Double(item.pixelHeight)
            #expect(abs(Double(picture.width) / Double(picture.height) / ratio - 1) < 0.03)
            // Photos may round, but a much smaller picture is the blurred one for when there is nothing better.
            #expect(max(picture.width, picture.height) >= min(512, max(item.pixelWidth, item.pixelHeight)) * 9 / 10)
        }

        @Test(arguments: [Kind.photo, .screenshot, .panorama, .live, .editedPhoto, .raw])
        func theWholePictureHasEveryPixel(of kind: Kind) async throws {
            let item = try kind.find()
            let picture = try await images.fullImage(of: item.id)
            #expect(picture.width == item.pixelWidth)
            #expect(picture.height == item.pixelHeight)
        }

        @Test func aLivePhotoCanBePlayed() async throws {
            let item = try Kind.live.find()
            let size = try await images.livePhoto(of: item.id).size
            #expect(size == CGSize(width: item.pixelWidth, height: item.pixelHeight))
        }

        @Test(arguments: [Kind.video, .recording, .slowMotion, .cinematic, .editedVideo])
        @MainActor func aVideoCanBePlayed(of kind: Kind) async throws {
            let item = try kind.find()
            let duration = try await images.playerItem(of: item.id).asset.load(.duration).seconds
            #expect(abs(duration - item.duration) < 0.2)
        }

        // MARK: Vision

        @Test func aPhotoIsNearerToItsNeighborThanToAnotherScene() async throws {
            guard let one = Fixtures.item(from: "beach-1"), let next = Fixtures.item(from: "beach-2"),
                let other = Fixtures.item(from: "city-1")
            else { try Test.cancel("This needs fixture-beach-1, fixture-beach-2 and fixture-city-1.") }
            let print = try await orSkip { () async throws(AnalysisSkip) in try await vision.featurePrint(of: one.id) }
            let again = try await vision.featurePrint(of: one.id)
            let near = try print.distance(to: await vision.featurePrint(of: next.id))
            let far = try print.distance(to: await vision.featurePrint(of: other.id))
            #expect(try print.distance(to: print) == 0)
            #expect(try print.distance(to: again) == 0)
            #expect(near < far)
            Attachment.record(
                TestRun.report("Feature prints", ["to its neighbor: \(near)", "to another scene: \(far)"]),
                named: "prints.txt")
        }

        @Test(arguments: [Kind.photo, .live, .portrait, .hdr, .editedPhoto])
        func aPhotoHasScores(kind: Kind) async throws {
            let item = try kind.find()
            let scores = try await orSkip { () async throws(AnalysisSkip) in try await vision.scores(of: item.id) }
            #expect((-1...1).contains(scores.aesthetics))
            #expect(scores.faces.allSatisfy { (0...1).contains($0) })
            Attachment.record(
                TestRun.report(
                    "Scores of a \(kind.rawValue), \(item.fileName ?? "")",
                    ["aesthetics: \(scores.aesthetics)", "utility: \(scores.isUtility)", "faces: \(scores.faces)"]),
                named: "scores.txt")
        }

        /// A simulator can lack what a request of Vision needs. The app then leaves the photo out for a reason it
        /// names, and the test says which. On a device every request has to work.
        private func orSkip<Value>(_ ask: () async throws(AnalysisSkip) -> Value) async throws -> Value {
            do {
                return try await ask()
            } catch {
                #if targetEnvironment(simulator)
                #expect(error == .failed)
                Issue.record("Vision does not run this request here, so the app says: \(error).", severity: .warning)
                try Test.cancel("Vision does not run this request in this simulator.")
                #else
                throw error
                #endif
            }
        }
    }
}
