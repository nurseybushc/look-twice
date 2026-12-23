import LookTwiceCore

/// How things stand after an event.
public struct Step: Hashable, Sendable {
    /// nil for the first step, which follows the launch.
    public let event: [JSON]?
    /// `ok`, or `refused: ` and why.
    public let outcome: String
    /// Every item in Photos, in view or not.
    public let library: [ItemID]
    /// nil while the app is killed.
    public var app: App?

    public var isRefused: Bool { outcome != "ok" }

    /// What the app has done and what it shows.
    public struct App: Hashable, Sendable {
        /// What was handed to Photos during this event.
        public var sent: [ItemID]?
        public var decisions: [ItemID: Decision] = [:]
        public var locked: [ItemID: [Lock]] = [:]
        public var groups: [Group] = []
        /// The final review that can still be confirmed.
        public var list: [ItemID]?
        /// The items of the request that is open.
        public var unresolved: [ItemID]?
        /// The original of the copy job that has not ended.
        public var job: ItemID?
        public var copies: [ItemID: Copy] = [:]
        /// What came of a request that was closed during this event.
        public var report: Report?
        /// What the user was told during this event.
        public var notices: [Notice] = []
    }

    public struct Decision: Hashable, Sendable {
        public let isGroupDecision: Bool
        public let restsOn: ItemID?
        public let stale: StaleReason?
    }

    public struct Group: Hashable, Sendable {
        public let members: [ItemID]
        public let keeper: ItemID
        public let isChosen, isReviewed, isBurst: Bool
    }

    public struct Copy: Hashable, Sendable {
        /// Those in view.
        public let originals: [ItemID]
        /// nil when there is none, so this copy is the only version left.
        public let standing: CopyStanding?
    }

    public struct Report: Hashable, Sendable {
        public let outcome: AttemptSummary.Outcome
        public let removed, present, notCheckable, missingSupports: Int
    }

    public enum Notice: Hashable, Sendable {
        case attemptSettled, copyMayBeSaved, libraryReplaced
        case keptItemMissing(Int)
    }
}

// MARK: - As the checker reads it

extension Step {
    var json: JSON {
        var step: [String: JSON] = [
            "event": event.map(JSON.array) ?? .null, "outcome": .string(outcome), "library": JSON(library),
        ]
        guard let app else { return .object(step) }
        step["sent"] = app.sent.map { JSON($0) } ?? .null
        step["decisions"] = JSON(app.decisions) {
            .object([
                "scope": .string($0.isGroupDecision ? "group" : "photo"),
                "rests_on": $0.restsOn.map { JSON($0) } ?? .null,
                "stale": $0.stale.map { .string($0.rawValue) } ?? .null,
            ])
        }
        step["locked"] = JSON(app.locked) { .array($0.map { .string($0.rawValue) }) }
        step["groups"] = .array(
            app.groups.map {
                .object([
                    "members": JSON($0.members), "keeper": JSON($0.keeper), "chosen": .bool($0.isChosen),
                    "reviewed": .bool($0.isReviewed), "kind": .string($0.isBurst ? "burst" : "lookAlike"),
                ])
            })
        step["list"] = app.list.map { JSON($0) } ?? .null
        step["unresolved"] = app.unresolved.map { JSON($0) } ?? .null
        step["job"] = app.job.map { JSON($0) } ?? .null
        step["copies"] = JSON(app.copies) {
            .object([
                "originals": JSON($0.originals), "standing": .string($0.standing?.rawValue ?? "onlyVersion"),
            ])
        }
        step["report"] =
            app.report.map {
                .object([
                    "outcome": .string($0.outcome.rawValue), "removed": JSON($0.removed), "present": JSON($0.present),
                    "not_checkable": JSON($0.notCheckable), "missing_supports": JSON($0.missingSupports),
                ])
            } ?? .null
        step["notices"] = .array(
            app.notices.map {
                switch $0 {
                case .attemptSettled: .object(["kind": .string("attemptSettled")])
                case .copyMayBeSaved: .object(["kind": .string("copyMayBeSaved")])
                case .libraryReplaced: .object(["kind": .string("libraryReplaced")])
                case .keptItemMissing(let missing):
                    .object(["kind": .string("keptItemMissing"), "missing": JSON(missing)])
                }
            })
        return .object(step)
    }
}

extension JSON {
    fileprivate init(_ count: Int) { self = .number(Double(count)) }
    fileprivate init(_ item: ItemID) { self = .string(item.rawValue) }
    fileprivate init(_ items: [ItemID]) { self = .array(items.map { JSON($0) }) }
    fileprivate init<Value>(_ values: [ItemID: Value], _ json: (Value) -> JSON) {
        self = .object(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, json($0.value)) }))
    }
}
