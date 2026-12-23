import Foundation

extension Gates {
    /// The gates that were open when this app was built, on the iOS version it runs on.
    ///
    /// The build works them out from the files under `Gates/`. Nothing else opens a gate for the user's own library:
    /// no setting, no launch argument and no debug build. A file that is missing, damaged or in a form this code does
    /// not know leaves every gate closed.
    ///
    /// Copy jobs have to be tested before a person can open their gate. For that a debug build has `TestRun`, which
    /// works only on a library of fixtures.
    /// - Parameters:
    ///   - file: `Gates.json` in the app's bundle.
    ///   - iOS: the major version. RAW and burst queueing open only on a version that was tested.
    public init(
        builtIn file: URL?, iOS: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) {
        self.init()
        guard let file, let data = try? Data(contentsOf: file),
            let values = try? JSONDecoder().decode(GateValues.self, from: data), let levels = values.knownLevels
        else { return }
        realDeletes = values.realDeletes
        self.levels = levels
        faceBandWidth = values.faceBandWidth
        onlyHere = values.onlyHere
        utilityList = values.utilityList
        rawQueueing = values.rawQueueing.contains(iOS)
        burstQueueing = values.burstQueueing.contains(iOS)
        copyJobs = values.copyJobs
    }
}

/// What `Gates/gates.py values` prints. The two change together, and the format number with them.
private struct GateValues: Decodable {
    var format: Int
    var realDeletes: Bool
    /// The threshold of each open level.
    var levels: [String: Double]
    /// null while the face band is closed.
    var faceBandWidth: Double?
    var onlyHere: Bool
    var utilityList: Bool
    /// The iOS versions whose gate is open.
    var rawQueueing: [Int]
    var burstQueueing: [Int]
    var copyJobs: Bool

    /// nil when this is not a file the build could have written.
    var knownLevels: [GroupingLevel: Double]? {
        guard format == 1, faceBandWidth ?? 1 > 0 else { return nil }
        var known: [GroupingLevel: Double] = [:]
        for (name, threshold) in levels {
            guard let level = GroupingLevel(rawValue: name), threshold > 0 else { return nil }
            known[level] = threshold
        }
        return known
    }
}
