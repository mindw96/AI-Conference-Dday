import SwiftUI

@main
struct DdayMobileApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = MobileAppModel()

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environmentObject(model)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { model.flushWidgetAppearanceReload() }
                }
                .task(id: scenePhase) {
                    if scenePhase == .active {
                        if let store = model.store {
                            DeadlineActivityManager.shared.refresh(store, korean: model.text.korean)
                        }
                        await model.refreshAfterActivation()
                    }
                }
        }
    }
}
