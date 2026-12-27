// Appended to MenuBarController.swift by scripts/check_macos_menu.sh so the
// regression checks can exercise private state without widening the app API.

extension MenuBarController {
    static func runRegressionChecks() -> Int32 {
        var failures: Int32 = 0
        var count = 0
        func check(_ condition: Bool, _ name: String) {
            count += 1
            if !condition { failures += 1 }
            print("\(condition ? "PASS" : "FAIL"): \(name)")
        }
        func makeController(date: String? = nil) -> MenuBarController {
            let defaults = InMemoryDefaults()
            let settings = SettingsStore(defaults: defaults)
            settings.appLanguage = .english
            let userStore = UserDeadlineStore(defaults: defaults)
            if let date {
                userStore.add(UserDeadline(id: "custom-uuid", name: "Personal", label: "Deadline", date: date, time: "12:00", timezone: "UTC", createdAt: Date()))
            }
            return MenuBarController(store: ConferenceStore(conferences: []), calculator: DeadlineCalculator(), settings: settings, userDeadlineStore: userStore, appUpdater: AppUpdater())
        }
        for (language, title) in [(AppLanguage.english, "Privacy Policy"), (.korean, "개인정보처리방침")] {
            for date in [nil, "2099-12-31"] as [String?] {
                let controller = makeController(date: date)
                controller.settings.appLanguage = language
                let menu = controller.statusItem.menu!
                controller.menuNeedsUpdate(menu)
                menu.update()
                let privacyItems = menu.items.filter { $0.action == #selector(openPrivacyPolicy) }
                check(privacyItems.count == 1 && privacyItems.first?.title == title
                      && privacyItems.first?.target === controller && privacyItems.first?.isEnabled == true,
                      "Accessible privacy policy in \(language) \(date == nil ? "empty" : "selected") menu")
                let login = menu.items.filter { $0.title == controller.text.openAtLogin || $0.title == controller.text.approveLoginItem }
                check(login.count == 1, "Login item available for \(language) \(date == nil ? "empty" : "selected") menu")
                let calendarItems = menu.items.filter { $0.action == #selector(showConferenceCalendar) }
                check(calendarItems.count == 1 && calendarItems.first?.target === controller
                      && calendarItems.first?.title == (language == .korean ? "학회 달력" : "Conference Calendar")
                      && calendarItems.first?.isEnabled == true,
                      "Accessible calendar in \(language) \(date == nil ? "empty" : "selected") menu")
                let add = menu.items.first { $0.action == #selector(addCustomDday) }
                let shortcuts = menu.items.filter { !$0.keyEquivalent.isEmpty }.map(\.keyEquivalent)
                let commandN = add?.keyEquivalent == "n" && add?.keyEquivalentModifierMask == .command
                let commandK = calendarItems.first?.keyEquivalent == "k" && calendarItems.first?.keyEquivalentModifierMask == .command
                check(commandN && commandK && add?.target === controller && add?.isEnabled == true
                      && Set(shortcuts).count == shortcuts.count,
                      "Distinct Command-N and Command-K menu shortcuts in \(language) \(date == nil ? "empty" : "selected") menu")
                controller.refreshTimer?.invalidate()
                NSStatusBar.system.removeStatusItem(controller.statusItem)
            }
        }
        for language in [AppLanguage.korean, .english] {
            let text = MenuText(language: language)
            let add = NSButton()
            let fields = CustomDeadlineFields(text: text, addButton: add)
            check(!add.isEnabled && fields.errorField.stringValue == text.missingName,
                  "Custom deadline requires a name in \(language)")
            fields.nameField.stringValue = "  Personal  "
            var civil = Calendar(identifier: .gregorian)
            civil.timeZone = .gmt
            fields.dateField.dateValue = civil.date(from: DateComponents(year: 2028, month: 2, day: 29))!
            fields.timezoneField.stringValue = "Unknown/Zone"
            fields.validate()
            check(!add.isEnabled && fields.errorField.stringValue == text.invalidTimezone,
                  "Custom deadline flags the time zone in \(language)")
            fields.timezoneField.stringValue = "AoE"
            fields.timeField.stringValue = "24:00"
            fields.validate()
            check(!add.isEnabled && fields.errorField.stringValue == text.invalidTime,
                  "Custom deadline flags the time in \(language)")
            fields.timeField.stringValue = ""
            fields.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            let draft = fields.validatedDeadline
            check(add.isEnabled && fields.errorField.stringValue.isEmpty && draft?.name == "Personal"
                  && draft?.label == text.defaultDeadlineLabel && draft?.date == "2028-02-29"
                  && draft?.time == nil && draft?.timezone == "AoE",
                  "Correcting input preserves the chosen civil day, name and optional time in \(language)")
            check(fields.localPreview.stringValue == draft?.date && fields.seoulPreview.stringValue == draft?.date,
                  "Date-only previews never invent an instant in \(language)")
            fields.timeField.stringValue = "23:59"
            fields.urlField.stringValue = "file:///private/local"
            fields.validate()
            check(!add.isEnabled && fields.errorField.stringValue == text.invalidLink, "Reject a non-web personal link")
            fields.urlField.stringValue = " https://example.org/paper "
            (fields.noteField.documentView as? NSTextView)?.string = "first\nsecond"
            fields.validate()
            check(fields.seoulPreview.stringValue.hasPrefix("2028-03-01 20:59") && !fields.localPreview.stringValue.isEmpty,
                  "AoE preview advances into March in Seoul")
            guard let saved = fields.validatedDeadline else { check(false, "Save link and note"); continue }
            let editor = CustomDeadlineFields(text: text, addButton: add, current: saved)
            check(saved.url?.absoluteString == "https://example.org/paper" && saved.note == "first\nsecond"
                  && editor.validatedDeadline == saved, "Reopen all stored fields including multiline memo")
            let zones = editor.timezoneField.objectValues.compactMap { $0 as? String }
            check(zones.count == Set(zones).count && ["AoE", "UTC", "Asia/Seoul", TimeZone.current.identifier,
                  "Europe/London", "Pacific/Auckland"].allSatisfy(zones.contains), "IANA, local and common zones are selectable")
            editor.timezoneField.selectItem(withObjectValue: "UTC")
            editor.comboBoxSelectionDidChange(Notification(name: NSComboBox.selectionDidChangeNotification))
            let edited = editor.validatedDeadline
            check(edited?.id == saved.id && edited?.createdAt == saved.createdAt && edited?.date == saved.date
                  && edited?.time == "23:59" && edited?.timezone == "UTC"
                  && editor.seoulPreview.stringValue.hasPrefix("2028-03-01 08:59"),
                  "Changing zone keeps the wall clock and recomputes the instant")
            editor.timezoneField.stringValue = "America/Los_Angeles"
            editor.dateField.dateValue = civil.date(from: DateComponents(year: 2027, month: 3, day: 14))!
            editor.timeField.stringValue = "02:30"
            editor.validate()
            check(!add.isEnabled && editor.validatedDeadline == nil, "Reject a time skipped by DST")
            let broken = UserDeadline(id: "broken", name: "Legacy", label: "Draft", date: "2027-02-29",
                                      time: nil, timezone: "UTC", createdAt: .now)
            let repair = CustomDeadlineFields(text: text, addButton: add, current: broken)
            check(!add.isEnabled && repair.validatedDeadline == nil, "Never silently replace an invalid stored day with today")
            repair.dateField.dateValue = fields.dateField.dateValue
            repair.dateChanged()
            check(repair.validatedDeadline?.date == "2028-02-29" && repair.validatedDeadline?.id == "broken",
                  "Explicit correction preserves identity and GMT civil dates")
        }
        for date in ["2099-12-31", "2000-01-01"] {
            let controller = makeController(date: date)
            check(controller.settings.selectedDeadline?.deadlineID == "custom-uuid", "Persist actual custom ID for \(date)")
            check(controller.resolvedSelection()?.deadlineID == "custom-uuid", "Restore custom selection for \(date)")
            let menu = controller.statusItem.menu!
            controller.menuNeedsUpdate(menu)
            let customItems = menu.items.first { $0.title == "Custom D-Days" }?.submenu?.items ?? []
            check(customItems.first?.state == .on, "Custom checkmark for \(date)")
            let original = controller.userDeadlineStore.deadlines
            controller.removeSelectedCustomDday()
            check(controller.userDeadlineStore.deadlines.isEmpty, "Remove automatically selected custom deadline for \(date)")
            controller.settings.appLanguage = date == "2099-12-31" ? .korean : .english
            controller.menuNeedsUpdate(menu)
            let undo = menu.items.first { $0.action == #selector(undoRemoveCustomDday) }
            check(undo?.title == controller.text.undoRemoval("Personal") && undo?.target === controller,
                  "Empty menu offers a localized undo action for \(date)")
            controller.undoRemoveCustomDday()
            controller.undoRemoveCustomDday()
            controller.menuNeedsUpdate(menu)
            check(controller.userDeadlineStore.deadlines == original
                  && controller.settings.selectedDeadline?.deadlineID == "custom-uuid"
                  && !menu.items.contains { $0.action == #selector(undoRemoveCustomDday) },
                  "Undo restores the selected deadline exactly once for \(date)")
            controller.settings.menuBarDisplayMode = .ddayOnly
            controller.refresh()
            let oldTitle = controller.renderedPresentation?.title
            controller.addAndSelect(UserDeadline(id: "second", name: "Second", label: "New phase",
                                                date: date, time: "12:00", timezone: "UTC", createdAt: .now))
            let button = controller.statusItem.button
            check(controller.renderedPresentation?.title == oldTitle
                  && button?.toolTip?.contains("Second · New phase") == true
                  && button?.accessibilityLabel() == button?.toolTip,
                  "Equal D-Day values still update the status description for \(date)")
            controller.menuNeedsUpdate(menu)
            let edits = menu.items.first { $0.title == controller.text.customDdays }?.submenu?.items.last?.submenu?.items ?? []
            check(edits.count == 2 && edits.first?.representedObject as? String == "custom-uuid"
                  && edits.allSatisfy { $0.action == #selector(editCustomDday(_:)) && $0.target === controller },
                  "All custom deadlines are editable independently of selection")
            let edited = UserDeadline(id: "custom-uuid", name: "Revised", label: "Draft", date: date,
                                      time: nil, timezone: "AoE", createdAt: original[0].createdAt,
                                      url: URL(string: "https://example.org/draft"), note: "Private")
            check(controller.userDeadlineStore.update(edited) && controller.resolvedSelection()?.deadlineID == "second",
                  "Editing another deadline keeps the active selection")
            controller.removeSelectedCustomDday()
            check(controller.settings.selectedDeadline?.deadlineID == "custom-uuid", "Fallback after deletion for \(date)")
            controller.menuNeedsUpdate(menu)
            check(controller.lastSelectedWebsiteURL == edited.url && menu.items.contains { $0.title == controller.text.openCustomLink },
                  "A selected custom deadline has its own link")
            check(SelectedDeadline(userDeadline: edited).title(korean: false) == "Revised · Draft",
                  "Private memo stays out of the visible status title")
            controller.undoRemoveCustomDday()
            check(controller.settings.selectedDeadline?.deadlineID == "second", "Undo reselects user deadline for \(date)")
            controller.refreshTimer?.invalidate()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        let controller = makeController()
        defer {
            controller.refreshTimer?.invalidate()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        let oldTimer = controller.refreshTimer
        let enabled = controller.loginMenuItem(status: .enabled)
        let disabled = controller.loginMenuItem(status: .notRegistered)
        let blocked = controller.loginMenuItem(status: .requiresApproval)
        check(enabled.state == .on && disabled.state == .off && enabled.action == #selector(toggleLoginItem)
              && disabled.action == enabled.action, "Open at Login reflects system registration")
        check(blocked.state == .off && blocked.title == controller.text.approveLoginItem
              && blocked.action == #selector(toggleLoginItem), "Login approval is actionable without claiming registration is enabled")
        check(controller.loginMenuItem(status: .notFound).action == nil, "Unavailable login item cannot be toggled")
        let minute = Calendar.current.dateInterval(of: .minute, for: Date())!.end
        controller.startTimer(now: minute.addingTimeInterval(13.25))
        let aligned = controller.refreshTimer
        check(oldTimer?.isValid == false && aligned?.timeInterval == 60 &&
              aligned?.fireDate == minute.addingTimeInterval(60),
              "First tick aligns to the next whole minute")
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        let afterWake = controller.refreshTimer
        check(aligned?.isValid == false && afterWake?.isValid == true, "Wake replaces the old timer")
        NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
        check(afterWake?.isValid == false && controller.refreshTimer?.isValid == true,
              "Changing the system clock realigns the timer")
        let end = ISO8601DateFormatter().date(from: "2026-12-31T12:00:00Z")!
        let paper = ConferenceDeadline(id: "full-paper", label: "Paper", date: "2026-12-30",
                                       time: nil, timezone: "AoE", type: .submission, isPrimary: true)
        let url = URL(string: "https://example.org")!
        let icme = Conference(id: "icme-2027", name: "ICME", fullName: "ICME", year: 2027, field: [],
                              subcategory: .cv, location: "", websiteUrl: url, sourceUrl: url,
                              sourceCheckedAt: "2026-12-01", timezone: "AoE", deadlines: [paper])
        check(!controller.isPastConference(icme, now: end.addingTimeInterval(-1)) &&
              controller.isPastConference(icme, now: end), "Last date-only deadline expires at its exclusive AoE boundary")
        let menu = controller.statusItem.menu!
        controller.menuNeedsUpdate(menu)
        func command(_ key: String, code: UInt16, window: NSWindow? = nil) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                             context: nil, characters: key, charactersIgnoringModifiers: key,
                             isARepeat: false, keyCode: code)!
        }
        check(menu.performKeyEquivalent(with: command("k", code: 40)), "Command-K opens the calendar from the menu")
        let window = controller.calendarWindow
        check(window?.isVisible == true && window?.title == "Conference Calendar", "Calendar opens for an empty catalog")
        window?.close()
        controller.showConferenceCalendar()
        check(controller.calendarWindow === window && window?.isVisible == true, "Calendar reopens the same window")
        let fixtureURL = URL(fileURLWithPath: "Checks/DdayCoreChecks/Resources/conferences-fixture.json")
        let emptyStore = controller.store
        controller.store = (try? ConferenceStore.load(from: fixtureURL)) ?? emptyStore
        let host = window?.contentViewController as? NSHostingController<MacCalendar>
        check(!controller.store.conferences.isEmpty && host?.rootView.store.conferences == controller.store.conferences,
              "Open calendar receives the updated catalog")
        if let conference = controller.store.conferences.first {
            controller.settings.appLanguage = .korean
            let deadline = ConferenceDeadline(id: "full-paper", label: "Full Paper", date: "2028-02-29",
                                              time: nil, timezone: "AoE", type: .submission, isPrimary: true)
            let selected = SelectedDeadline(conference: conference, deadline: deadline)
            let rows = controller.menu(selected: selected).items.compactMap { ($0.view?.subviews.first as? NSTextField)?.stringValue }
            check(rows.count == 3 && rows[1] == "본문 마감" && rows[2] == "2028-02-29 AoE · 시각 미공개",
                  "Date-only selection shows the published day and zone without a fabricated time")
            check(controller.deadlineMenuTitle(conference: conference, deadline: deadline).hasPrefix("본문 마감"),
                  "Conference submenu uses the localized deadline phase")
        }
        controller.store = emptyStore
        let languageItem = NSMenuItem()
        languageItem.representedObject = AppLanguage.korean.rawValue
        controller.selectLanguage(languageItem)
        check(window?.title == "학회 달력", "Open calendar follows the selected language")
        languageItem.representedObject = AppLanguage.english.rawValue
        controller.selectLanguage(languageItem)
        if let window {
            // Dispatch only to the hosted calendar, never to another application.
            window.contentView?.layoutSubtreeIfNeeded()
            let keys: [(String, UInt16, String)] = [("\u{F702}", 123, "previous month"),
                                                     ("\u{F703}", 124, "next month"),
                                                     ("t", 17, "today"), ("f", 3, "filter")]
            for (key, code, action) in keys {
                let event = command(key, code: code, window: window)
                check(window.performKeyEquivalent(with: event), "Hosted calendar handles \(action) shortcut")
            }
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        window?.close()
        check(menu.items.contains { $0.action == #selector(addCustomDday) }, "Empty catalog allows adding a custom deadline")
        check(menu.items.first?.isEnabled == false, "Informational menu rows remain disabled")
        let initialItems = menu.items
        for _ in 0..<5 { controller.refresh() }
        check(controller.statusItem.menu === menu && zip(initialItems, menu.items).allSatisfy { $0 === $1 }, "Refresh preserves menu and existing items")
        controller.isUpdatingConferences = true
        controller.menuNeedsUpdate(menu)
        menu.update()
        check(menu.items.first { $0.action == #selector(checkConferenceListUpdates) }?.isEnabled == false, "Menu validation keeps an in-flight update disabled")
        controller.isUpdatingConferences = false
        controller.settings.menuBarVisualStyle = .glass
        controller.startupError = NSError(domain: "fixture", code: 1)
        controller.refresh()
        let image = controller.statusItem.button!.image
        controller.refresh()
        check(controller.statusItem.button?.image === image, "Unchanged badge image is reused")
        let originalAppearance = controller.statusItem.button?.appearance
        let isDark = controller.statusItem.button!.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        controller.statusItem.button?.appearance = NSAppearance(named: isDark ? .aqua : .darkAqua)
        controller.refresh()
        check(controller.statusItem.button?.image !== image, "Menu bar appearance change invalidates the badge cache")
        controller.statusItem.button?.appearance = originalAppearance
        controller.settings.menuBarVisualStyle = .plain
        controller.refresh()
        check(controller.statusItem.button?.image == nil && controller.statusItem.button?.title == "Dday Error", "Switching to plain text clears the badge image")
        controller.menuNeedsUpdate(menu)
        check(controller.statusItem.button?.toolTip == "Dday Error", "Startup failure survives refresh")
        check(menu.items.contains { $0.action == #selector(checkConferenceListUpdates) }, "Startup failure still allows catalog recovery")
        check(menu.items.contains { $0.action == #selector(addCustomDday) }, "Startup failure still allows custom deadlines")
        check(menu.items.contains { $0.action == #selector(openPrivacyPolicy) }, "Startup failure keeps the privacy policy accessible")
        print("\(count - Int(failures))/\(count) macOS menu checks passed")
        print("DDAY_MACOS_MENU_CHECKS_COMPLETED")
        return failures == 0 ? 0 : 1
    }
}
