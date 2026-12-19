import SwiftUI
import WidgetKit

@main
struct JuicyWidgetBundle: WidgetBundle {
    var body: some Widget {
        JuicySmallWidget()
        JuicyMediumWidget()
    }
}

struct JuicySmallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "JuicyBar.small", provider: BatteryTimelineProvider()) { entry in
            SmallWidgetView(entry: entry)
        }
        .configurationDisplayName("widget.small.name")
        .description("widget.small.description")
        .supportedFamilies([.systemSmall])
    }
}

struct JuicyMediumWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "JuicyBar.medium", provider: BatteryTimelineProvider()) { entry in
            MediumWidgetView(entry: entry)
        }
        .configurationDisplayName("widget.medium.name")
        .description("widget.medium.description")
        .supportedFamilies([.systemMedium])
    }
}
