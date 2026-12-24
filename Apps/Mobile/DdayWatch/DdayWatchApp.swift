import SwiftUI

@main
struct DdayWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var connectivity = WatchDeadlineConnectivity.shared

    init() {
        WatchDeadlineConnectivity.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchDeadlineView(
                state: connectivity.state,
                receivedAt: connectivity.receivedAt
            )
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    connectivity.activate()
                }
            }
        }
        .backgroundTask(.watchConnectivity) {
            await WatchDeadlineConnectivity.shared.handleBackgroundTransfer()
        }
    }
}
