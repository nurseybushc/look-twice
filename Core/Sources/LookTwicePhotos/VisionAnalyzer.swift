#if os(iOS)
import LookTwiceCore
import Photos
import Vision

/// Vision, on a small picture that is already on this device. Each request is pinned to one revision, so
/// an update of iOS cannot change what a stored result means.
public struct VisionAnalyzer: ImageAnalyzer {
    public init() {}

    /// The revision `featurePrint` is pinned to.
    public var featurePrintRevision: Int { 2 }

    public func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        let picture = try await picture(of: item)
        do {
            return VisionPrint(try await GenerateImageFeaturePrintRequest(.revision2).perform(on: picture))
        } catch {
            throw .failed
        }
    }

    public func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores {
        let picture = try await picture(of: item)
        do {
            let (scores, faces) = try await ImageRequestHandler(picture).perform(
                CalculateImageAestheticsScoresRequest(.revision1), DetectFaceCaptureQualityRequest(.revision3))
            return ImageScores(
                aesthetics: Double(scores.overallScore), isUtility: scores.isUtility,
                faces: faces.compactMap(\.captureQuality).map { Double($0.score) })
        } catch {
            throw .failed
        }
    }

    /// A blurred stand-in would get a different print, so only a sharp picture will do.
    private func picture(of item: ItemID) async throws(AnalysisSkip) -> CGImage {
        guard let asset = PHAsset.inView(item) else { throw .noLocalPreview }
        let size = CGSize(width: StartingValues.thumbnailLongEdge, height: StartingValues.thumbnailLongEdge)
        do {
            return try await asset.picture(size, .highQualityFormat, exactly: true)
        } catch {
            throw AnalysisSkip(error)
        }
    }
}

/// Every print here is of the pinned revision, so any two can be compared.
private struct VisionPrint: FeaturePrint {
    private let observation: FeaturePrintObservation

    init(_ observation: FeaturePrintObservation) { self.observation = observation }

    func distance(to other: any FeaturePrint) throws -> Double {
        guard let other = other as? VisionPrint else { throw AnalysisSkip.failed }
        return try observation.distance(to: other.observation)
    }
}
#endif
