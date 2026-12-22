import Foundation

/// Every starting value, named in one place. Changing one is a person's decision, made on the tuning
/// set. A threshold, band width or floor is not here: it lives in the evidence that set it, so
/// while its gate is closed the value does not exist.
public enum StartingValues {
    /// Each photo is compared with at most this many of the photos that follow it.
    public static let neighborLimit = 10
    /// Two photos are compared, and share a run, only when they were taken this close together.
    public static let neighborWindow: TimeInterval = 60
    /// The long edge, in pixels, of the thumbnail Vision sees.
    public static let thumbnailLongEdge = 512
    /// A smaller video has to save at least this share of its original's length.
    public static let minimumVideoSaving = 0.20
    /// How many memory gaps the final review names before it counts the rest.
    public static let memoryGapsShown = 3
    /// How many images Vision works on at once.
    public static let analysisWidth = 2
    /// While photos are being compared, a change in the library waits this many seconds before that starts over.
    public static let pauseBetweenAnalyses = 5.0
    /// What a copy job leaves free on the device, on top of the room it may need itself.
    public static let spareSpace: Int64 = 200_000_000
}

/// How far two readings of one property may differ and still count as the same. The copy
/// contract gives no tolerance, so a person settles these once a device has shown what an export does.
public enum FidelityTolerance {
    public static let duration: TimeInterval = 0.1
    /// Two containers round a frame rate of 29.97 differently.
    public static let frameRate = 0.1
    /// About a metre.
    public static let degrees = 0.000_01
}

/// Fixed by the contracts and by iOS, not tuned.
public enum FixedValues {
    /// How long the app watches the photos a batch rested on.
    public static let watchPeriod: TimeInterval = 30 * 24 * 60 * 60
    /// The size of the 1080p copy.
    public static let hdLongEdge = 1920
    public static let hdShortEdge = 1080
}
