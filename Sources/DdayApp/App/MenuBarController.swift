import AppKit
import DdayCore
import Foundation
import ServiceManagement
import SwiftUI

private let userDeadlineConferenceID = "__user_deadline__"

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private static let privacyPolicyURL = URL(
        string: "https://github.com/mindw96/AI-Deadline-Dday/blob/main/docs/PRIVACY.md"
    )!
    private let statusItem: NSStatusItem
    private var store: ConferenceStore {
        didSet { updateCalendarWindow() }
    }
    private let calculator: DeadlineCalculator
    private let settings: SettingsStore
    private let userDeadlineStore: UserDeadlineStore
    private let conferenceDataUpdater: ConferenceDataUpdater
    private let appUpdater: AppUpdater
    private let badgeRenderer = StatusBadgeRenderer()
    private var refreshTimer: Timer?
    private var badgeAppearanceWindowController: BadgeAppearanceWindowController?
    private var calendarWindow: NSWindow?
    private let calendarSelection = CalendarSelection()
    private var lastSelectedWebsiteURL: URL?
    private var lastRemovedDeadline: UserDeadline?
    private var isUpdatingConferences = false
    private var startupError: Error?
    private var renderedPresentation: StatusPresentation?
    private var appearanceObservation: NSKeyValueObservation?

    private var text: MenuText {
        MenuText(language: settings.appLanguage)
    }

    init(
        store: ConferenceStore,
        calculator: DeadlineCalculator,
        settings: SettingsStore,
        userDeadlineStore: UserDeadlineStore,
        conferenceDataUpdater: ConferenceDataUpdater = ConferenceDataUpdater(),
        appUpdater: AppUpdater? = nil
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.store = store
        self.calculator = calculator
        self.settings = settings
        self.userDeadlineStore = userDeadlineStore
        self.conferenceDataUpdater = conferenceDataUpdater
        self.appUpdater = appUpdater ?? AppUpdater()

        super.init()

        configureStatusItem()
        observeDisplayPreferences()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(resyncClock(_:)), name: NSWorkspace.didWakeNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(resyncClock(_:)), name: .NSSystemClockDidChange, object: nil
        )
        refresh()
        startTimer()
    }

    static func fallback(error: Error) -> MenuBarController {
        let controller = MenuBarController(
            store: ConferenceStore(conferences: []),
            calculator: DeadlineCalculator(),
            settings: SettingsStore(),
            userDeadlineStore: UserDeadlineStore(),
            conferenceDataUpdater: ConferenceDataUpdater()
        )
        controller.startupError = error
        controller.refresh()
        return controller
    }

    private func configureStatusItem() {
        statusItem.button?.title = "Dday"
        statusItem.button?.toolTip = text.toolTip
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    @objc private func resyncClock(_ notification: Notification) {
        startTimer()
        refresh()
    }

    private func startTimer(now: Date = Date()) {
        refreshTimer?.invalidate()
        let nextMinute = (floor(now.timeIntervalSinceReferenceDate / 60) + 1) * 60
        let timer = Timer(
            fire: Date(timeIntervalSinceReferenceDate: nextMinute),
            interval: 60,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func observeDisplayPreferences() {
        appearanceObservation = statusItem.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(displayPreferencesChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
    }

    @objc private func displayPreferencesChanged(_ notification: Notification) {
        refresh()
    }

    private func refresh() {
        guard let selection = resolvedSelection() else {
            applyMenuBarTitle(startupError == nil ? "Dday" : "Dday Error")
            return
        }

        guard let display = try? calculator.display(for: selection.deadline) else {
            applyMenuBarTitle("\(selection.conferenceName) ?")
            return
        }

        let title: String
        switch settings.menuBarDisplayMode {
        case .ddayOnly:
            title = display.text
        case .conferenceAndDday:
            title = "\(selection.conferenceName) \(display.text)"
        case .conferenceAndDate:
            title = "\(selection.conferenceName) \(localShortDate(for: display.deadlineDate))"
        }
        let detail = selection.title(korean: text.usesKorean)
        applyMenuBarTitle(title, description: "\(detail) · \(display.text) · \(sourceDateText(for: selection.deadline))")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Build the full catalog only when it is opened. Timer ticks must not
        // replace a menu that the user is currently navigating.
        refresh()
        let updatedMenu = resolvedSelection().map { self.menu(selected: $0) } ?? emptyMenu()
        menu.removeAllItems()
        if let startupError {
            menu.addItem(infoItem(text.couldNotStart, emphasis: true))
            menu.addItem(infoItem(String(describing: startupError)))
            menu.addItem(.separator())
        }
        if let removed = lastRemovedDeadline {
            let undo = NSMenuItem(title: text.undoRemoval(removed.name), action: #selector(undoRemoveCustomDday), keyEquivalent: "z")
            undo.target = self
            menu.addItem(undo)
            menu.addItem(.separator())
        }
        for item in updatedMenu.items {
            updatedMenu.removeItem(item)
            menu.addItem(item)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkConferenceListUpdates) {
            return !isUpdatingConferences
        }
        return true
    }

    private func applyMenuBarTitle(_ title: String, description: String? = nil) {
        guard let button = statusItem.button else {
            return
        }

        // Different deadlines can share the same D-Day badge.
        let label = description ?? title
        if button.toolTip != label {
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }

        let presentation = StatusPresentation(
            title: title,
            style: settings.menuBarVisualStyle,
            glassAppearance: settings.menuBarGlassAppearance,
            appearanceName: button.effectiveAppearance.name.rawValue,
            environment: .current(appearance: button.effectiveAppearance)
        )
        guard presentation != renderedPresentation else {
            return
        }
        renderedPresentation = presentation

        switch presentation.style {
        case .plain:
            statusItem.length = NSStatusItem.variableLength
            button.image = nil
            button.imagePosition = .noImage
            button.title = title
        case .badge, .glass:
            let image = badgeRenderer.image(
                for: title,
                style: presentation.style,
                glassAppearance: presentation.glassAppearance,
                environment: presentation.environment
            )
            statusItem.length = image.size.width + 4
            button.title = ""
            button.image = image
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
        }
    }

    private func resolvedSelection() -> SelectedDeadline? {
        if let savedSelection = settings.selectedDeadline {
            if savedSelection.conferenceID == userDeadlineConferenceID,
               let userDeadline = userDeadlineStore.deadline(id: savedSelection.deadlineID) {
                return SelectedDeadline(userDeadline: userDeadline)
            }

            if let saved = store.deadline(selection: savedSelection) {
                return SelectedDeadline(conference: saved.0, deadline: saved.1)
            }
        }

        return nextRelevantSelection()
    }

    private func nextRelevantSelection(now: Date = Date()) -> SelectedDeadline? {
        let officialCandidates = store.conferences.flatMap { conference in
            conference.deadlines.map { deadline in
                SelectedDeadline(conference: conference, deadline: deadline)
            }
        }
        let userCandidates = userDeadlineStore.deadlines.map(SelectedDeadline.init(userDeadline:))
        let candidates = officialCandidates + userCandidates

        let next = candidates
            .compactMap { selection -> (SelectedDeadline, Date)? in
                guard let display = try? calculator.display(for: selection.deadline, now: now),
                      !display.isPastForMenu else {
                    return nil
                }

                return (selection, display.deadlineDate)
            }
            .min { $0.1 < $1.1 }?.0 ?? candidates.first

        if let next {
            settings.selectedDeadline = DeadlineSelection(
                conferenceID: next.conferenceID,
                deadlineID: next.deadlineID
            )
        }

        return next
    }

    private func menu(selected: SelectedDeadline) -> NSMenu {
        let menu = NSMenu()

        if let display = try? calculator.display(for: selected.deadline) {
            let title = "\(selected.conferenceName) \(display.text)"
            menu.addItem(infoItem(title, emphasis: true))
            menu.addItem(infoItem(selected.phase(korean: text.usesKorean)))
            menu.addItem(infoItem(sourceDateText(for: selected.deadline)))
            if selected.deadline.time != nil {
                menu.addItem(infoItem("\(text.local): \(localDateText(for: display.deadlineDate))"))
            }
        } else {
            menu.addItem(infoItem(text.unableToCalculate))
        }

        menu.addItem(.separator())
        menu.addItem(calendarMenuItem())
        menu.addItem(displayModeMenu())
        menu.addItem(visualStyleMenu())
        menu.addItem(languageMenu())
        menu.addItem(loginMenuItem())
        menu.addItem(.separator())

        let conferenceGroups = groupedConferences()
        for item in conferenceCategoryMenuItems(conferences: conferenceGroups.current, selected: selected) {
            menu.addItem(item)
        }

        if !conferenceGroups.past.isEmpty {
            menu.addItem(pastConferencesMenu(conferences: conferenceGroups.past, selected: selected))
        }

        menu.addItem(.separator())
        menu.addItem(addCustomMenuItem())
        if !userDeadlineStore.deadlines.isEmpty {
            menu.addItem(userDeadlineMenu(selected: selected))
        }
        if selected.isUserDefined {
            let removeItem = NSMenuItem(title: text.removeSelectedCustomDday, action: #selector(removeSelectedCustomDday), keyEquivalent: "")
            removeItem.target = self
            menu.addItem(removeItem)
        }

        menu.addItem(.separator())
        let websiteTitle = selected.isUserDefined ? text.openCustomLink : text.openConferenceWebsite
        let websiteItem = NSMenuItem(title: websiteTitle, action: #selector(openConferenceWebsite), keyEquivalent: "")
        websiteItem.target = self
        lastSelectedWebsiteURL = selected.websiteURL
        if selected.websiteURL != nil {
            menu.addItem(websiteItem)
        }

        menu.addItem(conferenceUpdateMenuItem())
        if let updateItem = appUpdater.menuItem(title: text.checkForAppUpdates) {
            menu.addItem(updateItem)
        }

        let refreshItem = NSMenuItem(title: text.refresh, action: #selector(refreshFromMenu), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())
        menu.addItem(privacyPolicyMenuItem())
        let quitItem = NSMenuItem(title: text.quit, action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func displayModeMenu() -> NSMenuItem {
        let item = NSMenuItem(title: text.menuBarDisplay, action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        for mode in MenuBarDisplayMode.allCases {
            let modeItem = NSMenuItem(
                title: title(for: mode),
                action: #selector(selectDisplayMode(_:)),
                keyEquivalent: ""
            )
            modeItem.target = self
            modeItem.representedObject = mode.rawValue
            modeItem.state = settings.menuBarDisplayMode == mode ? .on : .off
            submenu.addItem(modeItem)
        }

        item.submenu = submenu
        return item
    }

    private func visualStyleMenu() -> NSMenuItem {
        let item = NSMenuItem(title: text.visualStyle, action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        for style in MenuBarVisualStyle.allCases {
            let styleItem = NSMenuItem(
                title: title(for: style),
                action: #selector(selectVisualStyle(_:)),
                keyEquivalent: ""
            )
            styleItem.target = self
            styleItem.representedObject = style.rawValue
            styleItem.state = settings.menuBarVisualStyle == style ? .on : .off
            submenu.addItem(styleItem)
        }

        submenu.addItem(.separator())
        let customizeItem = NSMenuItem(
            title: text.customizeGlassColors,
            action: #selector(showBadgeAppearanceEditor),
            keyEquivalent: ""
        )
        customizeItem.target = self
        submenu.addItem(customizeItem)

        item.submenu = submenu
        return item
    }

    private func languageMenu() -> NSMenuItem {
        let item = NSMenuItem(title: text.language, action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        for language in AppLanguage.allCases {
            let languageItem = NSMenuItem(
                title: title(for: language),
                action: #selector(selectLanguage(_:)),
                keyEquivalent: ""
            )
            languageItem.target = self
            languageItem.representedObject = language.rawValue
            languageItem.state = settings.appLanguage == language ? .on : .off
            submenu.addItem(languageItem)
        }

        item.submenu = submenu
        return item
    }

    private func loginMenuItem(status: SMAppService.Status = SMAppService.mainApp.status) -> NSMenuItem {
        let item = NSMenuItem(title: text.openAtLogin, action: #selector(toggleLoginItem), keyEquivalent: "")
        item.target = self
        switch status {
        case .enabled: item.state = .on
        case .notRegistered: break
        case .requiresApproval: item.title = text.approveLoginItem
        case .notFound: item.action = nil
        @unknown default: item.action = nil
        }
        return item
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .notRegistered: try service.register()
            case .requiresApproval: break
            default: return
            }
        } catch {
            guard service.status == .requiresApproval else {
                showError(message: text.loginChangeFailed + "\n" + error.localizedDescription)
                return
            }
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func userDeadlineMenu(selected: SelectedDeadline) -> NSMenuItem {
        let item = NSMenuItem(title: text.customDdays, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let edit = NSMenuItem(title: text.editCustomDday, action: nil, keyEquivalent: "")
        let edits = NSMenu()

        for userDeadline in userDeadlineStore.deadlines {
            let deadlineItem = NSMenuItem(
                title: userDeadlineMenuTitle(userDeadline),
                action: #selector(selectDeadline(_:)),
                keyEquivalent: ""
            )
            deadlineItem.target = self
            deadlineItem.representedObject = DeadlineMenuSelection(
                conferenceID: userDeadlineConferenceID,
                deadlineID: userDeadline.id
            )
            deadlineItem.state = selected.conferenceID == userDeadlineConferenceID && selected.deadlineID == userDeadline.id ? .on : .off
            submenu.addItem(deadlineItem)

            let title = "\(userDeadline.name) · \(userDeadline.label) · \(userDeadline.date)…"
            let editItem = NSMenuItem(title: title, action: #selector(editCustomDday(_:)), keyEquivalent: "")
            editItem.target = self
            editItem.representedObject = userDeadline.id
            edits.addItem(editItem)
        }

        edit.submenu = edits
        submenu.addItem(.separator())
        submenu.addItem(edit)
        item.submenu = submenu
        return item
    }

    private func conferenceMenuItem(conference: Conference, selected: SelectedDeadline) -> NSMenuItem {
        let item = NSMenuItem(title: "\(conference.name) \(conference.year)", action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        let checked = text.usesKorean ? "출처 확인일" : "Source checked"
        submenu.addItem(infoItem("\(checked) \(conference.sourceCheckedAt)"))
        submenu.addItem(.separator())
        for deadline in conference.deadlines {
            let deadlineItem = NSMenuItem(
                title: deadlineMenuTitle(conference: conference, deadline: deadline),
                action: #selector(selectDeadline(_:)),
                keyEquivalent: ""
            )
            deadlineItem.target = self
            deadlineItem.representedObject = DeadlineMenuSelection(
                conferenceID: conference.id,
                deadlineID: deadline.id
            )
            deadlineItem.state = selected.conferenceID == conference.id && selected.deadline.id == deadline.id ? .on : .off
            submenu.addItem(deadlineItem)
        }

        item.submenu = submenu
        return item
    }

    private func pastConferencesMenu(conferences: [Conference], selected: SelectedDeadline) -> NSMenuItem {
        let item = NSMenuItem(title: text.pastConferences, action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        for item in conferenceCategoryMenuItems(conferences: conferences, selected: selected) {
            submenu.addItem(item)
        }

        item.submenu = submenu
        return item
    }

    private func conferenceCategoryMenuItems(
        conferences: [Conference],
        selected: SelectedDeadline
    ) -> [NSMenuItem] {
        let grouped = Dictionary(grouping: conferences, by: \.subcategory)

        return ConferenceSubcategory.menuOrder.compactMap { subcategory in
            guard let conferences = grouped[subcategory], !conferences.isEmpty else {
                return nil
            }

            let item = NSMenuItem(title: title(for: subcategory), action: nil, keyEquivalent: "")
            let submenu = NSMenu()

            for conference in conferences.sortedForMenu() {
                submenu.addItem(conferenceMenuItem(conference: conference, selected: selected))
            }

            item.submenu = submenu
            return item
        }
    }

    private func emptyMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(infoItem(text.noConferences))
        menu.addItem(.separator())
        menu.addItem(calendarMenuItem())
        menu.addItem(displayModeMenu())
        menu.addItem(visualStyleMenu())
        menu.addItem(languageMenu())
        menu.addItem(loginMenuItem())
        menu.addItem(addCustomMenuItem())
        menu.addItem(.separator())
        menu.addItem(conferenceUpdateMenuItem())
        if let updateItem = appUpdater.menuItem(title: text.checkForAppUpdates) {
            menu.addItem(updateItem)
        }
        menu.addItem(.separator())
        menu.addItem(privacyPolicyMenuItem())
        let quitItem = NSMenuItem(title: text.quit, action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    private func deadlineMenuTitle(
        conference: Conference,
        deadline: ConferenceDeadline
    ) -> String {
        let dday = (try? calculator.display(for: deadline).text) ?? "?"
        let phase = ConferenceShortcutEntry(conference: conference, deadline: deadline).phase(korean: text.usesKorean)
        return "\(phase) - \(dday)"
    }

    private func userDeadlineMenuTitle(_ userDeadline: UserDeadline) -> String {
        let dday = (try? calculator.display(for: userDeadline.deadline).text) ?? "?"
        return "\(userDeadline.name) - \(dday)"
    }

    private func groupedConferences(now: Date = Date()) -> (current: [Conference], past: [Conference]) {
        var current: [Conference] = []
        var past: [Conference] = []

        for conference in store.conferences {
            if isPastConference(conference, now: now) {
                past.append(conference)
            } else {
                current.append(conference)
            }
        }

        return (current, past)
    }

    private func isPastConference(_ conference: Conference, now: Date) -> Bool {
        guard !conference.deadlines.isEmpty else {
            return false
        }

        return conference.deadlines.allSatisfy { deadline in
            guard let display = try? calculator.display(for: deadline, now: now) else {
                return false
            }

            return display.isPastForMenu
        }
    }

    private func title(for mode: MenuBarDisplayMode) -> String {
        switch mode {
        case .ddayOnly:
            return text.ddayOnly
        case .conferenceAndDday:
            return text.conferenceAndDday
        case .conferenceAndDate:
            return text.conferenceAndDate
        }
    }

    private func sourceDateText(for deadline: ConferenceDeadline) -> String {
        if let status = deadline.timeStatus(korean: text.usesKorean) {
            return "\(deadline.date) \(deadline.timezone) · \(status)"
        }
        return [deadline.date, deadline.time, deadline.timezone].compactMap { $0 }.joined(separator: " ")
    }

    private func localDateText(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm zzz"
        return formatter.string(from: date)
    }

    private func localShortDate(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = .current
        formatter.dateFormat = "MM/dd"
        return formatter.string(from: date)
    }

    private func title(for style: MenuBarVisualStyle) -> String {
        switch style {
        case .plain:
            return text.plainText
        case .badge:
            return text.lightBadge
        case .glass:
            return text.glassBadge
        }
    }

    private func title(for language: AppLanguage) -> String {
        switch language {
        case .system:
            return text.systemLanguage
        case .english:
            return "English"
        case .korean:
            return "한국어"
        }
    }

    private func title(for subcategory: ConferenceSubcategory) -> String {
        switch subcategory {
        case .ml:
            return text.machineLearning
        case .cv:
            return text.computerVision
        case .nlp:
            return text.naturalLanguageProcessing
        case .generalAI:
            return text.generalAI
        }
    }

    private func infoItem(_ title: String, emphasis: Bool = false) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = false
        item.view = MenuInfoRow(title: title, emphasis: emphasis)
        return item
    }

    private func conferenceUpdateMenuItem() -> NSMenuItem {
        var title = isUpdatingConferences ? text.checkingConferenceUpdates : text.checkConferenceUpdates
        if !isUpdatingConferences, let date = conferenceDataUpdater.cachedDataModifiedAt() {
            let timestamp = date.formatted(date: .abbreviated, time: .shortened)
            title += text.usesKorean ? " (최근 \(timestamp))" : " (last updated \(timestamp))"
        }
        let item = NSMenuItem(title: title, action: #selector(checkConferenceListUpdates), keyEquivalent: "u")
        item.target = self
        item.isEnabled = !isUpdatingConferences
        return item
    }

    private func addCustomMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: text.addCustomDday, action: #selector(addCustomDday), keyEquivalent: "n")
        item.target = self
        return item
    }

    private func calendarMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: text.conferenceCalendar, action: #selector(showConferenceCalendar), keyEquivalent: "k")
        item.target = self
        return item
    }

    private final class CalendarSelection: ObservableObject {
        @Published var key: LiveDeadlineKey?
    }

    private struct MacCalendar: View {
        let store: ConferenceStore
        let korean: Bool
        @ObservedObject var selection: CalendarSelection

        var body: some View {
            DeadlineCalendarScreen(store: store, korean: korean, presented: $selection.key)
        }
    }

    private var calendarView: MacCalendar {
        MacCalendar(store: store, korean: text.usesKorean, selection: calendarSelection)
    }

    func open(_ destination: DdayShortcutRouter.Destination) {
        showConferenceCalendar()
        switch destination {
        case .calendar: calendarSelection.key = nil
        case .deadline(let key): calendarSelection.key = key
        }
    }

    func refreshLiveDeadline() {
        guard startupError == nil else { return }
        DeadlineActivityManager.shared.refresh(store, korean: text.usesKorean)
    }

    @objc private func showConferenceCalendar() {
        if calendarWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: calendarView))
            window.title = text.conferenceCalendar
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.contentMinSize = NSSize(width: 430, height: 420)
            window.setContentSize(NSSize(width: 960, height: 680))
            window.center()
            calendarWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        calendarWindow?.makeKeyAndOrderFront(nil)
        refreshLiveDeadline()
    }

    private func updateCalendarWindow() {
        guard let window = calendarWindow,
              let host = window.contentViewController as? NSHostingController<MacCalendar> else { return }
        window.title = text.conferenceCalendar
        host.rootView = calendarView
    }

    @objc private func selectDeadline(_ sender: NSMenuItem) {
        guard let selection = sender.representedObject as? DeadlineMenuSelection else {
            return
        }

        settings.selectedDeadline = DeadlineSelection(
            conferenceID: selection.conferenceID,
            deadlineID: selection.deadlineID
        )
        refresh()
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = MenuBarDisplayMode(rawValue: rawValue) else {
            return
        }

        settings.menuBarDisplayMode = mode
        refresh()
    }

    @objc private func selectVisualStyle(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let style = MenuBarVisualStyle(rawValue: rawValue) else {
            return
        }

        settings.menuBarVisualStyle = style
        refresh()
    }

    @objc private func showBadgeAppearanceEditor() {
        badgeAppearanceWindowController?.close()

        let controller = BadgeAppearanceWindowController(
            appearance: settings.menuBarGlassAppearance,
            language: settings.appLanguage
        ) { [weak self] appearance in
            guard let self else {
                return
            }

            settings.menuBarGlassAppearance = appearance
            settings.menuBarVisualStyle = .glass
            refresh()
        }
        badgeAppearanceWindowController = controller
        controller.present()
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let language = AppLanguage(rawValue: rawValue) else {
            return
        }

        settings.appLanguage = language
        updateCalendarWindow()
        refresh()
    }

    @objc private func addCustomDday() {
        if let deadline = editDeadline(nil) { addAndSelect(deadline) }
    }

    @objc private func editCustomDday(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let current = userDeadlineStore.deadline(id: id),
              let deadline = editDeadline(current) else { return }
        guard userDeadlineStore.update(deadline) else {
            showError(message: text.deadlineMissing)
            return
        }
        refresh()
    }

    private func editDeadline(_ current: UserDeadline?) -> UserDeadline? {
        let alert = NSAlert()
        alert.messageText = current == nil ? text.addCustomDday : text.editCustomDday
        alert.informativeText = text.customDdayHelp
        alert.alertStyle = .informational
        let add = alert.addButton(withTitle: current == nil ? text.add : text.save)
        alert.addButton(withTitle: text.cancel)
        let fields = CustomDeadlineFields(text: text, addButton: add, current: current)
        alert.accessoryView = fields.view
        alert.window.initialFirstResponder = fields.nameField

        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            fields.validate()
            if let deadline = fields.validatedDeadline { return deadline }
        }
        return nil
    }

    private func addAndSelect(_ userDeadline: UserDeadline) {
        userDeadlineStore.add(userDeadline)
        settings.selectedDeadline = DeadlineSelection(
            conferenceID: userDeadlineConferenceID,
            deadlineID: userDeadline.id
        )
        refresh()
    }

    @objc private func removeSelectedCustomDday() {
        guard let selectedDeadline = settings.selectedDeadline,
              selectedDeadline.conferenceID == userDeadlineConferenceID,
              let removed = userDeadlineStore.deadline(id: selectedDeadline.deadlineID) else {
            return
        }

        lastRemovedDeadline = removed
        userDeadlineStore.remove(id: selectedDeadline.deadlineID)
        settings.selectedDeadline = nil
        refresh()
    }

    @objc private func undoRemoveCustomDday() {
        guard let removed = lastRemovedDeadline else { return }
        lastRemovedDeadline = nil
        addAndSelect(removed)
    }

    private func showError(message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showInfo(message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func refreshFromMenu() {
        refresh()
    }

    @objc private func checkConferenceListUpdates() {
        guard !isUpdatingConferences else {
            return
        }

        isUpdatingConferences = true
        refresh()

        Task { @MainActor in
            do {
                let updatedStore = try await conferenceDataUpdater.fetchAndCacheLatest()
                store = updatedStore
                startupError = nil
                refreshLiveDeadline()
                DdayShortcuts.updateAppShortcutParameters()

                if let selectedDeadline = settings.selectedDeadline,
                   selectedDeadline.conferenceID != userDeadlineConferenceID,
                   updatedStore.deadline(selection: selectedDeadline) == nil {
                    settings.selectedDeadline = nil
                }

                isUpdatingConferences = false
                refresh()
                showInfo(message: text.conferenceUpdatesSucceeded(count: updatedStore.conferences.count))
            } catch {
                isUpdatingConferences = false
                refresh()
                showError(message: text.conferenceUpdatesFailed(error.localizedDescription))
            }
        }
    }

    @objc private func openConferenceWebsite() {
        guard let lastSelectedWebsiteURL,
              lastSelectedWebsiteURL.isWebURL else {
            return
        }

        NSWorkspace.shared.open(lastSelectedWebsiteURL)
    }

    private func privacyPolicyMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: text.privacyPolicy, action: #selector(openPrivacyPolicy), keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openPrivacyPolicy() {
        NSWorkspace.shared.open(Self.privacyPolicyURL)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

private struct StatusPresentation: Equatable {
    let title: String
    let style: MenuBarVisualStyle
    let glassAppearance: MenuBarGlassAppearance
    let appearanceName: String
    let environment: StatusBadgeEnvironment
}

private struct SelectedDeadline {
    let conferenceID: String
    let deadlineID: String
    let conferenceName: String
    let deadline: ConferenceDeadline
    private let entry: ConferenceShortcutEntry?
    let websiteURL: URL?
    var isUserDefined: Bool { entry == nil }

    func phase(korean: Bool) -> String {
        entry?.phase(korean: korean) ?? deadline.label
    }

    func title(korean: Bool) -> String {
        entry?.title(korean: korean) ?? "\(conferenceName) · \(deadline.label)"
    }

    init(conference: Conference, deadline: ConferenceDeadline) {
        self.conferenceID = conference.id
        self.deadlineID = deadline.id
        self.conferenceName = conference.name
        self.deadline = deadline
        self.entry = ConferenceShortcutEntry(conference: conference, deadline: deadline)
        self.websiteURL = conference.websiteUrl
    }

    init(userDeadline: UserDeadline) {
        self.conferenceID = userDeadlineConferenceID
        self.deadlineID = userDeadline.id
        self.conferenceName = userDeadline.name
        self.deadline = userDeadline.deadline
        self.entry = nil
        self.websiteURL = userDeadline.url.flatMap { UserDeadline.webURL($0.absoluteString) }
    }
}

private final class DeadlineMenuSelection: NSObject {
    let conferenceID: String
    let deadlineID: String

    init(conferenceID: String, deadlineID: String) {
        self.conferenceID = conferenceID
        self.deadlineID = deadlineID
    }
}

private extension ConferenceSubcategory {
    static let menuOrder: [ConferenceSubcategory] = Self.allCases
}

private extension Array where Element == Conference {
    func sortedForMenu() -> [Conference] {
        sorted {
            if $0.year == $1.year {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }

            return $0.year < $1.year
        }
    }
}

private final class MenuInfoRow: NSView {
    private let horizontalPadding: CGFloat = 14
    private let rowHeight: CGFloat = 22
    private let emphasis: Bool
    private let label: NSTextField

    init(title: String, emphasis: Bool) {
        self.emphasis = emphasis
        let font = emphasis
            ? NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
            : NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let textSize = title.size(withAttributes: [.font: font])
        let width = max(240, ceil(textSize.width) + horizontalPadding * 2)
        self.label = NSTextField(labelWithString: title)

        super.init(frame: NSRect(x: 0, y: 0, width: width, height: rowHeight))

        label.font = font
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(
            x: horizontalPadding,
            y: 2,
            width: width - horizontalPadding * 2,
            height: rowHeight - 4
        )
        addSubview(label)
        updateTextColor()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTextColor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTextColor()
    }

    private func updateTextColor() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark {
            label.textColor = emphasis
                ? NSColor(calibratedWhite: 0.96, alpha: 1)
                : NSColor(calibratedWhite: 0.86, alpha: 1)
        } else {
            label.textColor = emphasis
                ? .labelColor
                : NSColor.labelColor.withAlphaComponent(0.88)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

@MainActor
private final class CustomDeadlineFields: NSObject, NSComboBoxDelegate {
    let view = NSStackView()
    let nameField = NSTextField()
    let labelField = NSTextField()
    let dateField = NSDatePicker()
    let timeField = NSTextField()
    let timezoneField = NSComboBox()
    let urlField = NSTextField()
    let noteField = NSTextView.scrollableTextView()
    let localPreview = NSTextField(labelWithString: "")
    let seoulPreview = NSTextField(labelWithString: "")
    let errorField = NSTextField(labelWithString: "")
    private let text: MenuText
    private let addButton: NSButton
    private let id: String
    private let createdAt: Date
    private let dateFormatter = DateFormatter()
    private var needsDateCorrection = false
    private(set) var validatedDeadline: UserDeadline?

    init(text: MenuText, addButton: NSButton, current: UserDeadline? = nil) {
        self.text = text
        self.addButton = addButton
        id = current?.id ?? UUID().uuidString
        createdAt = current?.createdAt ?? Date()
        super.init()
        view.orientation = .vertical
        view.spacing = 8
        view.alignment = .leading

        nameField.placeholderString = text.customNamePlaceholder
        labelField.placeholderString = text.customLabelPlaceholder
        dateField.datePickerStyle = .textFieldAndStepper
        dateField.datePickerElements = .yearMonthDay
        // Store the picker’s civil day in GMT so local DST and skipped dates cannot shift it.
        var civil = Calendar(identifier: .gregorian)
        let today = civil.dateComponents([.year, .month, .day], from: Date())
        civil.timeZone = .gmt
        dateField.calendar = civil
        dateField.timeZone = .gmt
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.calendar = civil
        dateFormatter.timeZone = .gmt
        dateFormatter.dateFormat = "yyyy-MM-dd"
        if let current, let day = dateFormatter.date(from: current.date),
           dateFormatter.string(from: day) == current.date {
            dateField.dateValue = day
        } else {
            dateField.dateValue = civil.date(from: today) ?? Date()
            needsDateCorrection = current != nil
        }
        dateField.target = self
        dateField.action = #selector(dateChanged)
        timeField.placeholderString = text.customTimePlaceholder
        let local = TimeZone.current.identifier
        let common = [local, "AoE", "UTC", "Asia/Seoul", "Asia/Tokyo", "America/Los_Angeles", "America/New_York", "Europe/London"]
        var seen = Set<String>()
        timezoneField.addItems(withObjectValues: (common + TimeZone.knownTimeZoneIdentifiers).filter { seen.insert($0).inserted })
        timezoneField.completes = true
        timezoneField.placeholderString = "\(text.local) (\(local))"
        timezoneField.stringValue = current?.timezone ?? local
        urlField.placeholderString = "https://…"
        nameField.stringValue = current?.name ?? ""
        labelField.stringValue = current?.label ?? ""
        timeField.stringValue = current?.time ?? ""
        urlField.stringValue = current?.url?.absoluteString ?? ""
        if let editor = noteField.documentView as? NSTextView {
            editor.isRichText = false
            editor.font = .systemFont(ofSize: NSFont.systemFontSize)
            editor.string = current?.note ?? ""
            editor.setAccessibilityLabel(text.note)
        }
        noteField.heightAnchor.constraint(equalToConstant: 48).isActive = true
        noteField.borderType = .bezelBorder

        for field in [nameField, labelField, timeField, timezoneField, urlField] { field.delegate = self }
        view.addArrangedSubview(Self.row(label: text.customName, field: nameField))
        view.addArrangedSubview(Self.row(label: text.customLabel, field: labelField))
        view.addArrangedSubview(Self.row(label: text.customDate, field: dateField))
        view.addArrangedSubview(Self.row(label: text.customTime, field: timeField))
        view.addArrangedSubview(Self.row(label: text.customTimezone, field: timezoneField))
        view.addArrangedSubview(Self.row(label: text.local, field: localPreview))
        view.addArrangedSubview(Self.row(label: text.koreanTime, field: seoulPreview))
        view.addArrangedSubview(Self.row(label: text.link, field: urlField))
        view.addArrangedSubview(Self.row(label: text.note, field: noteField))
        errorField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        errorField.widthAnchor.constraint(equalToConstant: 340).isActive = true
        errorField.textColor = .secondaryLabelColor
        view.addArrangedSubview(errorField)
        validate()
        view.frame.size = view.fittingSize
    }

    func controlTextDidChange(_ obj: Notification) {
        validate()
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if let selected = timezoneField.objectValueOfSelectedItem as? String {
            timezoneField.stringValue = selected
            validate()
        }
    }

    @objc func dateChanged() {
        needsDateCorrection = false
        validate()
    }

    @objc func validate() {
        let name = trimmed(nameField.stringValue)
        let label = trimmed(labelField.stringValue)
        let time = trimmed(timeField.stringValue)
        let timezone = trimmed(timezoneField.stringValue)
        let link = trimmed(urlField.stringValue)
        let note = trimmed((noteField.documentView as? NSTextView)?.string ?? "")
        // Keep the civil date shown by the picker when the source time zone changes.
        let draft = UserDeadline(
            id: id, name: name, label: label.isEmpty ? text.defaultDeadlineLabel : label,
            date: dateFormatter.string(from: dateField.dateValue),
            time: time.isEmpty ? nil : time,
            timezone: timezone.isEmpty ? TimeZone.current.identifier : timezone,
            createdAt: createdAt, url: UserDeadline.webURL(link), note: note.isEmpty ? nil : note
        )
        let message: String?
        localPreview.stringValue = "—"
        seoulPreview.stringValue = "—"
        do {
            if needsDateCorrection { throw DeadlineCalculationError.invalidDate(draft.date) }
            let instant = try DeadlineCalculator().date(for: draft.deadline)
            if draft.time == nil {
                localPreview.stringValue = draft.date
                seoulPreview.stringValue = draft.date
            } else {
                let display = DateFormatter()
                display.locale = dateFormatter.locale
                display.calendar = dateFormatter.calendar
                display.dateFormat = "yyyy-MM-dd HH:mm z"
                display.timeZone = .current
                localPreview.stringValue = display.string(from: instant)
                display.timeZone = TimeZone(identifier: "Asia/Seoul")
                seoulPreview.stringValue = display.string(from: instant)
            }
            if name.isEmpty { message = text.missingName }
            else if !link.isEmpty && draft.url == nil { message = text.invalidLink }
            else { message = nil }
        } catch DeadlineCalculationError.invalidTimeZone {
            message = text.invalidTimezone
        } catch DeadlineCalculationError.invalidTime {
            message = text.invalidTime
        } catch {
            message = text.invalidDate
        }
        validatedDeadline = message == nil ? draft : nil
        addButton.isEnabled = message == nil
        errorField.stringValue = message ?? ""
    }

    private static func row(label: String, field: NSView) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        let labelView = NSTextField(labelWithString: label)
        labelView.widthAnchor.constraint(equalToConstant: 92).isActive = true
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        field.setAccessibilityLabel(label)
        row.addArrangedSubview(labelView)
        row.addArrangedSubview(field)
        return row
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct MenuText {
    let usesKorean: Bool

    init(language: AppLanguage) {
        switch language {
        case .system:
            usesKorean = Locale.preferredLanguages.first?.hasPrefix("ko") == true
        case .english:
            usesKorean = false
        case .korean:
            usesKorean = true
        }
    }

    var toolTip: String {
        usesKorean ? "학회 마감일 추적기" : "Conference deadline tracker"
    }

    var local: String {
        usesKorean ? "내 시간" : "Local"
    }

    var unableToCalculate: String {
        usesKorean ? "선택한 마감일을 계산할 수 없습니다" : "Unable to calculate selected deadline"
    }

    var openConferenceWebsite: String {
        usesKorean ? "학회 홈페이지 열기" : "Open Conference Website"
    }

    var conferenceCalendar: String {
        usesKorean ? "학회 달력" : "Conference Calendar"
    }

    var checkConferenceUpdates: String {
        usesKorean ? "학회 목록 업데이트 확인" : "Check Conference List Updates"
    }

    var checkForAppUpdates: String {
        usesKorean ? "Dday 업데이트 확인..." : "Check for Dday Updates..."
    }

    var checkingConferenceUpdates: String {
        usesKorean ? "학회 목록 업데이트 확인 중..." : "Checking Conference List Updates..."
    }

    func conferenceUpdatesSucceeded(count: Int) -> String {
        usesKorean
            ? "학회 목록을 업데이트했습니다. 현재 \(count)개 학회가 들어 있습니다."
            : "Conference list updated. \(count) conferences are now available."
    }

    func conferenceUpdatesFailed(_ reason: String) -> String {
        usesKorean
            ? "학회 목록을 업데이트하지 못했습니다.\n\(reason)"
            : "Could not update the conference list.\n\(reason)"
    }

    var refresh: String {
        usesKorean ? "새로고침" : "Refresh"
    }

    var quit: String {
        usesKorean ? "Dday 종료" : "Quit Dday"
    }

    var privacyPolicy: String {
        usesKorean ? "개인정보처리방침" : "Privacy Policy"
    }

    var menuBarDisplay: String {
        usesKorean ? "메뉴바 표시" : "Menu Bar Display"
    }

    var visualStyle: String {
        usesKorean ? "디자인" : "Visual Style"
    }

    var openAtLogin: String {
        usesKorean ? "로그인 시 자동 실행" : "Open at Login"
    }

    var approveLoginItem: String {
        usesKorean ? "시스템 설정에서 로그인 시 실행 허용…" : "Allow Open at Login in System Settings…"
    }

    var loginChangeFailed: String {
        usesKorean ? "로그인 시 실행 설정을 변경하지 못했습니다." : "Could not change Open at Login."
    }

    var language: String {
        usesKorean ? "언어" : "Language"
    }

    var systemLanguage: String {
        usesKorean ? "시스템 설정" : "System"
    }

    var noConferences: String {
        usesKorean ? "학회 데이터가 없습니다" : "No conferences available"
    }

    var pastConferences: String {
        usesKorean ? "지난 학회" : "Past Conferences"
    }

    var machineLearning: String {
        "Machine Learning"
    }

    var computerVision: String {
        "Computer Vision"
    }

    var naturalLanguageProcessing: String {
        "NLP"
    }

    var generalAI: String {
        usesKorean ? "General AI" : "General AI"
    }

    var couldNotStart: String {
        usesKorean ? "Dday를 시작할 수 없습니다" : "Dday could not start"
    }

    var ddayOnly: String {
        usesKorean ? "D-Day만" : "D-Day Only"
    }

    var conferenceAndDday: String {
        usesKorean ? "학회명 + D-Day" : "Conference + D-Day"
    }

    var conferenceAndDate: String {
        usesKorean ? "학회명 + 날짜" : "Conference + Date"
    }

    var plainText: String {
        usesKorean ? "기본 텍스트" : "Plain Text"
    }

    var lightBadge: String {
        usesKorean ? "밝은 배지" : "Light Badge"
    }

    var glassBadge: String {
        "Glass Badge"
    }

    var customizeGlassColors: String {
        usesKorean ? "Glass 색상 사용자화..." : "Customize Glass Colors..."
    }

    var addCustomDday: String {
        usesKorean ? "사용자 D-Day 추가..." : "Add Custom D-Day..."
    }

    var editCustomDday: String { usesKorean ? "사용자 D-Day 편집" : "Edit Custom D-Day" }
    var save: String { usesKorean ? "저장" : "Save" }
    var openCustomLink: String { usesKorean ? "일정 링크 열기" : "Open Deadline Link" }
    var link: String { usesKorean ? "관련 링크" : "Link" }
    var note: String { usesKorean ? "메모" : "Note" }
    var koreanTime: String { usesKorean ? "한국 시간" : "Korea (KST)" }
    var deadlineMissing: String {
        usesKorean ? "편집 중이던 일정을 찾을 수 없습니다." : "The deadline you were editing could not be found."
    }

    var invalidLink: String {
        usesKorean ? "http 또는 https 주소를 입력해 주세요." : "Enter a valid HTTP or HTTPS link."
    }

    var customDdays: String {
        usesKorean ? "사용자 D-Day" : "Custom D-Days"
    }

    var removeSelectedCustomDday: String {
        usesKorean ? "선택한 사용자 D-Day 삭제" : "Remove Selected Custom D-Day"
    }

    func undoRemoval(_ name: String) -> String {
        usesKorean ? "‘\(name)’ 삭제 실행 취소" : "Undo Removal of “\(name)”"
    }

    var customDdayHelp: String {
        usesKorean
            ? "선택한 시간대의 시각을 입력하세요. 시각을 비워 두면 날짜만 추적합니다."
            : "Enter the time in the selected time zone. Leave it blank to track just the date."
    }

    var add: String {
        usesKorean ? "추가" : "Add"
    }

    var cancel: String {
        usesKorean ? "취소" : "Cancel"
    }

    var missingName: String {
        usesKorean ? "일정 이름을 입력해 주세요." : "Enter a name for this deadline."
    }

    var invalidDate: String {
        usesKorean ? "해당 시간대의 날짜와 시각을 확인해 주세요." : "Check the date and time in this time zone."
    }

    var invalidTime: String {
        usesKorean ? "시각은 00:00~23:59 사이로 입력해 주세요." : "Enter a time from 00:00 to 23:59."
    }

    var invalidTimezone: String {
        usesKorean ? "Asia/Seoul, UTC 또는 AoE와 같은 시간대를 입력해 주세요." : "Use a time zone like Asia/Seoul, UTC or AoE."
    }

    var customTimePlaceholder: String {
        usesKorean ? "선택 사항 (예: 17:30)" : "Optional (e.g. 17:30)"
    }

    var defaultDeadlineLabel: String {
        usesKorean ? "마감일" : "Deadline"
    }

    var customName: String {
        usesKorean ? "이름" : "Name"
    }

    var customLabel: String {
        usesKorean ? "마감 이름" : "Label"
    }

    var customDate: String {
        usesKorean ? "날짜" : "Date"
    }

    var customTime: String {
        usesKorean ? "시간" : "Time"
    }

    var customTimezone: String {
        usesKorean ? "시간대" : "Timezone"
    }

    var customNamePlaceholder: String {
        usesKorean ? "예: UIST" : "e.g. UIST"
    }

    var customLabelPlaceholder: String {
        usesKorean ? "예: Full Paper" : "e.g. Full Paper"
    }
}

private extension DeadlineDisplay {
    var isPastForMenu: Bool {
        sourceDayEnd == nil ? remainingSeconds < 0 : remainingSeconds <= 0
    }
}
