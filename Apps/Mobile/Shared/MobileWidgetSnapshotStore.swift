import DdayCore
import Foundation
#if os(iOS)
import SwiftUI
import WidgetKit
#endif
#if canImport(AppIntents)
import AppIntents
#endif

enum DdayAppGroup {
    static let identifier = "group.dev.mindw.Dday"
}

struct MobileWidgetDeadlineSnapshot: Codable, Equatable, Sendable {
    let title: String
    let deadlineText: String
    let deadlineLabel: String
    let localDateText: String
    let sourceDateText: String
    let deadlineDate: Date
    let updatedAt: Date
    // Older snapshots use the same fallback date for a date-only and a 23:59 deadline.
    var hasExactTime: Bool?
    var phaseID: String?
    var sourceDayEnd: Date?

    static let placeholder = MobileWidgetDeadlineSnapshot(
        title: "AAAI",
        deadlineText: "D-62",
        deadlineLabel: "Full Paper Deadline",
        localDateText: "Jul 28 at 11:59 PM",
        sourceDateText: "2026-07-28 23:59 AoE",
        deadlineDate: Date().addingTimeInterval(62 * 24 * 60 * 60),
        updatedAt: Date()
    )

    static let empty = MobileWidgetDeadlineSnapshot(
        title: "Dday",
        deadlineText: "--",
        deadlineLabel: "Select a main D-Day",
        localDateText: "Open Dday",
        sourceDateText: "",
        deadlineDate: Date().addingTimeInterval(60 * 60),
        updatedAt: Date()
    )

    static var emptySecondary: MobileWidgetDeadlineSnapshot {
        let usesKorean = Locale.current.language.languageCode?.identifier == "ko"
        return MobileWidgetDeadlineSnapshot(
            title: "Dday",
            deadlineText: "--",
            deadlineLabel: usesKorean ? "두 번째 일정을 선택하세요" : "Select a second deadline",
            localDateText: usesKorean ? "Dday 열기" : "Open Dday",
            sourceDateText: "",
            deadlineDate: Date(),
            updatedAt: Date()
        )
    }

    // Older versions stored a converted 23:59 instant even when the source
    // only specified a civil day. Re-anchor that day after time zone changes.
    private func publishedDay(in calendar: Calendar) -> Date? {
        guard hasExactTime != true else { return nil }
        let fields = sourceDateText.split(separator: " ")
        guard fields.count == 2, fields[0].count == 10, !fields[1].contains(":") else { return nil }
        let format = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        return try? format.parse(String(fields[0]))
    }

    func calendarDay(in calendar: Calendar) -> Date {
        calendar.startOfDay(for: publishedDay(in: calendar) ?? deadlineDate)
    }

    func schedulesCountdown(in calendar: Calendar) -> Bool {
        !sourceDateText.isEmpty && (hasExactTime ?? (publishedDay(in: calendar) == nil))
    }

    func cutoff(in calendar: Calendar) -> Date? {
        guard let sourceDayEnd, !schedulesCountdown(in: calendar) else { return nil }
        let localEnd = calendar.dateInterval(of: .day, for: calendarDay(in: calendar))?.end
        return max(sourceDayEnd, localEnd ?? sourceDayEnd)
    }

    func dayCount(now: Date, calendar: Calendar) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendarDay(in: calendar)).day ?? 0
        if days < 0, let end = cutoff(in: calendar), now < end { return 0 }
        return days
    }

    func refreshed(now: Date = Date(), calendar: Calendar = .current) -> MobileWidgetDeadlineSnapshot {
        guard !sourceDateText.isEmpty else {
            return self
        }

        let days = dayCount(now: now, calendar: calendar)
        let remainingSeconds = deadlineDate.timeIntervalSince(now)

        let refreshedText: String
        if days == 0 && remainingSeconds > 0 && schedulesCountdown(in: calendar) {
            refreshedText = Self.countdownText(for: remainingSeconds)
        } else if days > 0 {
            refreshedText = "D-\(days)"
        } else if days == 0 {
            refreshedText = "D-Day"
        } else {
            refreshedText = "D+\(-days)"
        }

        return MobileWidgetDeadlineSnapshot(
            title: title,
            deadlineText: refreshedText,
            deadlineLabel: deadlineLabel,
            // Never expose a converted fallback time from a legacy snapshot.
            localDateText: !schedulesCountdown(in: calendar) && localDateText.contains(":")
                ? sourceDateText : localDateText,
            sourceDateText: sourceDateText,
            deadlineDate: deadlineDate,
            updatedAt: updatedAt,
            hasExactTime: hasExactTime,
            phaseID: phaseID,
            sourceDayEnd: sourceDayEnd
        )
    }

    private static func countdownText(for remainingSeconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(remainingSeconds / 60)))

        if totalMinutes >= 60 {
            let hours = Int(ceil(Double(totalMinutes) / 60.0))
            return "H-\(hours)"
        }

        return "M-\(totalMinutes)"
    }
}

enum MobileWidgetTimelinePlanner {
    static func entryDates(
        now: Date,
        snapshot: MobileWidgetDeadlineSnapshot,
        calendar: Calendar = .current
    ) -> [Date] {
        timeline(now: now, snapshots: [snapshot], calendar: calendar).dates
    }

    static func timeline(
        now: Date,
        snapshots: [MobileWidgetDeadlineSnapshot],
        calendar: Calendar = .current
    ) -> (dates: [Date], nextRefresh: Date) {
        let dailyRefresh = nextDailyRefresh(after: now, calendar: calendar)
        let active = snapshots.filter { !$0.sourceDateText.isEmpty }
        guard !active.isEmpty else { return ([now], dailyRefresh) }

        // WidgetKit may defer a refresh. Cover the next week even for a distant deadline.
        var priority: [Date: TimeInterval] = [now: 0]
        for midnight in nextSevenMidnights(after: now, calendar: calendar) {
            priority[midnight] = .infinity
        }
        for snapshot in active {
            if let end = snapshot.cutoff(in: calendar), end > now {
                priority[end] = 0
            }
            guard snapshot.schedulesCountdown(in: calendar) else { continue }
            let transitions = DeadlineTimelinePlanner.entryDates(
                now: now, deadline: snapshot.deadlineDate, shouldScheduleCountdown: true, calendar: calendar
            )
            for date in transitions where date > now {
                let distance = snapshot.deadlineDate.timeIntervalSince(date)
                priority[date] = min(priority[date] ?? .infinity, distance)
            }
        }

        let allDates = priority.keys.sorted()
        let limit = DeadlineTimelinePlanner.maximumEntryCount
        guard allDates.count > limit else { return (allDates, dailyRefresh) }

        // Keep one step of forward progress, both deadlines and the closest countdown changes.
        let ranked = allDates.dropFirst(2).sorted { priority[$0]! < priority[$1]! }
        let retained = Set(allDates.prefix(2) + ranked.prefix(limit - 2))
        let horizon = allDates.prefix { retained.contains($0) }.last ?? now
        return (retained.sorted(), min(dailyRefresh, horizon))
    }

    static func nextSevenMidnights(after now: Date, calendar: Calendar) -> [Date] {
        var dates: [Date] = []
        for _ in 1...7 {
            guard let midnight = calendar.dateInterval(of: .day, for: dates.last ?? now)?.end else { break }
            dates.append(midnight)
        }
        return dates
    }

    static func nextDailyRefresh(
        after date: Date,
        calendar: Calendar = .current
    ) -> Date {
        DeadlineTimelinePlanner.nextDailyRefresh(
            after: date,
            calendar: calendar
        )
    }
}

enum MobileWidgetBackground: String, CaseIterable, Codable, Sendable {
    case system
    case glass
    case white
    case black
    case navy
}

enum MobileWidgetTextColor: String, CaseIterable, Codable, Sendable {
    case automatic
    case black
    case white
    case custom
}

struct MobileWidgetRGBColor: Codable, Equatable, Sendable {
    var red: Int
    var green: Int
    var blue: Int

    init(red: Int, green: Int, blue: Int) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
    }

    static let defaultGlassTint = MobileWidgetRGBColor(
        red: 74,
        green: 125,
        blue: 255
    )

    static let defaultText = MobileWidgetRGBColor(
        red: 20,
        green: 29,
        blue: 48
    )

    static let white = MobileWidgetRGBColor(red: 255, green: 255, blue: 255)
    static let black = MobileWidgetRGBColor(red: 0, green: 0, blue: 0)
    static let navy = MobileWidgetRGBColor(red: 18, green: 28, blue: 56)

    // Relative luminance in linear sRGB. The same calculation protects both
    // large countdowns and smaller labels, regardless of the selected tint.
    private var luminance: Double {
        func linear(_ channel: Int) -> Double {
            let value = Double(Self.clamp(channel)) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrast(with other: Self) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    var contrastingText: Self {
        contrast(with: .black) >= contrast(with: .white) ? .black : .white
    }

    func blended(over background: Self, opacity: Double) -> Self {
        func blend(_ foreground: Int, _ base: Int) -> Int {
            Int((Double(Self.clamp(foreground)) * opacity + Double(Self.clamp(base)) * (1 - opacity)).rounded())
        }
        return Self(red: blend(red, background.red), green: blend(green, background.green), blue: blend(blue, background.blue))
    }

    private static func clamp(_ value: Int) -> Int {
        min(max(value, 0), 255)
    }
}

struct MobileWidgetAppearance: Codable, Equatable, Sendable {
    var background: MobileWidgetBackground
    var textColor: MobileWidgetTextColor
    var backgroundRGB: MobileWidgetRGBColor
    var textRGB: MobileWidgetRGBColor

    init(
        background: MobileWidgetBackground,
        textColor: MobileWidgetTextColor,
        backgroundRGB: MobileWidgetRGBColor = .defaultGlassTint,
        textRGB: MobileWidgetRGBColor = .defaultText
    ) {
        self.background = background
        self.textColor = textColor
        self.backgroundRGB = backgroundRGB
        self.textRGB = textRGB
    }

    private enum CodingKeys: String, CodingKey {
        case background
        case textColor
        case backgroundRGB
        case textRGB
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        background = (try? container.decode(MobileWidgetBackground.self, forKey: .background)) ?? .system
        textColor = (try? container.decode(MobileWidgetTextColor.self, forKey: .textColor)) ?? .automatic
        backgroundRGB = try container.decodeIfPresent(
            MobileWidgetRGBColor.self,
            forKey: .backgroundRGB
        ) ?? .defaultGlassTint
        textRGB = try container.decodeIfPresent(
            MobileWidgetRGBColor.self,
            forKey: .textRGB
        ) ?? .defaultText
    }

    static let standard = MobileWidgetAppearance(
        background: .glass,
        textColor: .automatic
    )
}

struct MobileWidgetPalette {
    let background: MobileWidgetRGBColor
    let primary: MobileWidgetRGBColor
    let secondary: MobileWidgetRGBColor
    let usesFallback: Bool

    init(appearance: MobileWidgetAppearance, darkMode: Bool) {
        let base: MobileWidgetRGBColor = darkMode ? .black : .white
        switch appearance.background {
        case .system: background = base
        case .glass: background = appearance.backgroundRGB.blended(over: base, opacity: darkMode ? 0.2 : 0.11)
        case .white: background = .white
        case .black: background = .black
        case .navy: background = .navy
        }

        let preferred: MobileWidgetRGBColor
        switch appearance.textColor {
        case .automatic: preferred = background.contrastingText
        case .black: preferred = .black
        case .white: preferred = .white
        case .custom: preferred = appearance.textRGB
        }
        usesFallback = preferred.contrast(with: background) < 4.5
        primary = usesFallback ? background.contrastingText : preferred
        let muted = primary.blended(over: background, opacity: 0.68)
        secondary = muted.contrast(with: background) >= 4.5 ? muted : primary
    }
}

struct MobileWidgetSnapshotStore {
    private enum Key {
        static let selectedDeadlineSnapshot = "selectedDeadlineSnapshot"
        static let secondaryDeadlineSnapshot = "secondaryDeadlineSnapshot"
        static let widgetAppearance = "widgetAppearance"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults? = UserDefaults(suiteName: DdayAppGroup.identifier)) {
        self.defaults = defaults ?? .standard
    }

    func save(_ snapshot: MobileWidgetDeadlineSnapshot) {
        guard let data = try? encoder.encode(snapshot) else {
            return
        }

        defaults.set(data, forKey: Key.selectedDeadlineSnapshot)
    }

    func clear() {
        defaults.removeObject(forKey: Key.selectedDeadlineSnapshot)
    }

    func load() -> MobileWidgetDeadlineSnapshot? {
        guard let data = defaults.data(forKey: Key.selectedDeadlineSnapshot) else {
            return nil
        }

        return try? decoder.decode(MobileWidgetDeadlineSnapshot.self, from: data)
    }

    func saveSecondary(_ snapshot: MobileWidgetDeadlineSnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: Key.secondaryDeadlineSnapshot)
    }

    func clearSecondary() {
        defaults.removeObject(forKey: Key.secondaryDeadlineSnapshot)
    }

    func loadSecondary() -> MobileWidgetDeadlineSnapshot? {
        guard let data = defaults.data(forKey: Key.secondaryDeadlineSnapshot) else { return nil }
        return try? decoder.decode(MobileWidgetDeadlineSnapshot.self, from: data)
    }

    func saveAppearance(_ appearance: MobileWidgetAppearance) {
        guard let data = try? encoder.encode(appearance) else {
            return
        }

        defaults.set(data, forKey: Key.widgetAppearance)
    }

    func loadAppearance() -> MobileWidgetAppearance {
        guard let data = defaults.data(forKey: Key.widgetAppearance),
              let appearance = try? decoder.decode(MobileWidgetAppearance.self, from: data) else {
            return .standard
        }

        return appearance
    }
}

#if canImport(AppIntents)
enum DeadlineWidgetSelection: String, AppEnum, CaseIterable, Sendable {
    case main
    case secondary

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Deadline")

    static let caseDisplayRepresentations: [DeadlineWidgetSelection: DisplayRepresentation] = [
        .main: DisplayRepresentation(title: "Main deadline"),
        .secondary: DisplayRepresentation(title: "Second deadline")
    ]

    var displayTitle: String {
        switch self {
        case .main: return Self.usesKorean ? "메인 일정" : "Main deadline"
        case .secondary: return Self.usesKorean ? "두 번째 일정" : "Second deadline"
        }
    }

    private static var usesKorean: Bool {
        Locale.current.language.languageCode?.identifier == "ko"
    }
}

// Expanded widgets show both slots, or the remaining slot on its own.
// The settings preview follows this same rule without reading shared storage.
struct ExpandedWidgetSelection {
    let first: MobileWidgetDeadlineSnapshot?
    let second: MobileWidgetDeadlineSnapshot?
    let firstSlot: DeadlineWidgetSelection

    init(main: MobileWidgetDeadlineSnapshot?, secondary: MobileWidgetDeadlineSnapshot?) {
        first = main ?? secondary
        second = main == nil ? nil : secondary
        firstSlot = main == nil && secondary != nil ? .secondary : .main
    }
}

struct DeadlineWidgetConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose deadline"

    @Parameter(title: "Deadline", default: .main)
    var selection: DeadlineWidgetSelection

    init() {}

    init(selection: DeadlineWidgetSelection) {
        self.selection = selection
    }
}
#endif

#if os(iOS)
// MARK: - Widget and in-app preview rendering

struct WidgetPalette {
    let background: Color
    let primary: Color
    let secondary: Color
    let usesFallback: Bool

    init(appearance: MobileWidgetAppearance, renderingMode: WidgetRenderingMode = .fullColor, darkMode: Bool) {
        let colors = MobileWidgetPalette(appearance: appearance, darkMode: darkMode)
        usesFallback = colors.usesFallback
        background = colors.background.color
        // In tinted and vibrant modes the system chooses the actual contrast.
        primary = renderingMode == .fullColor ? colors.primary.color : .primary
        secondary = renderingMode == .fullColor ? colors.secondary.color : .secondary
    }
}

extension MobileWidgetRGBColor {
    var color: Color {
        Color(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: 1
        )
    }
}

struct MediumDeadlineWidget: View {
    let snapshot: MobileWidgetDeadlineSnapshot
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(snapshot.title)
                .font(.system(size: 28, weight: .bold))
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .foregroundStyle(palette.primary)

            HStack(alignment: .center, spacing: 12) {
                Text(snapshot.deadlineText)
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .widgetAccentable()
                    .minimumScaleFactor(0.35)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(palette.primary)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(snapshot.deadlineLabel)
                        .font(.caption)
                        .minimumScaleFactor(0.6)
                        .lineLimit(2)

                    Text(snapshot.hasExactTime == false
                         ? snapshot.localDateText.replacingOccurrences(of: " · ", with: "\n")
                         : snapshot.localDateText)
                        .font(.caption2)
                        .minimumScaleFactor(0.5)
                        .lineLimit(2)
                }
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .foregroundStyle(palette.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(12)
    }
}

struct DualDeadlineWidget: View {
    let family: WidgetFamily
    let main: MobileWidgetDeadlineSnapshot
    let secondary: MobileWidgetDeadlineSnapshot
    let palette: WidgetPalette

    var body: some View {
        Group {
            if family == .systemLarge {
                VStack(alignment: .leading, spacing: 12) {
                    deadline(main, selection: .main)
                    Divider()
                    deadline(secondary, selection: .secondary)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    deadline(main, selection: .main)
                    Divider()
                    deadline(secondary, selection: .secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(family == .systemMedium ? 12 : 20)
    }

    private func deadline(_ snapshot: MobileWidgetDeadlineSnapshot, selection: DeadlineWidgetSelection) -> some View {
        VStack(alignment: .leading, spacing: family == .systemMedium ? 4 : 6) {
            Text(snapshot.title)
                .font(.system(size: family == .systemMedium ? 22 : 28, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(palette.primary)

            Text(snapshot.deadlineText)
                .font(.system(size: family == .systemMedium ? 42 : 54, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
                .foregroundStyle(palette.primary)
                .widgetAccentable()

            Text(snapshot.deadlineLabel)
                .font(.caption)
                .lineLimit(family == .systemMedium ? 2 : 1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(palette.secondary)

            if family == .systemExtraLarge {
                Text(snapshot.localDateText)
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(palette.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(selection.displayTitle), \(snapshot.title), \(snapshot.deadlineText), \(snapshot.deadlineLabel), \(snapshot.localDateText)")
    }
}
#endif
