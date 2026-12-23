import DriverKit
import Foundation
import LookTwiceCore
import Testing

/// Both contracts on random sequences of events, judged after every step.
@Suite struct RandomSequences {
    @Test func everyRuleHolds() async throws {
        let batch = try await judged(0..<10_000)
        // The sequences are worth nothing if little happens in them.
        #expect(batch.sequences == 10_000 && batch.sending * 3 > batch.sequences)
        for event in Self.events { #expect(batch.events[event, default: 0] > 300, "\(event) is rare") }
        for reason in Self.refusals { #expect(batch.refusals[reason, default: 0] > 5, "\(reason) is rare") }
    }

    /// The same sequences find nothing new, so each run of the CI plays others too. A seed always gives the same
    /// sequence, and a fault it finds goes into the fixed cases.
    @Test func everyRuleHoldsInNewSequences() async throws {
        let run = ProcessInfo.processInfo.environment["GITHUB_RUN_NUMBER"].flatMap { Int($0) } ?? 0
        let batch = try await judged((run + 1) * 10_000..<(run + 2) * 10_000)
        #expect(batch.sequences == 10_000)
    }

    private func judged(_ seeds: Range<Int>) async throws -> Batch {
        let batch = try await Batch.play(seeds)
        print(batch)
        for (fault, found) in batch.faults.sorted(by: { $0.key < $1.key }) {
            let sequence = await found.play.shrunk(to: fault).script
            Issue.record("\(fault.rawValue), \(found.count) times, first with seed \(found.seed)\n\(sequence)")
        }
        return batch
    }

    private static let events = """
        delete queue_others keep make_keeper keep_all unreview queue_original freeze close_review confirm prompt level \
        copy copy_begin copy_end copy_killed copy_unjournaled copy_lossy check_again shares edit revert favorite \
        unfavorite pick unpick set_date touch rewrite remove hide unhide add select deselect access replace_ids \
        lose_history deliver kill launch foreground wait
        """.split(separator: " ").map(String.init)

    /// Those that a script can bring about.
    private static let refusals = [
        // A decision
        "unavailable", "locked", "needsOverride", "keeperQueued", "notAReplacement, notChecked",
        "notAReplacement, failed", "notAReplacement, awaitingDigest", "notAReplacement, changed",
        "notAReplacement, fromEarlierVersion",
        // The final review, and Confirm
        "nothingToSend", "mixesRAW", "rawGoesLast", "noOpenReview", "attemptUnresolved", "changed, photoUnavailable",
        "changed, photoChanged", "changed, keeperGone", "changed, copyNotIntact", "changed, groupEmptied",
        // A copy job, and Check again
        "switchedOff", "needsFullAccess", "anotherJobRuns", "notOffered", "alreadyChecked", "noOriginal", "ambiguous",
        "madeFromEdited", "originalEdited",
    ]

    /// Each rule switched off, with what the judge then has to see. Some faults take two, because where one rule fails
    /// another still stands in the way.
    private static let switches: [(off: Set<ContractRule>, faults: Set<Fault>)] = [
        ([.confirmedSnapshotOnly], [.sentUnconfirmed]),
        ([.recheckBeforeSending], [.sentGone, .sentChanged, .sentEdited]),
        ([.snapshotUsedOnce], [.sentTwice]),
        (
            [.keeperStays],
            [.keeperGone, .keeperQueued, .keeperEdited, .groupEmptied, .nobodyHeldBack, .keeperSent, .keeperQueuedToo]
        ),
        ([.locksAndProtections], [.queuedLocked, .queuedProtected, .sentLocked, .sentProtected]),
        ([.oneAttemptAtATime], [.sentWhileOpen]),
        ([.copyIntactAndPairsApart], [.copyGone, .copyNotIntact]),
        ([.copyOnlyAdds], [.jobQueued]),
        ([.journaledBeforeSaved], [.savedUnjournaled]),
        ([.savedCopiesStay], [.jobQueuedItsCopy]),
        ([.replacementPassedBothChecks], [.offeredUnfit, .offeredChanged]),
        ([.pairNeverBothQueued], [.pairQueued, .pairGrouped, .otherHalfUnlocked]),
        ([.oneJobWithFullAccess], [.jobBelowFullAccess, .twoJobs]),
        ([.copyNamesItsOriginal], [.unnamed, .pairUnknown]),
        ([.keeperStays, .pairNeverBothQueued], [.keeperIsCopy]),
        ([.copyIntactAndPairsApart, .pairNeverBothQueued], [.copyQueued, .pairSent]),
    ]

    /// Faults that show when another rule is switched off, or that break no single rule.
    private static let seenThroughOthers: [(off: Set<ContractRule>, faults: Set<Fault>)] = [
        ([.keeperStays], [.lossUnsaid]),
        ([.copyOnlyAdds], [.sentUndecided, .nobodyDecided]),
        ([.oneJobWithFullAccess], [.jobChangedLibrary]),
        ([.copyNamesItsOriginal], [.savedUnknown]),
    ]

    /// Faults that no switch brings about, so nothing here shows that the judge would see them.
    private static let withoutSwitch: Set<Fault> = [
        .sentProtectedAgain, .openUnlocked, .closedEarly, .tieLost, .falseReport, .libraryChanged,
    ]

    @Test(arguments: switches + seenThroughOthers)
    func aRuleSwitchedOffIsMissed(off: Set<ContractRule>, faults: Set<Fault>) async throws {
        var unseen = faults, played = 0
        while !unseen.isEmpty, played < 10_000 {
            unseen.subtract(try await Batch.play(played..<played + 500, off: off).faults.keys)
            played += 500
        }
        #expect(unseen.isEmpty, "after \(played) sequences")
    }

    @Test func everyRuleHasASwitch() {
        #expect(Set(Self.switches.flatMap(\.off)) == Set(ContractRule.allCases))
        for (off, faults) in Self.switches { #expect(faults.allSatisfy { $0.rule.map(off.contains) == true }) }
        let seen = (Self.switches + Self.seenThroughOthers).flatMap(\.faults)
        #expect(Set(seen).union(Self.withoutSwitch) == Set(Fault.allCases))
    }
}
