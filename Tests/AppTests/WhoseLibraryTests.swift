import LookTwiceCore
import Testing

@testable import LookTwice

/// The question every test asks before it adds an item: is this library made of fixtures only?
@Suite struct WhoseLibraryTests {
    private let fixtures: [String?] = ["fixture-beach-1.heic", "fixture-waves.mov"]

    private func objection(
        _ names: [String?], access: PhotosAccess = .full, isMac: Bool = false, isSimulator: Bool = false,
        alsoFixtures: Set<String> = []
    ) -> String? {
        TestRun.objection(
            access: access, isMac: isMac, isSimulator: isSimulator, alsoFixtures: alsoFixtures, names: names)
    }

    @Test func aLibraryOfFixturesMayBeChanged() {
        #expect(objection(fixtures) == nil)
        #expect(objection([]) == nil)
    }

    @Test func aCopyOfAFixtureIsAFixture() {
        #expect(objection(fixtures + ["looktwice-copy--fixture-waves.mov.mov"]) == nil)
        #expect(objection(fixtures + ["looktwice-copy-edited--fixture-waves.mov.mov"]) == nil)
        #expect(objection(fixtures + ["looktwice-copy--IMG_0042.MOV.mov"]) != nil)
    }

    @Test func onePhotoOfSomebodysOwnIsEnoughToRefuse() throws {
        let objection = try #require(objection(fixtures + ["IMG_0042.HEIC"]))
        #expect(objection.contains("IMG_0042.HEIC"))
        #expect(!objection.contains("fixture-"))
    }

    @Test func anItemWithoutANameIsNoFixture() {
        #expect(objection(fixtures + [nil]) != nil)
    }

    @Test func aPhotoThePersonNamedIsAFixture() {
        #expect(objection(fixtures + ["IMG_0042.HEIC"], alsoFixtures: ["IMG_0042.HEIC"]) == nil)
        #expect(objection(fixtures + ["IMG_0043.HEIC"], alsoFixtures: ["IMG_0042.HEIC"]) != nil)
    }

    @Test func onlyASimulatorMayHoldSixPhotosOfItsOwn() {
        let own = (1...6).map { "IMG_000\($0).JPG" as String? }
        #expect(objection(fixtures + own, isSimulator: true) == nil)
        #expect(objection(fixtures + own) != nil)
        #expect(objection(fixtures + own + ["IMG_0007.JPG"], isSimulator: true) != nil)
    }

    @Test func aMacIsRefusedWhateverItHolds() {
        #expect(objection(fixtures, isMac: true) != nil)
        #expect(objection([], isMac: true, isSimulator: true) != nil)
    }

    @Test(arguments: [PhotosAccess.notAsked, .declined, .restricted, .limited])
    func withoutFullAccessNothingIsKnownAndNothingIsAsked(access: PhotosAccess) {
        // Reading names would make iOS show its prompt.
        var hasRead = false
        func names() -> [String?] {
            hasRead = true
            return fixtures
        }
        #expect(TestRun.objection(access: access, isMac: false, isSimulator: true, names: names()) != nil)
        #expect(!hasRead)
    }

    @Test func aWholeLibraryIsNotReadToRefuseIt() {
        var read = 0
        let names = (0..<100_000).lazy.map { index -> String? in
            read += 1
            return "IMG_\(index).HEIC"
        }
        #expect(TestRun.objection(access: .full, isMac: false, isSimulator: false, names: names) != nil)
        #expect(read < 100)
    }
}
