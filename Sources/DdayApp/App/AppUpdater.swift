import AppKit
import Foundation
#if !APP_STORE
import Sparkle
#endif

@MainActor
final class AppUpdater {
    #if !APP_STORE
    private let updaterController: SPUStandardUpdaterController

    init() {
        self.updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }
    #endif

    func menuItem(title: String) -> NSMenuItem? {
        #if APP_STORE
        return nil
        #else
        let item = NSMenuItem(
            title: title,
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        item.target = updaterController
        item.isEnabled = updaterController.updater.canCheckForUpdates
        return item
        #endif
    }
}
