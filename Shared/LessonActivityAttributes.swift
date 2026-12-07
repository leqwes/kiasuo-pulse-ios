#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
import ActivityKit
import Foundation

@available(iOS 16.2, *)
public struct LessonActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var mode: String               // "active" | "break" | "before"
        public var lessonNumLabel: String
        public var subject: String
        public var shortSubject: String
        public var room: String
        public var teacher: String
        public var startDate: Date
        public var endDate: Date
        public var nextSubject: String?
        public var nextShortSubject: String?
        public var nextRoom: String?
        public var nextStartDate: Date?

        public init(
            mode: String,
            lessonNumLabel: String,
            subject: String,
            shortSubject: String,
            room: String,
            teacher: String,
            startDate: Date,
            endDate: Date,
            nextSubject: String? = nil,
            nextShortSubject: String? = nil,
            nextRoom: String? = nil,
            nextStartDate: Date? = nil
        ) {
            self.mode = mode
            self.lessonNumLabel = lessonNumLabel
            self.subject = subject
            self.shortSubject = shortSubject
            self.room = room
            self.teacher = teacher
            self.startDate = startDate
            self.endDate = endDate
            self.nextSubject = nextSubject
            self.nextShortSubject = nextShortSubject
            self.nextRoom = nextRoom
            self.nextStartDate = nextStartDate
        }

        public static func from(status: LiveScheduleStatus) -> (state: ContentState, staleDate: Date)? {
            guard let lesson = status.activityLesson,
                  let startD = status.intervalStart,
                  let endD = status.intervalEnd else {
                return nil
            }
            let mode: String
            let numLabel: String
            switch status.phase {
            case .active:
                mode = "active"
                numLabel = lesson.isConsultation ? "КОНС" : "\(lesson.num) УР"
            case .breakTime:
                mode = "break"
                numLabel = "ПЕРЕМ"
            default:
                mode = "before"
                numLabel = "1 УР"
            }

            let state = ContentState(
                mode: mode,
                lessonNumLabel: numLabel,
                subject: lesson.subject,
                shortSubject: lesson.short,
                room: lesson.room,
                teacher: lesson.teacher,
                startDate: startD,
                endDate: endD,
                nextSubject: status.activityNextSubject,
                nextShortSubject: status.activityNextShortSubject,
                nextRoom: status.activityNextRoom,
                nextStartDate: status.activityNextStartDate
            )
            return (state, endD)
        }
    }

    public var className: String

    public init(className: String = "КИАСУО") {
        self.className = className
    }
}
#endif
