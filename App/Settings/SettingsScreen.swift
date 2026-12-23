import LookTwiceCore
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session

    var body: some View {
        List {
            Section("Photos access") {
                Banner(
                    title: model.access.name, line: model.access.line(offersCopies: model.ownGates.copyJobs),
                    symbol: model.access.symbol
                ) { AccessButtons() }
            }
            if !session.engine.gates.offeredLevels.isEmpty { LevelSection() }
            // Always about the user's own library, also while the sample photos are on screen.
            if let library = model.library, library.status.access.reach > 0 {
                Section {
                    SharedLibraryQuestion(
                        answer: Binding { library.status.app.sharesLibrary } set: { answer in
                            Task { await library.engine.setSharesLibrary(answer) }
                        }
                    )
                    // What the final review says depends on it, so no stray key changes it.
                    .environment(\.takesKeys, false)
                }
            }
            if model.access.reach > 0 {
                Section {
                    if session.isSample {
                        LeaveTourButton()
                    } else {
                        Button("Look at the sample photos") { Task { await model.tour(true) } }
                    }
                } header: {
                    Text("Sample photos")
                } footer: {
                    Text("Every screen works with them, and nothing you do there touches your own photos.")
                }
            }
            LeftOutSection(gates: model.ownGates)
            Section("About") {
                Link("Privacy policy", destination: ProjectLinks.privacyPolicy)
                Link("Source code", destination: ProjectLinks.source)
                LabeledContent("Version", value: "\(fact("CFBundleShortVersionString")) (\(fact("CFBundleVersion")))")
            }
        }
        .readableRows()
        .title(of: .settings)
    }

    private func fact(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "–" }
}

private struct LevelSection: View {
    @Environment(Session.self) private var session
    @State private var level: GroupingLevel?

    var body: some View {
        let offered = session.engine.gates.offeredLevels
        Section {
            ForEach(offered, id: \.self) { choice in
                Choice(title: choice.name, line: choice.line, isChosen: level == choice) {
                    Task {
                        await session.engine.setLevel(choice)
                        level = await session.engine.groupingLevel
                    }
                }
            }
        } header: {
            Text("Look-alike groups")
        } footer: {
            if offered.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Changing the level takes everything out of the delete queue that you put there with Queue the others in a group of look-alikes.")
                    if session.isSample { Text("This changes the sample photos only.") }
                }
            }
        }
        // The stored level can be one this version no longer offers, so the engine says which one is in use.
        .task(id: session.status.app.level) { level = await session.engine.groupingLevel }
    }
}

private struct LeftOutSection: View {
    let gates: Gates

    var body: some View {
        let lines = gates.leftOut
        if !lines.isEmpty {
            Section("Left out of this version") {
                ForEach(lines.indices, id: \.self) { Text(lines[$0]) }
            }
        }
    }
}
