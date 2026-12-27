import DdayCore
import Foundation
import UserNotifications

@MainActor
private final class AsyncGate {
    private var suspended: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    func suspend() async {
        await withCheckedContinuation { continuation in
            suspended = continuation
            observer?.resume()
            observer = nil
        }
    }

    func waitUntilSuspended() async {
        guard suspended == nil else { return }
        await withCheckedContinuation { observer = $0 }
    }

    func resume() {
        suspended?.resume()
        suspended = nil
    }
}

@MainActor
private final class MockNotificationCenter: MobileNotificationCenter {
    var requests: [String: UNNotificationRequest] = [:]
    var addGate: AsyncGate?
    var authorizationGate: AsyncGate?
    var permissionGate: AsyncGate?

    func requestAuthorization() async throws -> Bool {
        if let gate = authorizationGate {
            authorizationGate = nil
            await gate.suspend()
        }
        return true
    }

    func notificationsAllowed() async -> Bool {
        if let gate = permissionGate {
            permissionGate = nil
            await gate.suspend()
        }
        return true
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        Array(requests.values)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        for identifier in identifiers {
            requests.removeValue(forKey: identifier)
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        if let gate = addGate {
            addGate = nil
            await gate.suspend()
        }
        requests[request.identifier] = request
    }
}

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

@main
@MainActor
private enum MobileChecks {
    static func main() async throws {
        try await checkReminderDatesAndCopy()
        try await checkEarlyDeadline()
        try await checkSchedulingBudget()
        try await checkClearDuringAdd()
        try await checkReplacementDuringAdd()
        try await checkScheduleClearSchedule()
        try await checkDisableDuringAuthorization()
        try await checkDisableDuringPermissionCheck()
        try await checkDisabledModelClearsPendingReminders()
        try checkCustomDeadlineDefault()
        try checkCustomWallTime()
        try await checkCustomEdits()
        try await checkCustomValidation()
        try checkCustomDeadlineSurvivesCatalogFailure()
        try await checkWatchSelectionSurvivesCatalogFailure()
        try await checkWatchClearsWithoutSelection()
        try await checkWatchClearsDeletedCustomSelection()
        try checkWatchClearsOnlyAfterConfirmedCatalogRemoval()
        try await checkLegacyMainSelectionAndSecondaryPersistence()
        try await checkSecondarySelectionDoesNotReplaceMain()
        try await checkDualSnapshotsAndIndependentRemoval()
        try checkBothSnapshotsSurviveCatalogFailure()
        try await checkDualSelectionRemindersAreDeduplicated()
        try await checkSnapshotTimePrecision()
        try await checkConferenceSearch()
        try await checkConferencePeriods()
        try await checkWidgetReloads()
        print("PASS: 27 mobile regression checks")
    }

    private static func expect(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw CheckFailure(description: message) }
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private static func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    private static func item(_ id: String = "example", deadline: Date) -> MobileNotificationScheduleItem {
        MobileNotificationScheduleItem(
            id: id,
            title: "Example",
            deadlineLabel: "Paper",
            deadlineDate: deadline
        )
    }

    private static func checkReminderDatesAndCopy() async throws {
        let center = MockNotificationCenter()
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let deadline = date("2030-09-20T18:00:00+09:00")
        let now = date("2030-08-01T12:00:00+09:00")
        let count = try await scheduler.schedule(items: [item(deadline: deadline)], language: .english, now: now)
        try expect(count == 4, "All four future reminder windows should be scheduled")
        let sevenDays = center.requests["dday-reminder-example-7d"]!
        try expect(sevenDays.content.title == "Example D-7", "Reminder title must use delivery day, not scheduling day")
        try expect(sevenDays.content.body == "Paper is in 7 days.", "English copy should match the reminder date")
        let trigger = sevenDays.trigger as! UNCalendarNotificationTrigger
        try expect(trigger.dateComponents.timeZone == calendar.timeZone, "Reminder should preserve its computed time zone")
        try expect(trigger.dateComponents.date == date("2030-09-13T09:00:00+09:00"), "Seven day reminder should fire at local 09:00")

        _ = try await scheduler.schedule(items: [item(deadline: deadline)], language: .korean, now: now)
        try expect(center.requests["dday-reminder-example-1d"]?.content.body == "Paper까지 1일 남았습니다.", "Korean copy should use delivery day")
        _ = try await scheduler.schedule(items: [item(deadline: deadline)], language: .english, now: deadline)
        try expect(center.requests.isEmpty, "Expired reminders must not be scheduled")
    }

    private static func checkEarlyDeadline() async throws {
        let center = MockNotificationCenter()
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let deadline = date("2030-09-20T00:30:00+09:00")
        _ = try await scheduler.schedule(
            items: [item(deadline: deadline)], language: .english,
            now: date("2030-09-01T00:00:00+09:00")
        )
        let reminder = center.requests["dday-reminder-example-day"]!
        let trigger = reminder.trigger as! UNCalendarNotificationTrigger
        try expect(trigger.dateComponents.date == date("2030-09-19T23:30:00+09:00"), "Early deadlines need a reminder one hour before")
        try expect(reminder.content.title == "Example D-1", "A reminder on the preceding date must not say D-Day")
        try expect(reminder.content.body == "Paper is in 1 day.", "Copy must not say today when the deadline is tomorrow")
    }

    private static func checkSchedulingBudget() async throws {
        let center = MockNotificationCenter()
        let other = UNNotificationRequest(identifier: "other-feature", content: UNMutableNotificationContent(), trigger: nil)
        center.requests[other.identifier] = other
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let items = (0..<30).reversed().map {
            item("deadline-\($0)", deadline: date("2030-09-20T18:00:00+09:00").addingTimeInterval(Double($0) * 86400))
        }
        let count = try await scheduler.schedule(items: items, language: .english, now: date("2030-08-01T00:00:00Z"))
        try expect(count == 63 && center.requests.count == 64, "The conservative budget must preserve other app requests")
        try expect(center.requests[other.identifier] != nil, "Other features' requests must remain scheduled")
        try expect(center.requests["dday-reminder-deadline-0-7d"] != nil, "Nearest reminders must take priority over input order")
        try expect(center.requests["dday-reminder-deadline-29-day"] == nil, "Farthest reminders should be deferred")
        await scheduler.clearScheduledReminders()
        try expect(center.requests.keys.sorted() == [other.identifier], "Disabling reminders must preserve other app requests")
    }

    private static func checkClearDuringAdd() async throws {
        let center = MockNotificationCenter()
        let gate = AsyncGate()
        center.addGate = gate
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let initial = Task {
            try await scheduler.schedule(items: [item(deadline: date("2030-09-20T18:00:00+09:00"))], language: .english, now: date("2030-08-01T00:00:00Z"))
        }
        await gate.waitUntilSuspended()
        Task { gate.resume() }
        await scheduler.clearScheduledReminders()
        _ = try? await initial.value
        try expect(center.requests.isEmpty, "An in-flight add must not restore reminders after disabling")
    }

    private static func checkReplacementDuringAdd() async throws {
        let center = MockNotificationCenter()
        let gate = AsyncGate()
        center.addGate = gate
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let deadline = date("2030-09-20T18:00:00+09:00")
        let initial = Task {
            try await scheduler.schedule(items: [item("old", deadline: deadline)], language: .english, now: date("2030-08-01T00:00:00Z"))
        }
        await gate.waitUntilSuspended()
        Task { gate.resume() }
        let count = try await scheduler.schedule(items: [item("new", deadline: deadline)], language: .korean, now: date("2030-08-01T00:00:00Z"))
        _ = try? await initial.value
        try expect(count == 4 && center.requests.count == 4, "Replacement must contain only its own reminders")
        try expect(center.requests.keys.allSatisfy { $0.hasPrefix("dday-reminder-new-") }, "A stale selection must not reappear")
    }

    private static func checkScheduleClearSchedule() async throws {
        let center = MockNotificationCenter()
        let gate = AsyncGate()
        center.addGate = gate
        let scheduler = MobileNotificationScheduler(center: center, calendar: calendar)
        let deadline = date("2030-09-20T18:00:00+09:00")
        let initial = Task {
            try await scheduler.schedule(items: [item("old", deadline: deadline)], language: .english, now: date("2030-08-01T00:00:00Z"))
        }
        await gate.waitUntilSuspended()
        let latest = Task {
            gate.resume()
            return try await scheduler.schedule(items: [item("new", deadline: deadline)], language: .english, now: date("2030-08-01T00:00:00Z"))
        }
        await scheduler.clearScheduledReminders()
        let count = try await latest.value
        _ = try? await initial.value
        try expect(count == 4 && center.requests.keys.allSatisfy { $0.hasPrefix("dday-reminder-new-") }, "Re-enabling after clear must retain the new schedule")
    }

    private static func withModel(
        center: MockNotificationCenter,
        body: @MainActor (MobileAppModel, UserDefaults) async throws -> Void
    ) async throws {
        let suite = "DdayMobileChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MobileAppModel(
            settingsStore: SettingsStore(defaults: defaults),
            userDeadlineStore: UserDeadlineStore(defaults: defaults),
            widgetSnapshotStore: MobileWidgetSnapshotStore(defaults: defaults),
            notificationScheduler: MobileNotificationScheduler(center: center, calendar: calendar),
            defaults: defaults
        )
        try await body(model, defaults)
    }

    private static func checkWidgetReloads() async throws {
        let suite = "DdayWidgetReload.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let snapshots = MobileWidgetSnapshotStore(defaults: defaults)
        var reloads = 0
        let model = MobileAppModel(
            settingsStore: SettingsStore(defaults: defaults), userDeadlineStore: UserDeadlineStore(defaults: defaults),
            widgetSnapshotStore: snapshots, notificationScheduler: MobileNotificationScheduler(center: MockNotificationCenter()),
            defaults: defaults, reloadWidgets: { reloads += 1 }
        )
        model.setWidgetBackground(.navy)
        try expect(snapshots.loadAppearance().background == .navy && reloads == 0, "Save before requesting a reload")
        model.setWidgetBackground(.black)
        model.setWidgetBackground(.white)
        try expect(snapshots.loadAppearance().background == .white && reloads == 0, "Coalesce rapid changes")
        try await Task.sleep(for: .milliseconds(700))
        try expect(reloads == 1, "A burst triggers one reload")
        model.setWidgetBackground(.navy)
        model.flushWidgetAppearanceReload()
        model.flushWidgetAppearanceReload()
        try expect(reloads == 2, "Background flush is immediate and idempotent")
        try await Task.sleep(for: .milliseconds(600))
        try expect(reloads == 2, "Flushed task must not fire twice")
    }

    private static func checkDisableDuringAuthorization() async throws {
        let center = MockNotificationCenter()
        let gate = AsyncGate()
        center.authorizationGate = gate
        try await withModel(center: center) { model, defaults in
            let enable = Task { await model.setNotificationsEnabled(true) }
            await gate.waitUntilSuspended()
            await model.setNotificationsEnabled(false)
            gate.resume()
            await enable.value
            try expect(!model.notificationsEnabled && !defaults.bool(forKey: "mobileNotificationsEnabled"), "Late authorization must not reverse a newer disable")
            try expect(center.requests.isEmpty, "Late authorization must not schedule disabled reminders")
        }
    }

    private static func checkDisableDuringPermissionCheck() async throws {
        let center = MockNotificationCenter()
        let gate = AsyncGate()
        center.permissionGate = gate
        try await withModel(center: center) { model, defaults in
            let enable = Task { await model.setNotificationsEnabled(true) }
            await gate.waitUntilSuspended()
            await model.setNotificationsEnabled(false)
            gate.resume()
            await enable.value
            try expect(!model.notificationsEnabled && !defaults.bool(forKey: "mobileNotificationsEnabled"), "Late permission checks must preserve the latest preference")
            try expect(model.notificationMessage == model.text.notificationsDisabled, "Stale refresh must not replace the disabled status")
        }
    }

    private static func checkCustomDeadlineDefault() throws {
        let now = date("2030-09-20T00:05:02+09:00")
        var initial = CustomDeadlineDraft(now: now, localZone: calendar.timeZone)
        try expect(initial.value.time == "23:59" && initial.value.date == "2030-09-20" && initial.timezone == "AoE",
                   "A new deadline defaults to 23:59 AoE on the device's current day")
        initial.timezone = calendar.timeZone.identifier
        try expect(initial.display?.deadlineDate == date("2030-09-20T23:59:00+09:00"), "New deadlines should start at 23:59 today")

        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        let spring = date("2027-03-14T00:05:00-08:00")
        var adjusted = CustomDeadlineDraft(now: spring, localZone: pacific)
        adjusted.timezone = pacific.identifier
        try expect(adjusted.display?.deadlineDate == date("2027-03-14T23:59:00-07:00"), "Keep 23:59 across a DST change")
    }

    private static func checkCustomWallTime() throws {
        var draft = CustomDeadlineDraft()
        draft.name = "Submission"
        draft.wallTime = date("2030-09-21T23:59:00Z")
        let seoul = date("2030-09-22T20:59:00+09:00")
        try expect(draft.display?.deadlineDate == seoul, "AoE preview must show the next day in Korea")
        draft.timezone = "UTC"
        try expect(draft.display?.deadlineDate == date("2030-09-22T08:59:00+09:00"), "UTC conversion must preserve picker numbers")
        draft.timezone = "America/Los_Angeles"
        draft.wallTime = date("2027-03-14T02:30:00Z")
        try expect(!draft.canSave && draft.display == nil, "A DST gap must not roll forward or display a false preview")
        draft.timezone = "Asia/Tokyo"
        try expect(draft.canSave && draft.display?.deadlineDate == date("2027-03-14T02:30:00+09:00"),
                   "A valid time in the source zone must not depend on the device's DST")
    }

    private static func checkCustomEdits() async throws {
        let center = MockNotificationCenter()
        try await withModel(center: center) { model, defaults in
            seedCustomPair(defaults: defaults)
            model.load()
            let first = MobileDeadlineSource.custom(id: "first")
            let second = MobileDeadlineSource.custom(id: "second")
            model.select(first)
            model.selectSecondary(second)
            await model.setNotificationsEnabled(true)
            let stored = UserDeadlineStore(defaults: defaults)
            let snapshots = MobileWidgetSnapshotStore(defaults: defaults)
            let original = stored.deadline(id: "second")!
            var draft = CustomDeadlineDraft(editing: original)!
            try expect(draft.value == original, "Opening a deadline for editing must preserve its original wall time")
            draft.name = " Revised "
            draft.wallTime = date("2030-10-21T23:59:00Z")
            draft.timezone = "AoE"
            draft.url = " https://example.org/draft "
            draft.note = " Private draft "
            try expect(model.saveCustomDeadline(draft), "Edit must save")
            let saved = stored.deadline(id: "second")!
            try expect(saved.name == "Revised" && saved.createdAt == original.createdAt && stored.deadlines.count == 2,
                       "Editing must retain original ID and insertion order")
            try expect(saved.url?.absoluteString == "https://example.org/draft" && saved.note == "Private draft",
                       "Trim and persist URL and note")
            try expect(model.selectedSource == first && model.secondarySource == second &&
                       snapshots.load()?.title == "First deadline" && snapshots.loadSecondary()?.title == "Revised",
                       "Editing the secondary must refresh it without selecting it as main")
            let due = date("2030-10-22T20:59:00+09:00")
            try expect(snapshots.loadSecondary()?.deadlineDate == due, "The preview and saved widget instant must agree")
            let exported = model.calendarEventDrafts(for: model.secondarySummary!).first
            try expect(exported?.notes?.contains("Private draft") == false && exported?.url == nil,
                       "Personal notes and links must stay private to the app")
            await model.refreshNotificationsIfNeeded()
            let reminder = center.requests["dday-reminder-custom-second-day"]
            let trigger = reminder?.trigger as? UNCalendarNotificationTrigger
            try expect(trigger?.dateComponents.date == date("2030-10-22T09:00:00+09:00") && center.requests.count == 8,
                       "Edits must reschedule existing reminders without duplicates")
            var main = CustomDeadlineDraft(editing: stored.deadline(id: "first")!)!
            main.hasTime = false
            try expect(model.saveCustomDeadline(main) && snapshots.load()?.hasExactTime == false,
                       "An edited date-only main deadline must retain the selected slot and lose its countdown")
            let reopened = CustomDeadlineDraft(editing: stored.deadline(id: "first")!)!
            try expect(!reopened.hasTime && reopened.value.time == nil && reopened.value.date == "2030-09-20",
                       "Reopening and saving a date-only deadline cannot invent 23:59")
            let restored = restoredModel(defaults: defaults)
            try expect(restored.selectedSource == first && restored.secondarySource == second &&
                       restored.secondarySummary?.userDeadline == saved, "Restore edited data and both selections after relaunch")
        }
    }

    private static func checkCustomValidation() async throws {
        try await withModel(center: MockNotificationCenter()) { model, _ in
            var draft = CustomDeadlineDraft()
            draft.name = "  "
            try expect(!model.saveCustomDeadline(draft), "Reject a blank name")
            draft.name = "Untimed"
            draft.url = "file:///tmp/example"
            try expect(!model.saveCustomDeadline(draft) && model.userDeadlines.isEmpty, "Reject non-web links")
            draft.url = ""
            draft.hasTime = false
            draft.timezone = "Bad/Zone"
            try expect(!model.saveCustomDeadline(draft), "An untimed deadline must still have a valid zone")
            draft.timezone = "UTC"
            try expect(model.saveCustomDeadline(draft) && model.selectedSummary?.hasExactTime == false,
                       "A valid new date-only deadline must become main")
            var extended = CustomDeadlineDraft(editing: model.userDeadlines[0])!
            extended.name = String(repeating: "마감", count: 3_000)
            extended.label = extended.name
            try expect(model.saveCustomDeadline(extended) && model.selectedSummary?.title == extended.name,
                       "Never truncate saved names to fit displays")
            let snapshot = model.selectedSummary!.widgetSnapshot
            let payload = try JSONEncoder().encode(snapshot)
            try expect(snapshot.title.count <= 4_096 && snapshot.deadlineLabel.count <= 4_096 && payload.count < 30_000,
                       "Long names and labels must leave room for a second Watch slot")
            var stale = CustomDeadlineDraft(editing: model.userDeadlines[0])!
            stale.name = "Outdated edit"
            model.removeCustomDeadline(source: .custom(id: stale.id))
            try expect(!model.saveCustomDeadline(stale) && model.userDeadlines.isEmpty && model.selectedSource == nil,
                       "A stale edit must not recreate a deleted deadline")
        }
    }

    private static func checkCustomDeadlineSurvivesCatalogFailure() throws {
        let suite = "DdayMobileChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deadlineStore = UserDeadlineStore(defaults: defaults)
        deadlineStore.add(UserDeadline(id: "saved", name: "Saved deadline", label: "Paper", date: "2030-09-20", time: "18:00", timezone: "Asia/Seoul", createdAt: Date()))
        defaults.set("custom", forKey: "mobileSelectedSourceKind")
        defaults.set("saved", forKey: "mobileSelectedCustomDeadlineID")
        let widgetStore = MobileWidgetSnapshotStore(defaults: defaults)
        let model = MobileAppModel(
            settingsStore: SettingsStore(defaults: defaults),
            userDeadlineStore: deadlineStore,
            widgetSnapshotStore: widgetStore,
            notificationScheduler: MobileNotificationScheduler(center: MockNotificationCenter()),
            defaults: defaults
        )
        try expect(model.errorMessage != nil, "This test executable intentionally has no bundled conference catalog")
        try expect(model.userDeadlines.count == 1 && model.featuredSummary?.title == "Saved deadline", "Catalog failure must not hide saved custom deadlines")
        try expect(widgetStore.load()?.title == "Saved deadline", "Custom widget snapshot must survive catalog failure")
        try expect(!MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "An existing custom selection must not clear the Watch during catalog failure")
    }

    private static func checkWatchSelectionSurvivesCatalogFailure() async throws {
        try await withModel(center: MockNotificationCenter()) { model, defaults in
            let selected = MobileDeadlineSource.conference(conferenceID: "saved-conference", deadlineID: "saved-deadline")
            model.select(selected)
            model.load()
            try expect(model.store == nil && model.errorMessage != nil, "The executable must exercise the unavailable catalog path")
            try expect(model.selectedSummary == nil && model.selectedSource == selected, "Catalog failure must retain the unresolved selection")
            try expect(!MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "A temporary catalog load failure must preserve the Watch's cached deadline")
            try expect(defaults.string(forKey: "mobileSelectedConferenceID") == "saved-conference", "Catalog failure must preserve the persisted selection for recovery")
        }
    }

    private static func checkWatchClearsWithoutSelection() async throws {
        try await withModel(center: MockNotificationCenter()) { model, _ in
            try expect(model.selectedSource == nil && MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "No selected deadline must explicitly clear any old Watch state")
        }
    }

    private static func checkWatchClearsDeletedCustomSelection() async throws {
        try await withModel(center: MockNotificationCenter()) { model, defaults in
            var draft = CustomDeadlineDraft()
            draft.name = "Saved custom"
            draft.label = "Paper"
            draft.wallTime = date("2030-09-20T18:00:00Z")
            draft.timezone = TimeZone.current.identifier
            try expect(model.saveCustomDeadline(draft), "Adding a local deadline must succeed")
            guard let selected = model.selectedSource else {
                throw CheckFailure(description: "Adding a custom deadline must select it")
            }
            try expect(model.selectedSummary != nil && !MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "A selected custom deadline must remain visible on Watch")
            model.removeCustomDeadline(source: selected)
            try expect(model.userDeadlines.isEmpty && model.selectedSource == nil, "Deleting the selected custom deadline must remove its selection")
            try expect(MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "Deleting the selected custom deadline must clear Watch state")
            try expect(defaults.string(forKey: "mobileSelectedCustomDeadlineID") == nil, "A deleted selection must not return after restart")
            model.select(selected)
            try expect(model.selectedSummary == nil && !MobileAppModel.shouldClearWatchSelection(source: model.selectedSource, store: model.store, afterCatalogRefresh: false), "A temporarily unreadable custom selection must preserve Watch state until explicitly deleted")
        }
    }

    private static func checkWatchClearsOnlyAfterConfirmedCatalogRemoval() throws {
        let deadline = ConferenceDeadline(
            id: "paper", label: "Paper", date: "2030-09-20", time: "18:00",
            timezone: "Asia/Seoul", type: .submission, isPrimary: true
        )
        let conference = Conference(
            id: "naacl", name: "NAACL", fullName: "NAACL", year: 2030,
            field: ["NLP"], subcategory: .nlp, location: "Online",
            websiteUrl: URL(string: "https://example.invalid")!,
            sourceUrl: URL(string: "https://example.invalid/dates")!,
            sourceCheckedAt: "2030-09-01", timezone: "Asia/Seoul", deadlines: [deadline]
        )
        let store = ConferenceStore(conferences: [conference])
        let selected = MobileDeadlineSource.conference(conferenceID: "naacl", deadlineID: "paper")
        try expect(!MobileAppModel.shouldClearWatchSelection(source: selected, store: store, afterCatalogRefresh: true), "A successful refresh must retain a selection still present in the catalog")
        for missing in [
            MobileDeadlineSource.conference(conferenceID: "removed-conference", deadlineID: "paper"),
            MobileDeadlineSource.conference(conferenceID: "naacl", deadlineID: "removed-deadline")
        ] {
            try expect(!MobileAppModel.shouldClearWatchSelection(source: missing, store: nil, afterCatalogRefresh: true), "An unavailable catalog must never confirm a selected deadline's removal")
            try expect(!MobileAppModel.shouldClearWatchSelection(source: missing, store: store, afterCatalogRefresh: false), "An older bundled catalog must not erase a selection downloaded later")
            try expect(MobileAppModel.shouldClearWatchSelection(source: missing, store: store, afterCatalogRefresh: true), "A successful catalog refresh must clear a confirmed missing conference or deadline")
        }
    }

    private static func restoredModel(
        defaults: UserDefaults, center: MockNotificationCenter = MockNotificationCenter()
    ) -> MobileAppModel {
        MobileAppModel(
            settingsStore: SettingsStore(defaults: defaults),
            userDeadlineStore: UserDeadlineStore(defaults: defaults),
            widgetSnapshotStore: MobileWidgetSnapshotStore(defaults: defaults),
            notificationScheduler: MobileNotificationScheduler(center: center, calendar: calendar),
            defaults: defaults
        )
    }

    private static func checkLegacyMainSelectionAndSecondaryPersistence() async throws {
        try await withModel(center: MockNotificationCenter()) { _, defaults in
            let main = MobileDeadlineSource.conference(conferenceID: "acl", deadlineID: "paper")
            let secondary = MobileDeadlineSource.conference(conferenceID: "icml", deadlineID: "abstract")
            defaults.set("conference", forKey: "mobileSelectedSourceKind")
            defaults.set("acl", forKey: "mobileSelectedConferenceID")
            defaults.set("paper", forKey: "mobileSelectedDeadlineID")
            let legacy = restoredModel(defaults: defaults)
            try expect(legacy.selectedSource == main && legacy.secondarySource == nil, "Upgrading old single-selection preferences must keep the exact main deadline and leave secondary empty")

            legacy.selectSecondary(secondary)
            let restored = restoredModel(defaults: defaults)
            try expect(restored.selectedSource == main && restored.secondarySource == secondary, "Restart must restore both exact conference and deadline IDs without promoting the secondary")
            try expect(defaults.string(forKey: "mobileSelectedConferenceID") == "acl" && defaults.string(forKey: "mobileSelectedDeadlineID") == "paper", "Saving the secondary must not modify the legacy main keys")

            restored.clearSecondarySelection()
            let cleared = restoredModel(defaults: defaults)
            try expect(cleared.selectedSource == main && cleared.secondarySource == nil, "A removed secondary must remain removed after restart while the main persists")
            defaults.set(Data("invalid".utf8), forKey: "mobileSecondarySource")
            let malformed = restoredModel(defaults: defaults)
            try expect(malformed.selectedSource == main && malformed.secondarySource == nil, "Malformed secondary preferences must not damage the main selection")
        }
    }

    private static func checkSecondarySelectionDoesNotReplaceMain() async throws {
        try await withModel(center: MockNotificationCenter()) { model, _ in
            let main = MobileDeadlineSource.conference(conferenceID: "acl", deadlineID: "paper")
            let secondary = MobileDeadlineSource.conference(conferenceID: "icml", deadlineID: "abstract")
            let replacement = MobileDeadlineSource.conference(conferenceID: "icml", deadlineID: "paper")
            model.select(main)
            model.selectSecondary(secondary)
            model.selectSecondary(replacement)
            try expect(model.selectedSource == main && model.isSecondarySelected(replacement), "Replacing only the second deadline must leave the main selection untouched")
            model.selectSecondary(main)
            try expect(model.selectedSource == main && model.secondarySource == replacement, "Choosing the main deadline as secondary must not create a duplicate or erase the existing secondary")
            model.select(replacement)
            try expect(model.selectedSource == replacement && model.secondarySource == nil, "Explicitly making the secondary the main must remove the duplicate secondary without swapping slots")
        }
    }

    private static func seedCustomPair(defaults: UserDefaults) {
        let store = UserDeadlineStore(defaults: defaults)
        store.add(UserDeadline(id: "first", name: "First deadline", label: "Paper", date: "2030-09-20", time: "18:00", timezone: "Asia/Seoul", createdAt: date("2026-01-01T00:00:00Z")))
        store.add(UserDeadline(id: "second", name: "Second deadline", label: "Abstract", date: "2030-09-25", time: "18:00", timezone: "Asia/Seoul", createdAt: date("2026-01-02T00:00:00Z")))
    }

    private static func checkConferenceSearch() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let store = try ConferenceStore.load(from: root.appendingPathComponent("../../../data/conferences.json"))
        guard let acl = store.conference(id: "acl-2027") else { throw CheckFailure(description: "Missing ACL") }
        try await withModel(center: MockNotificationCenter()) { model, _ in
            if !model.isSubcategorySelected(.ml) { model.toggleSubcategory(.ml) }
            if model.isSubcategorySelected(.nlp) { model.toggleSubcategory(.nlp) }
            let query = ConferenceQuery("Kyoto ACL 2027년", filter: .papers)
            try expect(model.categories(for: query).contains(.nlp), "Search must reach unselected fields")
            let matches = model.summaries(for: acl, matching: query)
            try expect(matches.count == 1 && matches.first?.source == .conference(conferenceID: "acl-2027", deadlineID: "arr-submission"),
                       "The paper list must exclude commitments and decisions")
            try expect(!model.categories(for: ConferenceQuery()).contains(.nlp), "Clear search to restore selected fields")
        }
    }

    private static func checkConferencePeriods() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let store = try ConferenceStore.load(from: root.appendingPathComponent("../../../data/conferences.json"))
        try await withModel(center: MockNotificationCenter()) { model, _ in
            let date = DateFormatter()
            date.locale = Locale(identifier: "en_US_POSIX")
            date.dateFormat = "yyyy-MM-dd"
            // Each interval ends at midnight on the first day outside the conference.
            let cases: [(String, [(String, String, String)])] = [
                ("icml-2027", [("", "2027-07-31", "2027-08-07")]),
                ("mlsys-2027", [("", "2027-06-21", "2027-06-26")]),
                ("iclr-2026", [("", "2026-04-23", "2026-04-24")]),
                ("acl-2027", [("", "2027-08-20", "2027-08-23")]),
                ("ijcai-2027", [("Kyoto", "2027-08-07", "2027-08-14"),
                                ("Hengqin", "2027-08-15", "2027-08-18")]),
                ("neurips-2026", [("Sydney", "2026-12-08", "2026-12-11"),
                                  ("Atlanta", "2026-12-09", "2026-12-12"),
                                  ("Paris", "2026-12-09", "2026-12-12")])
            ]
            for (id, expected) in cases {
                guard let conference = store.conference(id: id) else { throw CheckFailure(description: "Missing \(id)") }
                let drafts = model.conferencePeriodCalendarEventDrafts(for: conference)
                try expect(drafts.count == expected.count, "\(id) must offer one choice per venue")
                for (draft, (venue, start, end)) in zip(drafts, expected) {
                    let suffix = venue.isEmpty ? "" : " (\(venue))"
                    try expect(draft.title == "\(conference.name) - \(model.text.conferencePeriod)\(suffix)",
                               "\(id) needs the selected venue in its title")
                    try expect(draft.isAllDay && draft.startDate == date.date(from: start) && draft.endDate == date.date(from: end),
                               "\(id) must export [\(start), \(end)), got \(draft)")
                }
            }
        }
    }

    private static func checkSnapshotTimePrecision() async throws {
        try await withModel(center: MockNotificationCenter()) { model, defaults in
            let store = UserDeadlineStore(defaults: defaults)
            for (id, time) in [("exact", "23:59"), ("date-only", nil)] {
                store.add(UserDeadline(id: id, name: id, label: "Paper", date: "2030-09-20",
                                       time: time, timezone: "Asia/Seoul", createdAt: Date()))
            }
            model.load()
            model.select(.custom(id: "exact"))
            model.selectSecondary(.custom(id: "date-only"))
            let snapshots = MobileWidgetSnapshotStore(defaults: defaults)
            try expect(snapshots.load()?.hasExactTime == true && snapshots.loadSecondary()?.hasExactTime == false,
                       "A date-only deadline must stay distinct from an explicit 23:59 time")
            try expect(snapshots.load()?.sourceDayEnd == nil &&
                       snapshots.loadSecondary()?.sourceDayEnd == date("2030-09-21T00:00:00+09:00"),
                       "Both widget and Watch snapshots must carry the date-only source boundary")
            let timed = model.selectedSummary.flatMap { model.calendarEventDrafts(for: $0).first }
            let untimed = model.secondarySummary.flatMap { model.calendarEventDrafts(for: $0).first }
            try expect(timed?.isAllDay == false && timed.map { $0.endDate.timeIntervalSince($0.startDate) } == 1800,
                       "An explicit time must remain a timed event")
            let calendar = Calendar(identifier: .gregorian)
            let day = calendar.date(from: DateComponents(year: 2030, month: 9, day: 20))!
            try expect(untimed?.isAllDay == true && untimed?.startDate == day &&
                       untimed?.endDate == calendar.date(byAdding: .day, value: 1, to: day) &&
                       untimed?.notes?.contains("23:59") == false,
                       "Date-only exports must span one local calendar day without a fabricated time")
        }
    }

    private static func checkDualSnapshotsAndIndependentRemoval() async throws {
        try await withModel(center: MockNotificationCenter()) { model, defaults in
            seedCustomPair(defaults: defaults)
            model.load()
            let first = MobileDeadlineSource.custom(id: "first")
            let second = MobileDeadlineSource.custom(id: "second")
            let snapshots = MobileWidgetSnapshotStore(defaults: defaults)
            model.select(first)
            model.selectSecondary(second)
            try expect(model.featuredSummary?.title == "First deadline" && model.secondarySummary?.title == "Second deadline", "Both selected deadline cards must resolve separately")
            try expect(snapshots.load()?.title == "First deadline" && snapshots.loadSecondary()?.title == "Second deadline", "Widget snapshots must contain both selections")

            model.clearSecondarySelection()
            try expect(model.selectedSource == first && snapshots.load()?.title == "First deadline" && snapshots.loadSecondary() == nil, "Clearing the secondary must clear only its widget snapshot")
            model.selectSecondary(second)
            model.removeCustomDeadline(source: first)
            try expect(model.selectedSource == nil && model.secondarySource == second, "Deleting the main must not promote or erase the secondary")
            model.undoLastChange()
            try expect(model.selectedSource == first && model.secondarySource == second &&
                       snapshots.load()?.title == "First deadline" && model.userDeadlines.count == 2,
                       "Undo deletion must restore data, both selections and widgets")
            model.select(second)
            model.undoLastChange()
            let reloaded = restoredModel(defaults: defaults)
            try expect(reloaded.selectedSource == first && reloaded.secondarySource == second &&
                       snapshots.loadSecondary()?.title == "Second deadline", "Undo promotion must persist both original roles")
            model.removeCustomDeadline(source: first)
            try expect(snapshots.load() == nil && snapshots.loadSecondary()?.title == "Second deadline", "A remaining secondary must retain its widget snapshot when the main is deleted")
            model.removeCustomDeadline(source: second)
            try expect(model.secondarySource == nil && snapshots.loadSecondary() == nil, "Deleting the selected secondary must remove its selection and snapshot")
            let restored = restoredModel(defaults: defaults)
            try expect(restored.selectedSource == nil && restored.secondarySource == nil, "Deleted custom selections must not return after restart")
        }
    }

    private static func checkBothSnapshotsSurviveCatalogFailure() throws {
        let suite = "DdayMobileChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("conference", forKey: "mobileSelectedSourceKind")
        defaults.set("acl", forKey: "mobileSelectedConferenceID")
        defaults.set("paper", forKey: "mobileSelectedDeadlineID")
        let secondary = MobileDeadlineSource.conference(conferenceID: "icml", deadlineID: "paper")
        defaults.set(try JSONEncoder().encode(secondary), forKey: "mobileSecondarySource")
        let snapshots = MobileWidgetSnapshotStore(defaults: defaults)
        func snapshot(_ title: String) -> MobileWidgetDeadlineSnapshot {
            MobileWidgetDeadlineSnapshot(title: title, deadlineText: "D-1", deadlineLabel: "Paper", localDateText: "Sep 20", sourceDateText: "2030-09-20 18:00 Asia/Seoul", deadlineDate: date("2030-09-20T18:00:00+09:00"), updatedAt: date("2026-01-01T00:00:00Z"))
        }
        snapshots.save(snapshot("ACL"))
        snapshots.saveSecondary(snapshot("ICML"))
        let model = restoredModel(defaults: defaults)
        try expect(model.store == nil && model.errorMessage != nil, "The test must exercise a temporary unavailable catalog")
        try expect(snapshots.load()?.title == "ACL" && snapshots.loadSecondary()?.title == "ICML", "A catalog load failure must retain both last-good snapshots")
        model.selectSecondary(.conference(conferenceID: "neurips", deadlineID: "paper"))
        try expect(snapshots.load()?.title == "ACL" && snapshots.loadSecondary() == nil, "An unresolved new secondary must clear the old secondary display while preserving the main")
        model.clearSecondarySelection()
        try expect(snapshots.load()?.title == "ACL" && snapshots.loadSecondary() == nil, "Explicitly clearing secondary during a catalog failure must preserve the main cache")
        model.select(.conference(conferenceID: "iclr", deadlineID: "paper"))
        try expect(snapshots.load() == nil, "An unresolved new main selection must not keep displaying the previous conference")
    }

    private static func checkDualSelectionRemindersAreDeduplicated() async throws {
        let center = MockNotificationCenter()
        try await withModel(center: center) { model, defaults in
            seedCustomPair(defaults: defaults)
            model.load()
            model.select(.custom(id: "first"))
            model.selectSecondary(.custom(id: "second"))
            await model.setNotificationsEnabled(true)
            await model.refreshNotificationsIfNeeded()
            try expect(center.requests.count == 8 && model.notificationMessage == model.text.notificationsScheduled(8), "Two selected custom deadlines must each have four reminders, without duplicating their existing custom reminders")
            try expect(center.requests["dday-reminder-custom-first-7d"] != nil && center.requests["dday-reminder-custom-second-7d"] != nil, "Both selected deadlines must retain reminder windows")
            model.removeCustomDeadline(source: .custom(id: "second"))
            await model.refreshNotificationsIfNeeded()
            try expect(center.requests.count == 4 && center.requests.keys.allSatisfy { $0.hasPrefix("dday-reminder-custom-first-") }, "Deleting the secondary custom deadline must remove its reminders without removing the main reminders")
        }
    }

    private static func checkDisabledModelClearsPendingReminders() async throws {
        let center = MockNotificationCenter()
        let request = UNNotificationRequest(identifier: "dday-reminder-stale", content: UNMutableNotificationContent(), trigger: nil)
        center.requests[request.identifier] = request
        try await withModel(center: center) { model, _ in
            await model.refreshNotificationsIfNeeded()
            try expect(center.requests.isEmpty, "Disabled reminders left by an interrupted shutdown must be removed on refresh")
        }
    }
}
