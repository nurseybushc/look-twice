import LookTwiceCore
import SwiftUI
import WidgetKit

/// A shell until the app shares its counts. The widget never shows a photo, and a tap only opens the app.
@main
struct CountsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Counts", provider: Provider()) { _ in
            Text("Look Twice").containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Look Twice")
        .supportedFamilies([.systemSmall])
    }
}

private struct Provider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }

    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}
