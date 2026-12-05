import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

struct CleanupEntry: TimelineEntry {
    let date: Date
    let summary: CleanupSnapshot?
}

struct CleanupProvider: TimelineProvider {
    func placeholder(in context: Context) -> CleanupEntry { CleanupEntry(date: Date(), summary: nil) }
    func getSnapshot(in context: Context, completion: @escaping (CleanupEntry) -> Void) {
        completion(CleanupEntry(date: Date(), summary: CleanupSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CleanupEntry>) -> Void) {
        let now = Date()
        let tomorrow = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now)
        let entry = CleanupEntry(date: now, summary: CleanupSnapshot.load())
        completion(Timeline(entries: [entry, CleanupEntry(date: tomorrow, summary: nil)],
                            policy: .after(now.addingTimeInterval(1800))))
    }
}

struct CleanupWidgetView: View {
    let entry: CleanupEntry
    @Environment(\.widgetFamily) var family

    var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(SwipeSystem.localized("App display name"), systemImage: "photo.stack")
                .font(.caption.weight(.semibold))
            if let value = entry.summary {
                Text("\(value.today) / \(value.goal)").font(.title2.weight(.bold))
                ProgressView(value: min(1, Double(value.today) / Double(value.goal)))
            } else {
                Text(SwipeSystem.localized("Open app to refresh"))
                    .font(.caption)
            }
            Text(SwipeSystem.localized("Today's cleanup"))
                .font(.caption.weight(.semibold))
            if family == .systemMedium {
                Link(destination: SwipeSystem.url("memory_today")) {
                    Label(SwipeSystem.localized("On this day"), systemImage: "calendar")
                        .font(.caption)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            // 잠금 화면에서도 사진·파일명·원본 ID를 표시하지 않는다.
            .widgetURL(SwipeSystem.url("today_review"))
            .padding(8)
    }

    var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { Color.green.opacity(0.13) }
        } else {
            content
        }
    }
}

struct CleanupHomeWidget: Widget {
    var families: [WidgetFamily] {
        if #available(iOSApplicationExtension 16.0, *) {
            return [.systemSmall, .systemMedium, .accessoryRectangular]
        }
        return [.systemSmall, .systemMedium]
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CleanupHomeWidget", provider: CleanupProvider()) { entry in
            CleanupWidgetView(entry: entry)
        }
        .configurationDisplayName(SwipeSystem.localized("App display name"))
        .description(SwipeSystem.localized("Review photos at your pace."))
        .supportedFamilies(families)
    }
}

@available(iOSApplicationExtension 16.1, *)
struct CleanupProgressWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CleanupActivityAttributes.self) { context in
            VStack(alignment: .leading) {
                Text(SwipeSystem.localized("App display name"))
                Text("\(context.state.processed) / \(context.state.total)")
                ProgressView(value: Double(context.state.processed), total: Double(max(1, context.state.total)))
            }.padding().widgetURL(SwipeSystem.url("analyze"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "sparkles") }
                DynamicIslandExpandedRegion(.trailing) { Text("\(context.state.processed)/\(context.state.total)") }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: Double(context.state.processed), total: Double(max(1, context.state.total)))
                }
            } compactLeading: {
                Image(systemName: "sparkles")
            } compactTrailing: {
                Text("\(context.state.processed)")
            } minimal: {
                Image(systemName: "sparkles")
            }.widgetURL(SwipeSystem.url("analyze"))
        }
    }
}

#if compiler(>=6.0)
@available(iOSApplicationExtension 18.0, *)
struct CleanupControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "SwipeClean.CleanupControl") {
            ControlWidgetButton(action: TodayCleanupIntent()) {
                Label("Today's cleanup", systemImage: "photo.stack")
            }
        }
        .displayName(SwipeSystem.localized("App display name"))
        .description("Open today's photo review.")
    }
}
#endif

@main
struct CleanupWidgets: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        CleanupHomeWidget()
        if #available(iOSApplicationExtension 16.1, *) {
            CleanupProgressWidget()
        }
        #if compiler(>=6.0)
        if #available(iOSApplicationExtension 18.0, *) {
            CleanupControl()
        }
        #endif
    }
}
