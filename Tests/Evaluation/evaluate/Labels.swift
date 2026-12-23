import Foundation

/// What a person says about one photo of a set.
struct Label: Equatable {
    /// Where the table says it.
    let line: Int
    let file: String
    /// The occasion it was taken on. No session is in both sets.
    let session: String
    let scene: String
    /// The look-alikes it belongs to. nil for a photo that looks like no other.
    let lookAlikes: String?
    /// Of its look-alikes, the one a person would keep.
    let isKeeper: Bool
    /// nil when nobody has counted them.
    let faces: Int?
    let isUtility: Bool
}

/// Something in a table of labels that a person has to put right.
struct Mistake: Equatable {
    let line: Int
    let text: String
}

/// The labels a table holds, and what is wrong with it.
struct LabelTable {
    private(set) var labels: [Label] = []
    private(set) var mistakes: [Mistake] = []

    init(_ text: String) {
        let table = CSVTable(text)
        for column in ["file", "session", "scene", "look-alikes", "keeper", "faces", "utility"]
        where !table.columns.contains(column) {
            report(1, "there is no column called \(column)")
        }
        guard mistakes.isEmpty else { return }
        if table.rows.isEmpty { report(1, "there is no photo in this table") }

        for (line, cells) in table.rows {
            func text(_ column: String) -> String { cells[column] ?? "" }
            func isMarked(_ column: String) -> Bool {
                let mark = text(column).lowercased()
                if !["", "yes", "no", "true", "false"].contains(mark) {
                    report(line, "\(column) is yes or empty, and not \(mark)")
                }
                return mark == "yes" || mark == "true"
            }
            for column in ["file", "session", "scene"] where text(column).isEmpty {
                report(line, "\(column) is empty")
            }
            let faces = Int(text("faces"))
            if !text("faces").isEmpty, faces ?? -1 < 0 {
                report(line, "faces is a number or empty, and not \(text("faces"))")
            }
            labels.append(
                Label(
                    line: line, file: text("file"), session: text("session"), scene: text("scene"),
                    lookAlikes: text("look-alikes").isEmpty ? nil : text("look-alikes"),
                    isKeeper: isMarked("keeper"), faces: faces, isUtility: isMarked("utility")))
        }
        findContradictions()
        mistakes.sort { $0.line < $1.line }
    }

    /// Labels that cannot all be true.
    private mutating func findContradictions() {
        for (file, labels) in Dictionary(grouping: labels, by: \.file) {
            for label in labels.dropFirst() { report(label.line, "\(file) is on line \(labels[0].line) already") }
        }
        for label in labels where label.isKeeper && label.lookAlikes == nil {
            report(label.line, "a keeper belongs to look-alikes, and this photo to none")
        }
        for (name, labels) in Dictionary(grouping: labels, by: \.lookAlikes) {
            guard let name else { continue }
            let first = labels[0]
            if labels.count == 1 { report(first.line, "no other photo belongs to the look-alikes \(name)") }
            for (what, value) in [("sessions", \Label.session), ("scenes", \.scene)] {
                for label in labels where label[keyPath: value] != first[keyPath: value] {
                    let both = "\(first[keyPath: value]) on line \(first.line), \(label[keyPath: value]) here"
                    report(label.line, "the look-alikes \(name) span two \(what): \(both)")
                }
            }
            let keepers = labels.filter(\.isKeeper)
            for label in keepers.dropFirst() {
                report(label.line, "the look-alikes \(name) have a keeper on line \(keepers[0].line)")
            }
        }
    }

    private mutating func report(_ line: Int, _ text: String) { mistakes.append(Mistake(line: line, text: text)) }
}

extension [Label] {
    /// What does not fit the measurement these labels are for.
    func mistakes(against measured: MeasuredSet) -> [Mistake] {
        let photos = Dictionary(measured.photos.map { ($0.file, $0) }) { first, _ in first }
        let labeled = Set(map(\.file))
        let unlabeled = measured.photos.filter { !labeled.contains($0.file) }
        return compactMap { label in
            guard let photo = photos[label.file] else {
                return Mistake(line: label.line, text: "\(label.file) was not measured")
            }
            // A burst is one group whatever the level, so its photos say nothing about any of them.
            guard photo.burst != nil, label.lookAlikes != nil else { return nil }
            return Mistake(line: label.line, text: "\(label.file) is part of a burst, so its look-alikes stay empty")
        } + unlabeled.map { Mistake(line: 1, text: "\($0.file) was measured and is not in this table") }
    }

    /// The first line of each session that the tuning set has too.
    func mistakes(against tuning: [Label]) -> [Mistake] {
        let known = Set(tuning.map(\.session))
        return Dictionary(grouping: self, by: \.session).filter { known.contains($0.key) }
            .map { Mistake(line: $0.value[0].line, text: "the session \($0.key) is in the tuning set too") }
            .sorted { $0.line < $1.line }
    }
}
