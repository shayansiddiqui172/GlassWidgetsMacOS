import SwiftUI
import WidgetKit

@main
struct GlassWidgetsBundle: WidgetBundle {
    init() {
        FontRegistry.register()
    }

    var body: some Widget {
        ClockWidget()
        MusicWidget()
        WeatherWidget()
        TaoWidget()
    }
}
