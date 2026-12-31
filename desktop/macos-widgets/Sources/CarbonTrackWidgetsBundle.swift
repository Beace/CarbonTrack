import SwiftUI
import WidgetKit

@main
struct CarbonTrackWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CarbonTrackOverviewWidget()
        CarbonTrackReadinessWidget()
    }
}
