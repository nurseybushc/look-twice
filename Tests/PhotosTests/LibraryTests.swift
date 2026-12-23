import Foundation
import LookTwiceCore
import LookTwicePhotos
import Testing

@testable import LookTwice

/// What only a real Photos library can show. CI runs these on a simulator with a seeded library, and a person on
/// a test device whose library holds nothing but fixture photos. One test at a time, because some of them add items that
/// another would count.
@Suite(.serialized, .enabled("The library is not one of fixtures.") { Fixtures.objection == nil })
struct OnFixtures {
    /// Each test takes whatever kinds of items are there. This one says which are not.
    @Test func whatIsHere() {
        let here = Kind.allCases.filter { !$0.all().isEmpty }
        let missing = Set(Kind.allCases).subtracting(here).map(\.rawValue).sorted().joined(separator: ", ")
        let lines = here.map { "\($0.rawValue): \($0.all().compactMap(\.fileName).sorted().joined(separator: ", "))" }
        report("Kinds of items", lines + ["missing: \(missing)"], as: "kinds")
        if !missing.isEmpty { Issue.record("Not tested, because there is none here: \(missing).", severity: .warning) }
    }
}
