import SwiftUI
import WidgetKit

@main
struct KiasuoPulseWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LessonLiveActivityWidget()
        NextLessonWidget()
        GradesSummaryWidget()
    }
}
