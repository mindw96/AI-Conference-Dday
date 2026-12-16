import AppKit
import Combine
import DdayCore
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarController: MenuBarController?
    private var routing: AnyCancellable?

    func applicationDidBecomeActive(_ notification: Notification) {
        menuBarController?.refreshLiveDeadline()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { DdayShortcutRouter.open(url) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        do {
            guard let dataURL = Self.conferenceDataURL() else {
                throw AppError.missingBundledData
            }

            let conferenceDataUpdater = ConferenceDataUpdater()
            let store = try conferenceDataUpdater.loadPreferred(bundledURL: dataURL)
            menuBarController = MenuBarController(
                store: store,
                calculator: DeadlineCalculator(),
                settings: SettingsStore(),
                userDeadlineStore: UserDeadlineStore(),
                conferenceDataUpdater: conferenceDataUpdater
            )
        } catch {
            menuBarController = MenuBarController.fallback(error: error)
        }
        DdayShortcuts.updateAppShortcutParameters()
        routing = DdayShortcutRouter.shared.$destination.compactMap { $0 }.sink { [weak self] destination in
            Task { @MainActor in
                self?.menuBarController?.open(destination)
                DdayShortcutRouter.shared.destination = nil
            }
        }
    }

    private static func conferenceDataURL() -> URL? {
        if let appResourceURL = Bundle.main.resourceURL?.appendingPathComponent("conferences.json"),
           FileManager.default.fileExists(atPath: appResourceURL.path) {
            return appResourceURL
        }

        #if SWIFT_PACKAGE
        return Bundle.module.url(forResource: "conferences", withExtension: "json")
        #else
        return nil
        #endif
    }
}

private enum AppError: Error {
    case missingBundledData
}
