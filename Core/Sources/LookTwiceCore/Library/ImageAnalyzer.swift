/// Vision, behind a protocol because its aesthetics request fails in the Simulator.
public protocol ImageAnalyzer: Sendable {
    /// Distances between prints of different revisions mean nothing, so a new revision starts over.
    var featurePrintRevision: Int { get }
    func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint
    func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores
}

/// Held in memory while photos are compared, and never stored.
public protocol FeaturePrint: Sendable {
    func distance(to other: any FeaturePrint) throws -> Double
}

public struct ImageScores: Hashable, Sendable {
    /// Higher is better.
    public var aesthetics: Double
    /// Vision marks the photo as utility.
    public var isUtility: Bool
    /// The quality of each face the face-quality request found.
    public var faces: [Double]

    public init(aesthetics: Double, isUtility: Bool = false, faces: [Double] = []) {
        self.aesthetics = aesthetics
        self.isUtility = isUtility
        self.faces = faces
    }
}

/// Why a photo was left out of the similarity pass. Stored with the photo and shown in the report.
public enum AnalysisSkip: String, Codable, Error, Sendable, CaseIterable {
    case noLocalPreview
    /// A screenshot, a burst photo, a RAW photo, or a photo with no capture date.
    case excludedType
    /// A copy this app made, while an item it was made from is in view.
    case copyOfItemInView
    case failed
}

extension AnalysisSkip {
    /// Why there is no picture to compare. A photo that left the library meanwhile, or whose request was cancelled, is
    /// not called unreadable.
    public init(_ error: any Error) {
        if case .failed = error as? ItemFileError { self = .failed } else { self = .noLocalPreview }
    }
}
