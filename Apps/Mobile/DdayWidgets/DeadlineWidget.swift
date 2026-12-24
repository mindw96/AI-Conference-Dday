import AppIntents
import SwiftUI
import WidgetKit

struct DeadlineWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: MobileWidgetDeadlineSnapshot
    let appearance: MobileWidgetAppearance
    let secondarySnapshot: MobileWidgetDeadlineSnapshot?
    let selection: DeadlineWidgetSelection

    init(
        date: Date,
        snapshot: MobileWidgetDeadlineSnapshot,
        appearance: MobileWidgetAppearance,
        secondarySnapshot: MobileWidgetDeadlineSnapshot? = nil,
        selection: DeadlineWidgetSelection = .main
    ) {
        self.date = date
        self.snapshot = snapshot
        self.appearance = appearance
        self.secondarySnapshot = secondarySnapshot
        self.selection = selection
    }
}

struct DeadlineWidgetProvider: AppIntentTimelineProvider {
    private let store = MobileWidgetSnapshotStore()

    func placeholder(in context: Context) -> DeadlineWidgetEntry {
        DeadlineWidgetEntry(date: Date(), snapshot: .placeholder, appearance: .standard)
    }

    func snapshot(for configuration: DeadlineWidgetConfigurationIntent, in context: Context) async -> DeadlineWidgetEntry {
        let value = snapshots(for: configuration.selection, family: context.family)
        let now = Date()
        return DeadlineWidgetEntry(
            date: now,
            snapshot: value.main.refreshed(now: now),
            appearance: store.loadAppearance(),
            secondarySnapshot: value.secondary?.refreshed(now: now),
            selection: value.selection
        )
    }

    func timeline(for configuration: DeadlineWidgetConfigurationIntent, in context: Context) async -> Timeline<DeadlineWidgetEntry> {
        let now = Date()
        let value = snapshots(for: configuration.selection, family: context.family)
        let appearance = store.loadAppearance()
        let plan = MobileWidgetTimelinePlanner.timeline(
            now: now, snapshots: [value.main, value.secondary].compactMap { $0 }
        )
        let entries = plan.dates.map { entryDate in
            DeadlineWidgetEntry(
                date: entryDate,
                snapshot: value.main.refreshed(now: entryDate),
                appearance: appearance,
                secondarySnapshot: value.secondary?.refreshed(now: entryDate),
                selection: value.selection
            )
        }
        return Timeline(entries: entries, policy: .after(plan.nextRefresh))
    }

    private func snapshots(
        for selection: DeadlineWidgetSelection, family: WidgetFamily
    ) -> (main: MobileWidgetDeadlineSnapshot, secondary: MobileWidgetDeadlineSnapshot?, selection: DeadlineWidgetSelection) {
        let main = store.load()
        let secondary = store.loadSecondary()
        switch family {
        case .systemMedium, .systemLarge, .systemExtraLarge:
            let content = ExpandedWidgetSelection(main: main, secondary: secondary)
            return (content.first ?? .empty, content.second, content.firstSlot)
        default:
            return (selection == .main ? main ?? .empty : secondary ?? .emptySecondary, nil, selection)
        }
    }
}

struct DeadlineWidget: Widget {
    let kind = "DdayDeadlineWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DeadlineWidgetConfigurationIntent.self, provider: DeadlineWidgetProvider()) { entry in
            DeadlineWidgetView(entry: entry)
        }
        .configurationDisplayName("Dday")
        .description(Locale.current.language.languageCode?.identifier == "ko"
                     ? "큰 위젯에는 두 일정을, 작은 위젯과 잠금 화면에는 선택한 일정을 표시합니다."
                     : "Shows both deadlines in larger widgets. Choose a deadline for small and Lock Screen widgets.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .systemExtraLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
        .contentMarginsDisabled()
    }
}

private struct DeadlineWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    let entry: DeadlineWidgetEntry

    private var palette: WidgetPalette {
        WidgetPalette(appearance: entry.appearance, renderingMode: renderingMode, darkMode: colorScheme == .dark)
    }

    var body: some View {
        switch family {
        case .systemSmall:
            withWidgetBackground {
                SmallDeadlineWidget(
                    snapshot: entry.snapshot,
                    palette: palette
                )
            }
        case .systemMedium:
            withWidgetBackground {
                if let secondary = entry.secondarySnapshot {
                    DualDeadlineWidget(family: family, main: entry.snapshot, secondary: secondary, palette: palette)
                } else {
                    MediumDeadlineWidget(
                        snapshot: entry.snapshot,
                        palette: palette
                    )
                }
            }
        case .systemLarge:
            withWidgetBackground {
                if let secondary = entry.secondarySnapshot {
                    DualDeadlineWidget(family: family, main: entry.snapshot, secondary: secondary, palette: palette)
                } else {
                    LargeDeadlineWidget(
                        snapshot: entry.snapshot,
                        palette: palette,
                        selection: entry.selection
                    )
                }
            }
        case .systemExtraLarge:
            withWidgetBackground {
                if let secondary = entry.secondarySnapshot {
                    DualDeadlineWidget(family: family, main: entry.snapshot, secondary: secondary, palette: palette)
                } else {
                    ExtraLargeDeadlineWidget(
                        snapshot: entry.snapshot,
                        palette: palette,
                        selection: entry.selection
                    )
                }
            }
        case .accessoryCircular:
            CircularDeadlineWidget(snapshot: entry.snapshot)
        case .accessoryRectangular:
            RectangularDeadlineWidget(snapshot: entry.snapshot)
        case .accessoryInline:
            InlineDeadlineWidget(snapshot: entry.snapshot)
        default:
            withWidgetBackground {
                SmallDeadlineWidget(
                    snapshot: entry.snapshot,
                    palette: palette
                )
            }
        }
    }

    @ViewBuilder
    private func withWidgetBackground<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .overlay {
                if renderingMode == .fullColor,
                   entry.appearance.background == .glass {
                    ContainerRelativeShape()
                        .stroke(Color.white.opacity(0.58), lineWidth: 0.8)
                        .padding(1)
                }
            }
            .containerBackground(for: .widget) {
                palette.background
            }
    }
}

private struct SmallDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(snapshot.title)
                .font(.system(size: 28, weight: .bold, design: .default))
                .fontWeight(.bold)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            Text(snapshot.deadlineText)
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .monospacedDigit()
                .widgetAccentable()
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            Text(snapshot.deadlineLabel)
                .font(.callout)
                .foregroundStyle(palette.secondary)
                .minimumScaleFactor(0.7)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct LargeDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot
    let palette: WidgetPalette
    var selection: DeadlineWidgetSelection = .main

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(selection.displayTitle)
                .font(.headline)
                .foregroundStyle(palette.secondary)

            Text(snapshot.title)
                .font(.system(size: 52, weight: .bold, design: .default))
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            Text(snapshot.deadlineText)
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .widgetAccentable()
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.deadlineLabel)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .foregroundStyle(palette.primary)

                Text(snapshot.localDateText)
                    .font(.callout)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(palette.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(24)
    }
}

private struct ExtraLargeDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot
    let palette: WidgetPalette
    var selection: DeadlineWidgetSelection = .main

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selection.displayTitle)
                .font(.headline)
                .foregroundStyle(palette.secondary)

            Text(snapshot.title)
                .font(.system(size: 48, weight: .bold))
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            HStack(alignment: .center, spacing: 24) {
                Text(snapshot.deadlineText)
                    .font(.system(size: 96, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .widgetAccentable()
                    .minimumScaleFactor(0.35)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(palette.primary)

                VStack(alignment: .trailing, spacing: 6) {
                    Text(snapshot.deadlineLabel)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .minimumScaleFactor(0.6)
                        .lineLimit(2)
                        .foregroundStyle(palette.primary)

                    Text(snapshot.localDateText)
                        .font(.callout)
                        .minimumScaleFactor(0.5)
                        .lineLimit(2)
                        .foregroundStyle(palette.secondary)
                }
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(20)
    }
}

private struct CircularDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot

    var body: some View {
        VStack(spacing: 2) {
            Text(snapshot.title)
                .font(.caption2)
                .fontWeight(.bold)
                .minimumScaleFactor(0.3)
                .lineLimit(1)

            Text(snapshot.deadlineText)
                .font(.headline)
                .fontWeight(.bold)
                .monospacedDigit()
                .minimumScaleFactor(0.3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.title), \(snapshot.deadlineText), \(snapshot.deadlineLabel)")
    }
}

private struct RectangularDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(snapshot.title)
                .font(.headline)
                .fontWeight(.bold)
                .minimumScaleFactor(0.35)
                .lineLimit(1)

            Text(snapshot.deadlineText)
                .font(.title2)
                .fontWeight(.bold)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.title), \(snapshot.deadlineText), \(snapshot.deadlineLabel)")
    }
}

private struct InlineDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot

    var body: some View {
        // WidgetKit only supports one line here; keep the countdown visible first.
        Text("\(snapshot.deadlineText) · \(snapshot.title)")
            .font(.headline)
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .accessibilityLabel("\(snapshot.title), \(snapshot.deadlineText)")
    }
}

private enum DeadlineWidgetPreview {
    static let naacl = entry(title: "NAACL", days: 13)
    static let longName = entry(title: "INTERSPEECH", days: 365)

    static let dual = DeadlineWidgetEntry(
        date: naacl.date,
        snapshot: naacl.snapshot,
        appearance: .standard,
        secondarySnapshot: entry(title: "ICML", days: 21).snapshot
    )
    static let second = DeadlineWidgetEntry(
        date: dual.date,
        snapshot: dual.secondarySnapshot!,
        appearance: .standard,
        selection: .secondary
    )

    private static func entry(title: String, days: Int) -> DeadlineWidgetEntry {
        let date = Date(timeIntervalSince1970: 1_790_726_400)
        let deadline = date.addingTimeInterval(TimeInterval(days) * 24 * 60 * 60)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "MMM d 'at' h:mm a 'UTC'"
        return DeadlineWidgetEntry(
            date: date,
            snapshot: MobileWidgetDeadlineSnapshot(
                title: title,
                deadlineText: "D-\(days)",
                deadlineLabel: "Full Paper Deadline",
                localDateText: formatter.string(from: deadline),
                sourceDateText: deadline.ISO8601Format(),
                deadlineDate: deadline,
                updatedAt: date
            ),
            appearance: .standard
        )
    }
}

#Preview(as: .systemSmall) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .systemMedium) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.dual
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .systemLarge) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.dual
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .systemExtraLarge) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.dual
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .accessoryCircular) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .accessoryRectangular) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview(as: .accessoryInline) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.naacl
    DeadlineWidgetPreview.longName
}

#Preview("Second deadline", as: .accessoryRectangular) {
    DeadlineWidget()
} timeline: {
    DeadlineWidgetPreview.second
}
