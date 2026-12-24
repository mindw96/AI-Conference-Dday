import DdayCore
import SwiftUI

struct MobileRootView: View {
    @EnvironmentObject private var model: MobileAppModel
    @State private var selectedTab: AppTab = .home

    private enum AppTab: Hashable {
        case home, conferences, calendar, customDeadlines, settings
    }

    @State private var presented: LiveDeadlineKey?
    @ObservedObject private var router = DdayShortcutRouter.shared

    var body: some View {
        tabs
            .sensoryFeedback(.selection, trigger: model.lastChange?.id) { _, id in
                id != nil && model.lastChange?.removed == nil
            }
            .onOpenURL { DdayShortcutRouter.open($0) }
            .onReceive(router.$destination.compactMap { $0 }) { destination in
                selectedTab = .calendar
                switch destination {
                case .calendar: presented = nil
                case .deadline(let key): presented = key
                }
                Task { @MainActor in router.destination = nil }
            }
            .task(id: model.store?.conferences) {
                DdayShortcuts.updateAppShortcutParameters()
                if let store = model.store {
                    DeadlineActivityManager.shared.refresh(store, korean: model.text.korean)
                }
            }
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $selectedTab) {
                Tab(model.text.homeTab, systemImage: "house", value: AppTab.home) {
                    HomeScreen()
                }
                Tab(model.text.conferencesTab, systemImage: "list.bullet", value: AppTab.conferences) {
                    ConferenceBrowserScreen()
                }
                Tab(model.text.calendarTab, systemImage: "calendar", value: AppTab.calendar) {
                    calendarScreen
                }
                Tab(model.text.customTab, systemImage: "plus.square", value: AppTab.customDeadlines) {
                    CustomDeadlinesScreen()
                }
                Tab(model.text.settingsTab, systemImage: "gearshape", value: AppTab.settings) {
                    SettingsScreen()
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            legacyTabs
        }
    }

    private var legacyTabs: some View {
        TabView(selection: $selectedTab) {
            HomeScreen()
                .tabItem {
                    Label(model.text.homeTab, systemImage: "house")
                }
                .tag(AppTab.home)

            ConferenceBrowserScreen()
                .tabItem {
                    Label(model.text.conferencesTab, systemImage: "list.bullet")
                }
                .tag(AppTab.conferences)

            calendarScreen
                .tabItem {
                    Label(model.text.calendarTab, systemImage: "calendar")
                }
                .tag(AppTab.calendar)

            CustomDeadlinesScreen()
                .tabItem {
                    Label(model.text.customTab, systemImage: "plus.square")
                }
                .tag(AppTab.customDeadlines)

            SettingsScreen()
                .tabItem {
                    Label(model.text.settingsTab, systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
    }

    @ViewBuilder private var calendarScreen: some View {
        if let store = model.store {
            // The wide calendar owns a navigation stack for each pane.
            DeadlineCalendarScreen(store: store, korean: model.text.korean, presented: $presented)
        } else {
            ContentUnavailableView(
                model.text.conferenceDataUnavailable,
                systemImage: "calendar.badge.exclamationmark",
                description: model.errorMessage.map { Text($0) }
            )
        }
    }
}

#Preview {
    MobileRootView()
        .environmentObject(MobileAppModel())
}
