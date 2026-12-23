import LookTwiceCore

/// What a set says about one gate.
struct Verdict: CustomStringConvertible {
    let gate: String
    /// What came out, in words for the gate's file.
    let result: String
    /// Why the test did not pass.
    var faults: [String] = []
    /// What the set is short of. Until it has that, the result says nothing and is not shown.
    var gaps: [String] = []

    var passes: Bool { faults.isEmpty && gaps.isEmpty }

    var description: String {
        if !gaps.isEmpty { return "\(gate) cannot be judged: \(gaps.joined(separator: ", ")).\n" }
        let outcome = faults.isEmpty ? "passes" : "does not pass: \(faults.joined(separator: ", "))"
        return "\(gate) \(outcome).\n    \"result\": \"\(result)\",\n"
    }
}

extension PhotoSet {
    /// Judges each of these levels by itself.
    func levelVerdicts(_ settings: Settings) async throws -> [Verdict] {
        var verdicts: [Verdict] = []
        for level in GroupingLevel.allCases {
            guard let threshold = settings.levels[level] else { continue }
            let groups = try await groups(under: threshold, faceBandWidth: settings.faceBandWidth)
            let tally = tally(groups.map(\.members))
            let analyzed = Share(part: measured.photos.filter { $0.skip == nil }.count, whole: measured.photos.count)
            var result = """
                \(tally.correct) groups are correct, so \(tally.correct.claim). \(tally.mixed.count) mix scenes. \
                \(tally.surfaced) removable photos are surfaced (\(percent(tally.surfaced.value))), \(tally.pairs) \
                pairs of look-alikes share a group, and \(analyzed) photos were analyzed. The keeper is a person's \
                choice in \(agreement(groups)) groups
                """
            if settings.faceBandWidth != nil {
                result += ", and in \(agreement(try await self.groups(under: threshold))) without the face band"
            }
            var verdict = Verdict(gate: "level-\(level.rawValue)", result: result + "." + list(ofWrong: tally.wrong))

            let fewest = Share.fewest(toReach: PassMark.precision)
            if tally.correct.whole < fewest {
                verdict.gaps.append(
                    "it has \(tally.correct.whole) groups, and no claim can rest on fewer than \(fewest)")
            } else if tally.correct.lowerBound < PassMark.precision {
                verdict.faults.append("too many of its groups are wrong")
            }
            if level == .standard {
                if tally.surfaced.whole < PassMark.offered {
                    verdict.gaps.append(
                        "the set offers \(tally.surfaced.whole) photos to remove, and it takes \(PassMark.offered)")
                } else if tally.surfaced.value < settings.usefulnessFloor ?? .infinity {
                    verdict.faults.append("it surfaces less than its usefulness floor")
                }
            }
            if !tally.mixed.isEmpty {
                // One is enough, and no larger set would change that.
                verdict.gaps = []
                verdict.faults.append("a group mixes scenes")
            }
            verdicts.append(verdict)
        }
        return verdicts
    }

    /// Judges what does not belong to one level, on the groups of all of them.
    func otherVerdicts(_ settings: Settings) async throws -> [Verdict] {
        let banded = try await shown(settings, faceBandWidth: settings.faceBandWidth)
        let plain = try await shown(settings, faceBandWidth: nil)
        return (settings.faceBandWidth == nil ? [] : [faceBand(banded, plain)]) + [onlyHere(banded), utilityList()]
    }

    /// The groups a user could meet. One that is the same at two levels counts once.
    private func shown(_ settings: Settings, faceBandWidth: Double?) async throws -> [PhotoGroup.ID: PhotoGroup] {
        var shown: [PhotoGroup.ID: PhotoGroup] = [:]
        for threshold in settings.levels.values {
            for group in try await groups(under: threshold, faceBandWidth: faceBandWidth) { shown[group.id] = group }
        }
        return shown
    }

    /// The band may not make the keeper worse, and it has no say where one face may have gone undetected.
    func faceBand(_ banded: [PhotoGroup.ID: PhotoGroup], _ plain: [PhotoGroup.ID: PhotoGroup]) -> Verdict {
        func counts(_ group: PhotoGroup) -> Set<Int> { Set(group.members.map { rows[$0]!.faceCount ?? 0 }) }
        let people = banded.values.filter { counts($0) != [0] }
        let uneven = people.filter { counts($0).count > 1 }
        let ignoring = uneven.filter { $0.ranking == plain[$0.id]?.ranking && $0.lostOn == plain[$0.id]?.lostOn }
        let with = agreement(people)
        let without = agreement(people.compactMap { plain[$0.id] })
        var verdict = Verdict(
            gate: "face-band",
            result: """
                In groups with people the keeper is a person's choice in \(with) with the band and in \(without) \
                without it. The band is ignored in \(Share(part: ignoring.count, whole: uneven.count)) groups whose \
                face counts differ.
                """)
        if agreement(people.filter { counts($0).count == 1 }).whole == 0 {
            verdict.gaps.append("no group has the same faces in every photo and a keeper a person chose")
        }
        if uneven.isEmpty { verdict.gaps.append("no group has photos with different numbers of faces") }
        if with.part < without.part {
            verdict.faults.append("the keeper is a person's choice less often with the band")
        }
        if ignoring.count < uneven.count {
            verdict.faults.append("the band counted where the face counts differ")
        }
        return verdict
    }

    /// Every line says that a photo shows more faces than its keeper. A person has counted both.
    private func onlyHere(_ shown: [PhotoGroup.ID: PhotoGroup]) -> Verdict {
        var gates = Gates()
        gates.onlyHere = true
        // Each is a photo and its keeper. Two groups can hold the same two.
        let lines = Set(
            shown.values.flatMap { group in
                group.members.filter { OnlyHere($0, in: group, rows: rows, gates: gates) != nil }
                    .map { [$0, group.keeper] }
            })
        let wrong = lines.filter { labels[$0[0]]?.faces ?? 0 <= labels[$0[1]]?.faces ?? 0 }
        let right = Share(part: lines.count - wrong.count, whole: lines.count)
        var verdict = Verdict(
            gate: "only-here",
            result: "\(right) lines are right (\(percent(right.value)))." + list(ofWrong: Array(wrong)))
        let uncounted = Set(lines.joined()).filter { labels[$0]?.faces == nil }
        if right.whole < PassMark.onlyHereLines {
            verdict.gaps.append("it shows \(right.whole) lines, and it takes \(PassMark.onlyHereLines)")
        }
        if !uncounted.isEmpty {
            verdict.gaps.append("nobody has counted the faces in \(files(uncounted.map { [$0] }))")
        }
        if right.value < PassMark.onlyHere { verdict.faults.append("too many of its lines are wrong") }
        return verdict
    }

    private func utilityList() -> Verdict {
        let flagged = measured.photos.filter { $0.isUtility == true }.map(\.id)
        let wrong = flagged.filter { labels[$0]?.isUtility != true }
        let right = Share(part: flagged.count - wrong.count, whole: flagged.count)
        var verdict = Verdict(
            gate: "utility-list",
            result: "\(right) photos with the flag are utility images, so \(right.claim)."
                + list(ofWrong: wrong.map { [$0] }))
        let fewest = Share.fewest(toReach: PassMark.utility)
        if right.whole < fewest {
            verdict.gaps.append("\(right.whole) photos carry the flag, and no claim can rest on fewer than \(fewest)")
        } else if right.lowerBound < PassMark.utility {
            verdict.faults.append("too many of the photos it flags are none")
        }
        return verdict
    }
}

/// What a person has to look at, to see whether the app is wrong or a label.
private func list(ofWrong groups: [[ItemID]]) -> String { groups.isEmpty ? "" : " Wrong: \(files(groups))." }

private func files(_ groups: [[ItemID]]) -> String {
    groups.map { $0.map(\.rawValue).joined(separator: " + ") }.sorted().joined(separator: ", ")
}
