import Combine
import DdayCore
import Foundation
import WidgetKit

@MainActor
final class MobileAppModel: ObservableObject {
    private enum Key {
        static let selectedSourceKind = "mobileSelectedSourceKind"
        static let selectedConferenceID = "mobileSelectedConferenceID"
        static let selectedDeadlineID = "mobileSelectedDeadlineID"
        static let selectedCustomDeadlineID = "mobileSelectedCustomDeadlineID"
        static let secondarySource = "mobileSecondarySource"
        static let selectedSubcategory = "mobileSelectedSubcategory"
        static let selectedSubcategories = "mobileSelectedSubcategories"
        static let notificationsEnabled = "mobileNotificationsEnabled"
    }

    struct Change: Identifiable {
        let id = UUID()
        let message: String
        let main: MobileDeadlineSource?
        let secondary: MobileDeadlineSource?
        let removed: UserDeadline?
    }

    @Published private(set) var lastChange: Change?
    @Published private(set) var store: ConferenceStore?
    @Published private(set) var errorMessage: String?
    @Published private(set) var selectedSubcategories: [ConferenceSubcategory]
    @Published private(set) var userDeadlines: [UserDeadline] = []
    @Published private(set) var selectedSource: MobileDeadlineSource?
    @Published private(set) var secondarySource: MobileDeadlineSource?
    @Published private(set) var isUpdatingData = false
    @Published private(set) var updateMessage: String?
    @Published private(set) var notificationsEnabled = false
    @Published private(set) var notificationMessage: String?
    @Published private(set) var widgetAppearance: MobileWidgetAppearance = .standard
    @Published var appLanguage: AppLanguage {
        didSet {
            settingsStore.appLanguage = appLanguage
            syncWidgetSnapshot(reload: true)
            Task {
                await refreshNotificationsIfNeeded()
            }
        }
    }

    private let loader: MobileConferenceLoader
    private let calculator = DeadlineCalculator()
    private let settingsStore: SettingsStore
    private let userDeadlineStore: UserDeadlineStore
    private let widgetSnapshotStore: MobileWidgetSnapshotStore
    private let reloadWidgets: () -> Void
    private var pendingAppearanceReload: Task<Void, Never>?
    private let notificationScheduler: MobileNotificationScheduler
    private let defaults: UserDefaults
    private var notificationPreferenceRevision = 0
    private var notificationRefreshRevision = 0

    var text: MobileAppText {
        MobileAppText(language: appLanguage)
    }

    init(
        loader: MobileConferenceLoader = MobileConferenceLoader(),
        settingsStore: SettingsStore = SettingsStore(),
        userDeadlineStore: UserDeadlineStore = UserDeadlineStore(),
        widgetSnapshotStore: MobileWidgetSnapshotStore = MobileWidgetSnapshotStore(),
        notificationScheduler: MobileNotificationScheduler = MobileNotificationScheduler(),
        defaults: UserDefaults = .standard,
        reloadWidgets: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() }
    ) {
        self.loader = loader
        self.settingsStore = settingsStore
        self.userDeadlineStore = userDeadlineStore
        self.widgetSnapshotStore = widgetSnapshotStore
        self.reloadWidgets = reloadWidgets
        self.notificationScheduler = notificationScheduler
        self.defaults = defaults
        appLanguage = settingsStore.appLanguage
        selectedSubcategories = Self.loadSelectedSubcategories(defaults: defaults)
        selectedSource = Self.loadSelectedSource(defaults: defaults)
        if let data = defaults.data(forKey: Key.secondarySource) {
            secondarySource = try? JSONDecoder().decode(MobileDeadlineSource.self, from: data)
        }
        if secondarySource == selectedSource {
            secondarySource = nil
            defaults.removeObject(forKey: Key.secondarySource)
        }
        widgetAppearance = widgetSnapshotStore.loadAppearance()
        notificationsEnabled = defaults.bool(forKey: Key.notificationsEnabled)
        load()
        Task {
            await refreshNotificationsIfNeeded()
        }
    }

    func load() {
        userDeadlines = userDeadlineStore.deadlines
        do {
            store = try loader.loadPreferredStore()
            errorMessage = nil
        } catch {
            store = nil
            errorMessage = error.localizedDescription
        }
        syncWidgetSnapshot()
    }

    func refreshAfterActivation() async {
        syncWidgetSnapshot(reload: true)
        await refreshNotificationsIfNeeded()
    }

    var featuredSummary: MobileDeadlineSummary? {
        selectedSummary
    }

    var customDeadlineSummaries: [MobileDeadlineSummary] {
        userDeadlines
            .compactMap(summary(for:))
            .sorted { $0.display.deadlineDate < $1.display.deadlineDate }
    }

    var selectedSummary: MobileDeadlineSummary? {
        guard let selectedSource else {
            return nil
        }

        return summary(for: selectedSource)
    }

    var secondarySummary: MobileDeadlineSummary? {
        secondarySource.flatMap { summary(for: $0) }
    }

    func conferences(in subcategory: ConferenceSubcategory) -> [Conference] {
        (store?.conferences ?? [])
            .filter { $0.subcategory == subcategory }
            .filter { nextSummary(for: $0) != nil }
    }

    func pastConferences(in subcategory: ConferenceSubcategory) -> [Conference] {
        (store?.conferences ?? [])
            .filter { $0.subcategory == subcategory }
            .filter { nextSummary(for: $0) == nil }
    }

    var firstSelectedSubcategory: ConferenceSubcategory {
        selectedSubcategories.first ?? .ml
    }

    func summary(for conference: Conference) -> MobileDeadlineSummary? {
        nextSummary(for: conference) ?? fallbackSummary(for: conference)
    }

    func summaries(for conference: Conference) -> [MobileDeadlineSummary] {
        conference.deadlines
            .compactMap { deadline in
                summary(for: conference, deadline: deadline)
            }
            .sorted { $0.display.deadlineDate < $1.display.deadlineDate }
    }

    func upcomingSummaries(in subcategory: ConferenceSubcategory) -> [MobileDeadlineSummary] {
        store?.conferences
            .filter { $0.subcategory == subcategory }
            .flatMap(upcomingSummaries(for:))
            .sorted { $0.display.deadlineDate < $1.display.deadlineDate } ?? []
    }

    func isSubcategorySelected(_ subcategory: ConferenceSubcategory) -> Bool {
        selectedSubcategories.contains(subcategory)
    }

    func toggleSubcategory(_ subcategory: ConferenceSubcategory) {
        var updatedSubcategories = selectedSubcategories

        if updatedSubcategories.contains(subcategory) {
            guard updatedSubcategories.count > 1 else {
                return
            }

            updatedSubcategories.removeAll { $0 == subcategory }
        } else {
            updatedSubcategories.append(subcategory)
        }

        selectedSubcategories = ConferenceSubcategory.allCases.filter {
            updatedSubcategories.contains($0)
        }
        saveSelectedSubcategories()
    }

    func selectedCategoryConferences() -> [Conference] {
        selectedSubcategories.flatMap { conferences(in: $0) }
    }

    func selectedCategoryPastConferences() -> [Conference] {
        selectedSubcategories.flatMap { pastConferences(in: $0) }
    }

    private func saveSelectedSubcategories() {
        let rawValues = selectedSubcategories.map(\.rawValue)
        guard !rawValues.isEmpty else {
            return
        }

        defaults.set(rawValues, forKey: Key.selectedSubcategories)
        defaults.set(rawValues[0], forKey: Key.selectedSubcategory)
    }

    func setWidgetBackground(_ background: MobileWidgetBackground) {
        guard widgetAppearance.background != background else {
            return
        }

        widgetAppearance.background = background
        saveWidgetAppearance()
    }

    func setWidgetTextColor(_ textColor: MobileWidgetTextColor) {
        guard widgetAppearance.textColor != textColor else {
            return
        }

        widgetAppearance.textColor = textColor
        saveWidgetAppearance()
    }

    func setWidgetGlassTint(_ color: MobileWidgetRGBColor) {
        guard widgetAppearance.backgroundRGB != color || widgetAppearance.background != .glass else {
            return
        }

        widgetAppearance.backgroundRGB = color
        widgetAppearance.background = .glass
        saveWidgetAppearance()
    }

    func setWidgetCustomTextColor(_ color: MobileWidgetRGBColor) {
        guard widgetAppearance.textRGB != color || widgetAppearance.textColor != .custom else {
            return
        }

        widgetAppearance.textRGB = color
        widgetAppearance.textColor = .custom
        saveWidgetAppearance()
    }

    private func remember(_ message: String, removed: UserDeadline? = nil) {
        lastChange = Change(message: message, main: selectedSource, secondary: secondarySource, removed: removed)
    }

    func undoLastChange() {
        guard let change = lastChange else { return }
        lastChange = nil
        if let removed = change.removed, userDeadlineStore.deadline(id: removed.id) == nil {
            userDeadlineStore.add(removed)
            userDeadlines = userDeadlineStore.deadlines
        }
        selectedSource = change.main
        if let main = change.main { saveSelectedSource(main) } else { clearSelectedSource() }
        secondarySource = change.secondary
        defaults.set(change.secondary.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.secondarySource)
        syncWidgetSnapshot(reload: true)
        Task { await refreshNotificationsIfNeeded() }
    }

    func dismissChange(_ id: UUID) {
        if lastChange?.id == id { lastChange = nil }
    }

    func select(_ source: MobileDeadlineSource) {
        let changed = selectedSource != source
        if changed, let item = summary(for: source) {
            remember("\(text.mainDeadline) · \(item.title) · \(item.deadlineLabel)")
        }
        selectedSource = source
        saveSelectedSource(source)
        if secondarySource == source {
            secondarySource = nil
            defaults.removeObject(forKey: Key.secondarySource)
        }
        syncWidgetSnapshot(reload: true, newSelection: changed ? source : nil)
        Task {
            await refreshNotificationsIfNeeded()
        }
    }

    func isSelected(_ source: MobileDeadlineSource) -> Bool {
        selectedSource == source
    }

    func selectSecondary(_ source: MobileDeadlineSource) {
        guard source != selectedSource,
              let data = try? JSONEncoder().encode(source) else { return }
        let changed = secondarySource != source
        if changed, let item = summary(for: source) {
            remember("\(text.secondaryDeadline) · \(item.title) · \(item.deadlineLabel)")
        }
        secondarySource = source
        defaults.set(data, forKey: Key.secondarySource)
        syncWidgetSnapshot(reload: true, newSelection: changed ? source : nil)
        Task { await refreshNotificationsIfNeeded() }
    }

    func clearSecondarySelection() {
        if secondarySource != nil { remember(text.removeSecondaryDday) }
        secondarySource = nil
        defaults.removeObject(forKey: Key.secondarySource)
        syncWidgetSnapshot(reload: true)
        Task { await refreshNotificationsIfNeeded() }
    }

    func isSecondarySelected(_ source: MobileDeadlineSource) -> Bool {
        secondarySource == source
    }

    static func defaultCustomDeadlineDate(now: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 0, of: now) ?? now
    }

    func addCustomDeadline(
        name: String,
        label: String,
        date: Date,
        timezone: CustomDeadlineTimezone
    ) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let deadline = UserDeadline(
            id: UUID().uuidString,
            name: trimmedName,
            label: trimmedLabel.isEmpty ? "Deadline" : trimmedLabel,
            date: Self.dateFormatter.string(from: date),
            time: Self.timeFormatter.string(from: date),
            timezone: timezone.deadlineTimezoneIdentifier,
            createdAt: Date()
        )

        userDeadlineStore.add(deadline)
        userDeadlines = userDeadlineStore.deadlines
        select(.custom(id: deadline.id))
    }

    func removeCustomDeadline(source: MobileDeadlineSource) {
        guard case .custom(let id) = source else {
            return
        }

        guard let removed = userDeadlineStore.deadline(id: id) else { return }
        remember(text.korean ? "\(removed.name) 삭제됨" : "Deleted \(removed.name)", removed: removed)
        userDeadlineStore.remove(id: id)
        userDeadlines = userDeadlineStore.deadlines
        if selectedSource == source {
            selectedSource = nil
            clearSelectedSource()
        }
        if secondarySource == source {
            secondarySource = nil
            defaults.removeObject(forKey: Key.secondarySource)
        }
        syncWidgetSnapshot(reload: true)
        Task {
            await refreshNotificationsIfNeeded()
        }
    }

    func refreshConferenceData() async {
        guard !isUpdatingData else {
            return
        }
        isUpdatingData = true
        updateMessage = nil

        do {
            store = try await loader.fetchLatestStore()
            errorMessage = nil
            updateMessage = text.updateSucceeded
            syncWidgetSnapshot(reload: true, afterCatalogRefresh: true)
            await refreshNotificationsIfNeeded()
        } catch {
            updateMessage = text.updateFailed(error.localizedDescription)
        }

        isUpdatingData = false
    }

    func display(for deadline: ConferenceDeadline) -> DeadlineDisplay? {
        try? calculator.display(for: deadline)
    }

    func calendarEventDrafts(for summary: MobileDeadlineSummary) -> [MobileCalendarEventDraft] {
        let name: String
        switch summary.source {
        case .conference(let conferenceID, let deadlineID):
            guard let conference = store?.conference(id: conferenceID),
                  let deadline = conference.deadline(id: deadlineID) else { return [] }
            if deadline.type == .conferenceStart || deadline.type == .conferenceEnd {
                return conferencePeriodCalendarEventDrafts(for: conference)
            }
            name = conference.name
        case .custom(let id):
            guard userDeadlines.contains(where: { $0.id == id }) else { return [] }
            name = summary.title
        }

        let title = "\(name) - \(summary.deadlineLabel)"
        guard let draft = deadlineCalendarEventDraft(title: title, summary: summary) else { return [] }
        return [draft]
    }

    func setNotificationsEnabled(_ enabled: Bool) async {
        notificationPreferenceRevision += 1
        notificationRefreshRevision += 1
        let revision = notificationPreferenceRevision
        if enabled {
            let granted = await notificationScheduler.requestAuthorization()
            guard revision == notificationPreferenceRevision else {
                return
            }
            guard granted else {
                notificationsEnabled = false
                defaults.set(false, forKey: Key.notificationsEnabled)
                notificationMessage = text.notificationPermissionDenied
                await notificationScheduler.clearScheduledReminders()
                return
            }

            notificationsEnabled = true
            defaults.set(true, forKey: Key.notificationsEnabled)
            await refreshNotificationsIfNeeded()
        } else {
            notificationsEnabled = false
            defaults.set(false, forKey: Key.notificationsEnabled)
            notificationMessage = text.notificationsDisabled
            await notificationScheduler.clearScheduledReminders()
        }
    }

    func refreshNotificationsIfNeeded() async {
        notificationRefreshRevision += 1
        let revision = notificationRefreshRevision
        guard notificationsEnabled else {
            await notificationScheduler.clearScheduledReminders()
            return
        }

        let allowed = await notificationScheduler.notificationsAllowed()
        guard revision == notificationRefreshRevision, notificationsEnabled else {
            return
        }
        guard allowed else {
            notificationsEnabled = false
            defaults.set(false, forKey: Key.notificationsEnabled)
            notificationMessage = text.notificationPermissionDenied
            await notificationScheduler.clearScheduledReminders()
            return
        }

        let items = notificationScheduleItems()
        guard !items.isEmpty else {
            notificationMessage = text.noNotificationsToSchedule
            await notificationScheduler.clearScheduledReminders()
            return
        }

        do {
            let count = try await notificationScheduler.schedule(
                items: items,
                language: appLanguage
            )
            guard revision == notificationRefreshRevision, notificationsEnabled else {
                return
            }
            notificationMessage = text.notificationsScheduled(count)
        } catch is CancellationError {
            // A newer selection or preference change owns the current schedule.
            return
        } catch {
            guard revision == notificationRefreshRevision, notificationsEnabled else {
                return
            }
            notificationMessage = text.notificationSchedulingFailed(error.localizedDescription)
        }
    }

    private func deadlineCalendarEventDraft(
        title: String,
        summary: MobileDeadlineSummary
    ) -> MobileCalendarEventDraft? {
        let date = summary.display.deadlineDate
        let interval = summary.hasExactTime
            ? DateInterval(start: date, duration: 30 * 60)
            : Calendar.current.dateInterval(of: .day, for: date)
        guard let interval else { return nil }

        return MobileCalendarEventDraft(
            title: title,
            startDate: interval.start,
            endDate: interval.end,
            isAllDay: !summary.hasExactTime,
            notes: calendarNotes(for: summary),
            url: summary.websiteURL
        )
    }

    func conferencePeriodCalendarEventDrafts(for conference: Conference) -> [MobileCalendarEventDraft] {
        let starts = conference.deadlines.filter { $0.type == .conferenceStart }
        let pairs = starts.compactMap { start -> (ConferenceDeadline, ConferenceDeadline)? in
            guard start.id == "conference-start" || start.id.hasSuffix("-conference-start"),
                  let end = conference.deadline(id: start.id.dropLast("start".count) + "end"),
                  end.type == .conferenceEnd else { return nil }
            return (start, end)
        }
        guard let anchor = starts.first ?? conference.deadlines.first(where: { $0.type == .conferenceEnd }) else {
            return []
        }
        let primary = pairs.first { $0.0.id == "conference-start" } ?? pairs.first ?? (anchor, anchor)
        // Main sessions are a subset of the full period, not another venue.
        let periods = [primary] + pairs.filter { $0.0.id != primary.0.id && $0.0.id != "main-conference-start" }
        let notes = [
            conference.fullName,
            conference.location,
            "\(text.conferenceWebsite): \(conference.websiteUrl.absoluteString)"
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")

        return periods.compactMap { start, end in
            guard let firstDay = allDayDate(for: start.date), let lastDay = allDayDate(for: end.date),
                  let exclusiveEnd = Calendar.current.dateInterval(of: .day, for: max(firstDay, lastDay))?.end else {
                return nil
            }
            let venue = periods.count > 1 ? " (\(Self.venueName(from: start.label)))" : ""
            return MobileCalendarEventDraft(
                title: "\(conference.name) - \(text.conferencePeriod)\(venue)",
                startDate: min(firstDay, lastDay),
                endDate: exclusiveEnd,
                isAllDay: true,
                notes: notes,
                url: conference.websiteUrl
            )
        }
    }

    private static func venueName(from label: String) -> String {
        if label.hasPrefix("Conference Start ("), label.hasSuffix(")") {
            return String(label.dropFirst("Conference Start (".count).dropLast())
        }
        for suffix in [" Main Conference Start", " Conference Start", " Satellite Event Start", " Start"]
        where label.hasSuffix(suffix) {
            return String(label.dropLast(suffix.count))
        }
        return label
    }

    private func allDayDate(for rawDate: String) -> Date? {
        let parts = rawDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = .current
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]

        guard components.isValidDate(in: calendar) else {
            return nil
        }

        return components.date
    }

    private func calendarNotes(for summary: MobileDeadlineSummary) -> String {
        var lines = summary.hasExactTime ? [
            "\(text.localTime): \(summary.localDateText)",
            "\(text.sourceTime): \(summary.sourceDateText)"
        ] : [summary.localDateText]

        if let websiteURL = summary.websiteURL {
            lines.append("\(text.conferenceWebsite): \(websiteURL.absoluteString)")
        }

        return lines.joined(separator: "\n")
    }

    private func nextSummary(for conference: Conference) -> MobileDeadlineSummary? {
        upcomingSummaries(for: conference)
            .min { $0.display.deadlineDate < $1.display.deadlineDate }
    }

    private func fallbackSummary(for conference: Conference) -> MobileDeadlineSummary? {
        conference.deadlines
            .compactMap { summary(for: conference, deadline: $0) }
            .max { $0.display.deadlineDate < $1.display.deadlineDate }
    }

    private func upcomingSummaries(for conference: Conference) -> [MobileDeadlineSummary] {
        conference.deadlines
            .compactMap { summary(for: conference, deadline: $0) }
            .filter { $0.display.remainingSeconds > 0 }
    }

    private func summary(
        for conference: Conference,
        deadline: ConferenceDeadline
    ) -> MobileDeadlineSummary? {
        guard let display = try? calculator.display(for: deadline) else {
            return nil
        }

        return MobileDeadlineSummary(
            conference: conference,
            deadline: deadline,
            display: display,
            korean: text.korean
        )
    }

    private func summary(for userDeadline: UserDeadline) -> MobileDeadlineSummary? {
        guard let display = try? calculator.display(for: userDeadline.deadline) else {
            return nil
        }

        return MobileDeadlineSummary(
            userDeadline: userDeadline,
            display: display,
            korean: text.korean
        )
    }

    private func summary(for source: MobileDeadlineSource) -> MobileDeadlineSummary? {
        switch source {
        case .conference(let conferenceID, let deadlineID):
            guard let conference = store?.conference(id: conferenceID),
                  let deadline = conference.deadline(id: deadlineID) else {
                return nil
            }

            return summary(for: conference, deadline: deadline)
        case .custom(let id):
            guard let userDeadline = userDeadlines.first(where: { $0.id == id }) else {
                return nil
            }

            return summary(for: userDeadline)
        }
    }

    private func saveWidgetAppearance() {
        widgetSnapshotStore.saveAppearance(widgetAppearance)
        pendingAppearanceReload?.cancel()
        pendingAppearanceReload = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            self?.flushWidgetAppearanceReload()
        }
    }

    func flushWidgetAppearanceReload() {
        guard pendingAppearanceReload != nil else { return }
        reloadWidgetsNow()
    }

    private func reloadWidgetsNow() {
        pendingAppearanceReload?.cancel()
        pendingAppearanceReload = nil
        reloadWidgets()
    }

    static func shouldClearWatchSelection(
        source: MobileDeadlineSource?, store: ConferenceStore?, afterCatalogRefresh: Bool
    ) -> Bool {
        switch source {
        case nil:
            return true
        case .conference(let conferenceID, let deadlineID):
            guard afterCatalogRefresh, let store else { return false }
            return store.conference(id: conferenceID)?.deadline(id: deadlineID) == nil
        case .custom:
            return false
        }
    }

    private func syncWidgetSnapshot(
        reload: Bool = false,
        afterCatalogRefresh: Bool = false,
        newSelection: MobileDeadlineSource? = nil
    ) {
        var previousMain = widgetSnapshotStore.load()
        var previousSecondary = widgetSnapshotStore.loadSecondary()
        #if os(iOS)
        let previousWatch = WatchDeadlineStore().load()
        previousMain = previousMain ?? previousWatch?.snapshot
        previousSecondary = previousSecondary ?? previousWatch?.secondarySnapshot
        #endif

        func snapshot(
            source: MobileDeadlineSource?, summary: MobileDeadlineSummary?,
            previous: MobileWidgetDeadlineSnapshot?
        ) -> MobileWidgetDeadlineSnapshot? {
            if let summary { return summary.widgetSnapshot }
            // Preserve an unavailable selection, but never reuse another selection's cached display.
            guard source != newSelection,
                  !Self.shouldClearWatchSelection(
                    source: source, store: store, afterCatalogRefresh: afterCatalogRefresh
                  ) else { return nil }
            return previous
        }

        let main = snapshot(source: selectedSource, summary: selectedSummary, previous: previousMain)
        let secondary = snapshot(
            source: secondarySource, summary: secondarySummary, previous: previousSecondary
        )
        if let main { widgetSnapshotStore.save(main) }
        else { widgetSnapshotStore.clear() }
        if let secondary { widgetSnapshotStore.saveSecondary(secondary) }
        else { widgetSnapshotStore.clearSecondary() }
        #if os(iOS)
        WatchDeadlineConnectivity.shared.publish(
            snapshot: main, secondarySnapshot: secondary, usesKorean: text.korean
        )
        #endif

        if reload { reloadWidgetsNow() }
    }

    private func notificationScheduleItems() -> [MobileNotificationScheduleItem] {
        var seenIDs = Set<String>()
        let summaries = ([selectedSummary, secondarySummary].compactMap { $0 } + customDeadlineSummaries)
            .filter { $0.display.remainingSeconds > 0 }

        return summaries.compactMap { summary in
            guard seenIDs.insert(summary.id).inserted else {
                return nil
            }

            return MobileNotificationScheduleItem(
                id: summary.id,
                title: summary.title,
                deadlineLabel: summary.deadlineLabel,
                deadlineDate: summary.display.deadlineDate
            )
        }
    }

    private func saveSelectedSource(_ source: MobileDeadlineSource) {
        defaults.set(source.storageKind, forKey: Key.selectedSourceKind)
        switch source {
        case .conference(let conferenceID, let deadlineID):
            defaults.set(conferenceID, forKey: Key.selectedConferenceID)
            defaults.set(deadlineID, forKey: Key.selectedDeadlineID)
            defaults.removeObject(forKey: Key.selectedCustomDeadlineID)
        case .custom(let id):
            defaults.set(id, forKey: Key.selectedCustomDeadlineID)
            defaults.removeObject(forKey: Key.selectedConferenceID)
            defaults.removeObject(forKey: Key.selectedDeadlineID)
        }
    }

    private func clearSelectedSource() {
        defaults.removeObject(forKey: Key.selectedSourceKind)
        defaults.removeObject(forKey: Key.selectedConferenceID)
        defaults.removeObject(forKey: Key.selectedDeadlineID)
        defaults.removeObject(forKey: Key.selectedCustomDeadlineID)
    }

    private static func loadSelectedSource(defaults: UserDefaults) -> MobileDeadlineSource? {
        switch defaults.string(forKey: Key.selectedSourceKind) {
        case "conference":
            guard let conferenceID = defaults.string(forKey: Key.selectedConferenceID),
                  let deadlineID = defaults.string(forKey: Key.selectedDeadlineID) else {
                return nil
            }

            return .conference(conferenceID: conferenceID, deadlineID: deadlineID)
        case "custom":
            guard let id = defaults.string(forKey: Key.selectedCustomDeadlineID) else {
                return nil
            }

            return .custom(id: id)
        default:
            return nil
        }
    }

    private static func loadSelectedSubcategories(defaults: UserDefaults) -> [ConferenceSubcategory] {
        if let rawValues = defaults.stringArray(forKey: Key.selectedSubcategories) {
            let selected = ConferenceSubcategory.allCases.filter { rawValues.contains($0.rawValue) }
            if !selected.isEmpty {
                return selected
            }
        }

        if let rawValue = defaults.string(forKey: Key.selectedSubcategory),
           let subcategory = ConferenceSubcategory(rawValue: rawValue) {
            return [subcategory]
        }

        return [.ml]
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
