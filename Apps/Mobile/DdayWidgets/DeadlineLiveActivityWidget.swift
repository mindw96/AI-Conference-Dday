import ActivityKit
import DdayCore
import SwiftUI
import WidgetKit

#if os(macOS)
@main
struct DdayLiveActivityBundle: WidgetBundle {
    var body: some Widget { DeadlineLiveActivityWidget() }
}
#endif

@available(macOS 27.3, *)
struct DeadlineLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        let configuration = ActivityConfiguration(for: DeadlineActivityAttributes.self) { context in
            DeadlineActivityView(context: context)
                .widgetURL(context.link)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.title, systemImage: "timer")
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityClock(context: context).frame(width: 95)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.label).font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
                }
            } compactLeading: {
                Text(context.shortName).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6)
            } compactTrailing: {
                ActivityClock(context: context).font(.caption).frame(width: 59)
            } minimal: {
                Image(systemName: context.isStale ? "timer.circle.fill" : "timer")
            }
            .widgetURL(context.link)
        }
        return configuration
    }
}

#if os(iOS)
@available(iOSApplicationExtension 18, *)
struct MirroredDeadlineLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        DeadlineLiveActivityWidget().body.supplementalActivityFamilies([.small])
    }
}
#endif

@available(macOS 27.3, *)
private extension ActivityViewContext where Attributes == DeadlineActivityAttributes {
    var link: URL? { attributes.key.link(scheme: attributes.scheme) }
    var shortName: String { attributes.title.split(separator: " ").first.map(String.init) ?? attributes.title }
}

@available(macOS 27.3, *)
private struct ActivityClock: View {
    let context: ActivityViewContext<DeadlineActivityAttributes>

    var body: some View {
        if context.isStale || context.state.deadline <= Date() {
            Text(context.attributes.korean ? "마감" : "Ended")
        } else {
            let end = context.state.deadline
            Text(timerInterval: end.addingTimeInterval(-LiveDeadlinePlan.duration)...end, countsDown: true)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }
    }
}

@available(macOS 27.3, *)
private struct DeadlineActivityView: View {
    let context: ActivityViewContext<DeadlineActivityAttributes>

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Image(systemName: "timer").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    Text(context.attributes.label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }.frame(minWidth: 105, maxWidth: .infinity, alignment: .leading)
                ActivityClock(context: context).font(.title2.weight(.semibold)).frame(width: 105)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(context.shortName).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6)
                ActivityClock(context: context).font(.headline)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
