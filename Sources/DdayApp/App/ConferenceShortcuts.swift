#if os(iOS) || os(macOS)
import AppIntents
import DdayCore
import Foundation

private enum ShortcutData {
    static var korean: Bool { Bundle.main.preferredLocalizations.first == "ko" }

    static func catalog() throws -> ConferenceShortcutCatalog {
        var url = Bundle.main.url(forResource: "conferences", withExtension: "json")
        #if SWIFT_PACKAGE
        if url == nil { url = Bundle.module.url(forResource: "conferences", withExtension: "json") }
        #endif
        guard let url, let store = try? ConferenceDataUpdater().loadPreferred(bundledURL: url) else {
            throw LookupError.catalogUnavailable
        }
        return ConferenceShortcutCatalog(store: store)
    }

    enum LookupError: LocalizedError {
        case catalogUnavailable, deadlineUnavailable

        var errorDescription: String? {
            switch self {
            case .catalogUnavailable:
                return korean ? "공개 학회 목록을 열 수 없습니다." : "The public conference catalog is unavailable."
            case .deadlineUnavailable:
                return korean ? "목록에서 사라진 마감입니다. 다시 선택해 주세요." : "This deadline is no longer listed. Choose another deadline."
            }
        }
    }
}

/// Edition and phase are part of the choice, including when the user searches only by acronym.
struct PublicDeadlineEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Conference deadline", table: "ConferenceIntents")
    )
    static let defaultQuery = PublicDeadlineQuery()

    let id: String
    let title: String
    let date: String

    init(_ entry: ConferenceShortcutEntry) {
        id = entry.id
        title = entry.title(korean: ShortcutData.korean)
        date = "\(entry.deadline.date) \(entry.deadline.timezone)"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(date)")
    }
}

struct PublicDeadlineQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PublicDeadlineEntity] {
        let entries = try ShortcutData.catalog().entries
        let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        return identifiers.compactMap { byID[$0] }.map(PublicDeadlineEntity.init)
    }

    func entities(matching string: String) async throws -> [PublicDeadlineEntity] {
        try ShortcutData.catalog().matching(string).map(PublicDeadlineEntity.init)
    }

    func suggestedEntities() async throws -> [PublicDeadlineEntity] {
        try ShortcutData.catalog().upcoming(days: 365).prefix(20).map(PublicDeadlineEntity.init)
    }
}

struct LookupConferenceDeadlineIntent: AppIntent {
    static let title = LocalizedStringResource("Look up a conference deadline", table: "ConferenceIntents")
    static let description = IntentDescription(
        LocalizedStringResource("Choose a public conference, year and phase to get its local time, original date, day count and source.", table: "ConferenceIntents")
    )

    @Parameter(title: LocalizedStringResource("Conference, year and phase", table: "ConferenceIntents"))
    var deadline: PublicDeadlineEntity

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        // Resolve saved Shortcuts against the current local catalog, including corrections.
        guard let entry = try ShortcutData.catalog().entries.first(where: { $0.id == deadline.id }) else {
            throw ShortcutData.LookupError.deadlineUnavailable
        }
        let result = entry.text(korean: ShortcutData.korean)
        return .result(value: result, dialog: "\(result)")
    }
}

enum DeadlinePeriod: String, AppEnum {
    case today, week, month

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Period", table: "ConferenceIntents")
    )
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: LocalizedStringResource("Today", table: "ConferenceIntents")),
        .week: DisplayRepresentation(title: LocalizedStringResource("7 days including today", table: "ConferenceIntents")),
        .month: DisplayRepresentation(title: LocalizedStringResource("30 days including today", table: "ConferenceIntents"))
    ]

    var days: Int {
        switch self {
        case .today: 1
        case .week: 7
        case .month: 30
        }
    }
}

struct UpcomingConferenceDeadlinesIntent: AppIntent {
    static let title = LocalizedStringResource("List upcoming conference deadlines", table: "ConferenceIntents")
    static let description = IntentDescription(
        LocalizedStringResource("List public deadlines in the selected period using the on-device catalog.", table: "ConferenceIntents")
    )

    @Parameter(title: LocalizedStringResource("Period", table: "ConferenceIntents"), default: .week)
    var period: DeadlinePeriod

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        let now = Date()
        let korean = ShortcutData.korean
        let entries = try ShortcutData.catalog().upcoming(days: period.days, now: now)
        let values = entries.map { $0.text(now: now, korean: korean) }
        let message: String
        if values.isEmpty {
            message = korean ? "선택한 기간에 학회 마감이 없습니다." : "No conference deadlines in this period."
        } else {
            let preview = values.prefix(3).joined(separator: "\n\n")
            let count = korean ? "학회 마감 \(values.count)건" : "Conference deadlines (\(values.count))"
            message = "\(count)\n\(preview)"
        }
        return .result(value: values, dialog: "\(message)")
    }
}

struct OpenConferenceCalendarIntent: AppIntent {
    static let title = LocalizedStringResource("Open conference calendar", table: "ConferenceIntents")
    static let openAppWhenRun = true
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    @MainActor
    func perform() async throws -> some IntentResult {
        DdayShortcutRouter.openCalendar()
        return .result()
    }
}

// SDK 27.3 shipped AppIntents 301.2.12.2. Keep older SDKs on standard Shortcuts.
#if canImport(AppIntents, _version: 301.2.12.2)
// Siri AI Developer Preview is an additional system surface. The same public-only
// actions remain available to ordinary Shortcuts on earlier OS versions.
@available(iOS 27.3, macOS 27.3, *)
extension LookupConferenceDeadlineIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, *)
extension UpcomingConferenceDeadlinesIntent: ToolIntent {}
#endif

struct DdayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LookupConferenceDeadlineIntent(),
            phrases: [
                "Look up a conference deadline in \(.applicationName)",
                "Look up \(\.$deadline) in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Find deadline", table: "ConferenceIntents"),
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: UpcomingConferenceDeadlinesIntent(),
            phrases: ["List upcoming deadlines in \(.applicationName)"],
            shortTitle: LocalizedStringResource("Upcoming deadlines", table: "ConferenceIntents"),
            systemImageName: "list.bullet"
        )
        AppShortcut(
            intent: OpenConferenceCalendarIntent(),
            phrases: ["Open the calendar in \(.applicationName)"],
            shortTitle: LocalizedStringResource("Open calendar", table: "ConferenceIntents"),
            systemImageName: "calendar"
        )
    }
}
#endif
