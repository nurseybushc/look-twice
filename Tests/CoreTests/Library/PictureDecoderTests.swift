import Foundation
import ImageIO
import LookTwiceCore
import Testing
import UniformTypeIdentifiers

/// Pictures as the screens show them.
@Suite struct PictureDecoderTests {
    /// Left to itself, ImageIO makes a JPEG or a PNG no larger than 10,000 pixels, and a wide panorama is larger.
    @Test(arguments: [UTType.jpeg, .png], [300, 12_000])
    func aPictureKeepsItsSize(type: UTType, width: Int) async throws {
        let drawing = try #require(
            CGContext(
                data: nil, width: width, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let file = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(file, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try #require(drawing.makeImage()), nil)
        #expect(CGImageDestinationFinalize(writer))

        let picture = try await PictureDecoder.shared.picture(in: file as Data)
        #expect(picture.width == width)
        #expect(picture.height == 40)
    }
}
