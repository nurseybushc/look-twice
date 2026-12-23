import LookTwiceCore
import SwiftUI

nonisolated extension AssetRow {
    /// What kind of item it is, in the most telling word.
    var typeName: LocalizedStringResource {
        if traits.contains(.screenRecording) { return "Screen recording" }
        if media == .video { return "Video" }
        if traits.contains(.screenshot) { return "Screenshot" }
        if traits.contains(.live) { return "Live Photo" }
        if burst != nil { return "Burst photo" }
        if state.isRAW { return "RAW photo" }
        if traits.contains(.panorama) { return "Panorama" }
        return "Photo"
    }

    var dateText: String {
        capturedAt?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "No date")
    }

    /// For a row or a tile, where the time would only crowd out the size.
    var dayText: String {
        capturedAt?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "No date")
    }

    /// What VoiceOver says for the item wherever it appears: its type and its date.
    var spokenName: String { "\(String(localized: typeName)), \(dateText)" }

    var durationText: String {
        Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    var spokenDuration: String {
        Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    /// Its width and height.
    var pixels: String {
        [pixelWidth, pixelHeight].map { $0.formatted(.number.grouping(.never)) }.joined(separator: " × ")
    }
    var spokenPixels: LocalizedStringResource { "\(pixelWidth) by \(pixelHeight) pixels" }
}

nonisolated extension ItemSize {
    /// The number. An estimate is rounded and says so.
    var text: LocalizedStringResource {
        isEstimate ? "About \(Self.format(rounded(bytes)))" : "\(Self.format(bytes))"
    }

    /// The number and where it comes from, for VoiceOver.
    var spoken: String { "\(String(localized: text)), \(String(localized: mark))" }

    /// Where the number comes from.
    var mark: LocalizedStringResource {
        switch source {
        case .exact: "Exact"
        case .measured: "Measured"
        case .tracks, .estimate: "Estimated"
        }
    }

    static func format(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    /// Two digits, because an estimate knows no more.
    private func rounded(_ bytes: Int64) -> Int64 {
        var unit: Int64 = 1
        while bytes / unit >= 100 { unit *= 10 }
        return (bytes + unit / 2) / unit * unit
    }
}
