import AppIntents

/// What Siri, Spotlight and the Shortcuts app offer without any setting up.
struct LookTwiceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenMonths(),
            phrases: ["Review months in \(.applicationName)", "Open the month review in \(.applicationName)"],
            shortTitle: "Months", systemImageName: "calendar")
        AppShortcut(
            intent: OpenLargestItems(),
            phrases: [
                "Show the largest items in \(.applicationName)", "Open a list of largest items in \(.applicationName)",
            ],
            shortTitle: "Largest items", systemImageName: "square.stack.3d.up")
        AppShortcut(
            intent: OpenDeleteQueue(),
            phrases: ["Show the delete queue in \(.applicationName)", "Open the delete queue in \(.applicationName)"],
            shortTitle: "Delete queue", systemImageName: "tray.full")
        AppShortcut(
            intent: GetCount(), phrases: ["Get a count from \(.applicationName)"], shortTitle: "Counts",
            systemImageName: "number")
    }
}
