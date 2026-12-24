import SwiftUI
import WidgetKit

// WidgetBundleBuilder can't select mutually exclusive configurations with an else branch.
// Register exactly one Live Activity for the same attributes on every supported release.
@main
enum DdayWidgetsBundle {
    @MainActor static func main() {
        if #available(iOSApplicationExtension 18, *) {
            MirroredBundle.main()
        } else {
            LegacyBundle.main()
        }
    }
}

@available(iOSApplicationExtension 18, *)
private struct MirroredBundle: WidgetBundle {
    var body: some Widget {
        DeadlineWidget()
        MirroredDeadlineLiveActivityWidget()
    }
}

private struct LegacyBundle: WidgetBundle {
    var body: some Widget {
        DeadlineWidget()
        DeadlineLiveActivityWidget()
    }
}
