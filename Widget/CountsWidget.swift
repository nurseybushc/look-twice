import LookTwiceCore
import SwiftUI
import WidgetKit

/// What there is to do in Look Twice, in three numbers. The widget never shows a photo, and a tap only opens a screen.
@main
struct CountsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Counts", provider: CountsProvider()) { entry in
            CountsView(counts: entry.counts).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Counts")
        .description(
            "Items in the delete queue, months left to review and photos left out, as of the last time Look Twice was open.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CountsEntry: TimelineEntry {
    let date = Date.now
    /// nil when the app has shared nothing.
    let counts: SharedCounts?

    /// Stands in where nobody’s numbers are asked for.
    static var example: CountsEntry {
        var counts = SharedCounts()
        (counts.queued, counts.monthsLeft, counts.skipped) = (12, 8, 40)
        return CountsEntry(counts: counts)
    }
}

struct CountsProvider: TimelineProvider {
    private var shared: CountsEntry { CountsEntry(counts: CountsContainer(of: .main)?.counts) }

    func placeholder(in context: Context) -> CountsEntry { .example }

    /// The gallery shows what the widget looks like, also before the app was ever open.
    func getSnapshot(in context: Context, completion: @escaping (CountsEntry) -> Void) {
        completion(context.isPreview ? .example : shared)
    }

    /// Only the app changes the numbers, and it asks for a new timeline when it does.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CountsEntry>) -> Void) {
        completion(Timeline(entries: [shared], policy: .never))
    }
}
