import AppIntents
import Foundation
import WidgetKit

#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
import ActivityKit
#endif

#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
public struct RefreshKiasuoIslandIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Обновить островок КИАСУО"
    public static var description = IntentDescription(
        "Пересчитывает текущий урок/перемену в Dynamic Island, обновляет виджеты и при необходимости проверяет оценки."
    )
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await Self.executeRefresh()
        return .result()
    }

    public static func executeRefresh() async {
        let now = Date()
        let (days, className) = ScheduleEngine.loadSharedEffectiveDays(relativeTo: now)
        let status = ScheduleEngine.liveStatus(at: now, days: days, className: className)

        let activities = Activity<LessonActivityAttributes>.activities
        if !activities.isEmpty {
            if let built = LessonActivityAttributes.ContentState.from(status: status) {
                let content = ActivityContent(state: built.state, staleDate: built.staleDate)
                for activity in activities {
                    await activity.update(content)
                }
            } else {
                // Lessons for the day ended or weekend -> dismiss Live Activity immediately
                for activity in activities {
                    let finalContent = ActivityContent(state: activity.content.state, staleDate: nil)
                    await activity.end(finalContent, dismissalPolicy: .immediate)
                }
            }
        }

        // Lightweight background grades check if >15 minutes passed since last check
        _ = await KiasuoSessionClient.shared.performLightweightGradeCheck(minIntervalSeconds: 15 * 60)

        // Refresh all Home Screen / Lock Screen widgets
        WidgetCenter.shared.reloadAllTimelines()
    }
}
#else
public struct RefreshKiasuoIslandIntent: AppIntent {
    public static var title: LocalizedStringResource = "Обновить островок КИАСУО"
    public static var description = IntentDescription(
        "Пересчитывает расписание, обновляет виджеты и при необходимости проверяет оценки."
    )
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        _ = await KiasuoSessionClient.shared.performLightweightGradeCheck(minIntervalSeconds: 15 * 60)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif
