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
                let calendarItems = menu.items.filter { $0.action == #selector(showConferenceCalendar) }
                check(calendarItems.count == 1 && calendarItems.first?.target === controller
                      && calendarItems.first?.title == (language == .korean ? "학회 달력" : "Conference Calendar")
                      && calendarItems.first?.isEnabled == true,
                      "Accessible calendar in \(language) \(date == nil ? "empty" : "selected") menu")
                controller.refreshTimer?.invalidate()
                NSStatusBar.system.removeStatusItem(controller.statusItem)
            }
        }
        for date in ["2099-12-31", "2000-01-01"] {
            let controller = makeController(date: date)
            check(controller.settings.selectedDeadline?.deadlineID == "custom-uuid", "Persist actual custom ID for \(date)")
            check(controller.resolvedSelection()?.deadlineID == "custom-uuid", "Restore custom selection for \(date)")
            let menu = controller.statusItem.menu!
            controller.menuNeedsUpdate(menu)
            let customItems = menu.items.first { $0.title == "Custom D-Days" }?.submenu?.items ?? []
            check(customItems.first?.state == .on, "Custom checkmark for \(date)")
            controller.removeSelectedCustomDday()
            check(controller.userDeadlineStore.deadlines.isEmpty, "Remove automatically selected custom deadline for \(date)")
            controller.refreshTimer?.invalidate()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        let controller = makeController()
        defer {
            controller.refreshTimer?.invalidate()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        let menu = controller.statusItem.menu!
        controller.menuNeedsUpdate(menu)
        controller.showConferenceCalendar()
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
        controller.store = emptyStore
        let languageItem = NSMenuItem()
        languageItem.representedObject = AppLanguage.korean.rawValue
        controller.selectLanguage(languageItem)
        check(window?.title == "학회 달력", "Open calendar follows the selected language")
        languageItem.representedObject = AppLanguage.english.rawValue
        controller.selectLanguage(languageItem)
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
