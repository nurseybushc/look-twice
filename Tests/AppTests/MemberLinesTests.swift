import CoreGraphics
import LookTwiceCore
import Testing

@testable import LookTwice

/// What is said about a photo in its group.
@Suite(.timeLimit(.minutes(5))) struct MemberLinesTests {
    /// A keeper can be a small version of the photo beside it, and the two look the same on a screen.
    @Test func theSizeInPixelsIsSaidWhereItDiffers() async throws {
        let album = try await Album(
            ["a", "b"], ["c", "d"], ["e", "f"],
            pixels: ["d": CGSize(width: 1000, height: 750), "f": CGSize(width: 3000, height: 4000)])
        func pixels(_ item: ItemID) throws -> String? {
            let group = try #require(album.groups.first { $0.members.contains(item) })
            let row = try #require(album.session.index.rows[item])
            return MemberLine.all(for: row, in: group, album.session).first { $0.id == .pixels }
                .map { String(localized: $0.text) }
        }
        #expect(try pixels("a") == nil)
        #expect(try pixels("c") == "4000 × 3000")
        #expect(try pixels("d") == "1000 × 750")
        // A photo that is turned has as many.
        #expect(try pixels("f") == nil)
    }

    /// Everywhere else in the app, marked means marked for deletion.
    @Test func aFavoriteIsNotCalledMarked() {
        let reason = PhotoGroup.Reason.field(.marked)
        for line in [reason.keeperLine, reason.otherLine] { #expect(!String(localized: line).contains("marked")) }
    }
}
