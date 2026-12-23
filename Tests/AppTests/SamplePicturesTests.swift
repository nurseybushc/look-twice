import LookTwiceCore
import Testing

@testable import LookTwice

/// The pictures of the sample library, as the screens ask for them.
@Suite(.timeLimit(.minutes(5))) struct SamplePicturesTests {
    /// A screen full of rows asks for many at once. Where iOS decodes a HEIC in software, a few of them could take
    /// every thread there is and wait for good.
    @Test func everyPictureComesWhenAllAreAskedForAtOnce() async throws {
        let media = try await SampleLibrary.open().pictures.media
        let items = try SampleManifest.load().items.map(\.id)
        await withTaskGroup { group in
            for item in items { group.addTask { (item, await media.thumbnail(of: item, longEdge: 256)) } }
            for await (item, picture) in group { #expect(picture != nil, "\(item)") }
        }
    }
}
