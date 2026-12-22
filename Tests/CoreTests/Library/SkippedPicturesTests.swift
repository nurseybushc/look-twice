import LookTwiceCore
import Testing

/// The report counts the photos that were not compared, by the reason.
@Suite struct SkippedPicturesTests {
    /// Only a picture that nobody can read counts as one that could not be read. A photo that is in iCloud, has just
    /// left the library or belongs to a pass that was cancelled may be fine.
    @Test func onlyAPictureNobodyCanReadIsCalledUnreadable() {
        #expect(AnalysisSkip(ItemFileError.failed("The file is damaged.")) == .failed)
        for error in [ItemFileError.notOnDevice, .unavailable] { #expect(AnalysisSkip(error) == .noLocalPreview) }
        #expect(AnalysisSkip(CancellationError()) == .noLocalPreview)
    }
}
