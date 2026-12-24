import AppIntents
import RelevanceKit
import SwiftUI
import WidgetKit

struct WatchDeadlineEntry: TimelineEntry {
    let date: Date
    let state: WatchDeadlineState?
    var selection: DeadlineWidgetSelection = .main

    var selectedSnapshot: MobileWidgetDeadlineSnapshot? {
        state?.snapshot(for: selection)
    }
}

struct WatchDeadlineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WatchDeadlineEntry {
        WatchDeadlinePreview.entry(title: "NAACL", days: 13)
    }

    func snapshot(for configuration: DeadlineWidgetConfigurationIntent, in context: Context) async -> WatchDeadlineEntry {
        if context.isPreview {
            return WatchDeadlinePreview.entry(
                title: configuration.selection == .main ? "ACL" : "ICML", days: 13,
                selection: configuration.selection
            )
        }
        return WatchDeadlineEntry(
            date: Date(), state: WatchDeadlineStore().load(), selection: configuration.selection
        )
    }

    func timeline(
        for configuration: DeadlineWidgetConfigurationIntent, in context: Context
    ) async -> Timeline<WatchDeadlineEntry> {
        let state = WatchDeadlineStore().load()
        let selected = state?.snapshot(for: configuration.selection)
        let plan = WatchDeadlineTimeline.timeline(now: Date(), snapshot: selected)
        let entries = plan.dates.map {
            WatchDeadlineEntry(date: $0, state: state, selection: configuration.selection)
        }
        return Timeline(entries: entries, policy: .after(plan.nextRefresh))
    }

    func recommendations() -> [AppIntentRecommendation<DeadlineWidgetConfigurationIntent>] {
        DeadlineWidgetSelection.allCases.map {
            AppIntentRecommendation(intent: .init(selection: $0), description: $0.displayTitle)
        }
    }

    @available(watchOS 11.0, *)
    func relevance() async -> WidgetRelevance<DeadlineWidgetConfigurationIntent> {
        guard #available(watchOS 26.0, *), let state = WatchDeadlineStore().load() else {
            return WidgetRelevance([])
        }
        let now = Date()
        let attributes: [WidgetRelevanceAttribute<DeadlineWidgetConfigurationIntent>] =
            DeadlineWidgetSelection.allCases.compactMap { selection in
                guard let interval = state.relevanceInterval(for: selection, now: now) else { return nil }
                return WidgetRelevanceAttribute(
                    configuration: .init(selection: selection), context: .date(interval: interval, kind: .scheduled)
                )
            }
        return WidgetRelevance(attributes)
    }
}

@main
struct WatchDeadlineWidget: Widget {
    let kind = WatchDeadlineState.widgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind, intent: DeadlineWidgetConfigurationIntent.self, provider: WatchDeadlineProvider()
        ) { entry in
            WatchDeadlineWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Dday")
        .description(Locale.current.language.languageCode?.identifier == "ko"
                     ? "iPhone에서 고른 메인 일정 또는 두 번째 일정의 이름과 D-Day를 표시합니다."
                     : "Shows the name and D-Day of your main or second deadline selected on iPhone.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

private struct WatchDeadlineWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchDeadlineEntry

    private var title: String {
        let name = entry.selectedSnapshot?.title ?? "Dday"
        guard let phase = entry.state?.distinguishingPhase(for: entry.selection) else { return name }
        return family == .accessoryRectangular ? "\(name) · \(phase)" : "\(phase) \(name)"
    }
    private var dayText: String { WatchDeadlineState.dayText(for: entry.selectedSnapshot, now: entry.date) }
    private var isCircular: Bool { family == .accessoryCircular }
    private var usesKorean: Bool {
        entry.state?.usesKorean ?? (Locale.current.language.languageCode?.identifier == "ko")
    }
    private var emptyMessage: String {
        if entry.selection == .secondary {
            return usesKorean ? "iPhone의 Dday에서 두 번째 일정을 선택하세요." : "Choose a second deadline in Dday on iPhone."
        }
        return usesKorean ? "iPhone의 Dday에서 메인 일정을 선택하세요." : "Choose a main deadline in Dday on iPhone."
    }

    var body: some View {
        Group {
            if family == .accessoryInline {
                // Photos has one text line; keep the countdown before a potentially long title.
                Text("\(dayText) · \(title)")
            } else {
                VStack(alignment: isCircular ? .center : .leading, spacing: 1) {
                    Text(title)
                        .font(isCircular ? .caption2 : .caption)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(isCircular ? 0.55 : 0.75)
                        .truncationMode(isCircular ? .tail : .middle)

                    Text(dayText)
                        .font(isCircular ? .headline : .title2)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .layoutPriority(1)
                        .widgetAccentable()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCircular ? .center : .leading)
                .padding(isCircular ? 3 : 1)
            }
        }
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.state?.accessibilityText(for: entry.selection, day: dayText) ?? emptyMessage)
    }
}

private enum WatchDeadlinePreview {
    static func entry(
        title: String, days: Int, usesKorean: Bool = false, selection: DeadlineWidgetSelection = .main
    ) -> WatchDeadlineEntry {
        let now = Date()
        let date = Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
        let snapshot = MobileWidgetDeadlineSnapshot(
            title: title,
            deadlineText: "",
            deadlineLabel: "Full Paper Deadline",
            localDateText: "",
            sourceDateText: "Preview",
            deadlineDate: date,
            updatedAt: now
        )
        return WatchDeadlineEntry(
            date: now,
            state: WatchDeadlineState(
                revision: 1, snapshot: selection == .main ? snapshot : nil,
                secondarySnapshot: selection == .secondary ? snapshot : nil, usesKorean: usesKorean
            ),
            selection: selection
        )
    }
}

#Preview("NAACL · D-13", as: .accessoryRectangular) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "NAACL", days: 13)
}

#Preview("NAACL · Circle", as: .accessoryCircular) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "NAACL", days: 13)
}

#Preview("Long name · D-365", as: .accessoryCircular) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "INTERSPEECH", days: 365)
}

#Preview("한국어 일정 · D-Day", as: .accessoryRectangular) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "대학원 연구계획서 제출 마감", days: 0, usesKorean: true)
}

#Preview("No selection", as: .accessoryCircular) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlineEntry(date: Date(), state: nil)
}

#Preview("Photos · NAACL", as: .accessoryInline) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "NAACL", days: 13)
}

#Preview("Photos · Long name", as: .accessoryInline) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "INTERSPEECH", days: 365)
    WatchDeadlinePreview.entry(title: "대학원 연구계획서 제출 마감", days: 0, usesKorean: true)
    WatchDeadlinePreview.entry(title: "NAACL", days: -1)
    WatchDeadlineEntry(date: Date(), state: nil)
}

#Preview("Photos · Second deadline", as: .accessoryInline) {
    WatchDeadlineWidget()
} timeline: {
    WatchDeadlinePreview.entry(title: "ICML", days: 20, selection: .secondary)
    WatchDeadlineEntry(date: Date(), state: nil, selection: .secondary)
}
