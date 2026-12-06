#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
import ActivityKit
import Foundation

@available(iOS 16.2, *)
public struct LessonActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var mode: String          // "active" | "break" | "before"
        public var lessonNumLabel: String
        public var subject: String
        public var shortSubject: String
        public var room: String
        public var teacher: String
        public var startDate: Date
        public var endDate: Date
        public var nextSubject: String?

        public init(
            mode: String,
            lessonNumLabel: String,
            subject: String,
            shortSubject: String,
            room: String,
            teacher: String,
            startDate: Date,
            endDate: Date,
            nextSubject: String? = nil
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
        }
    }

    public var className: String

    public init(className: String = "КИАСУО") {
        self.className = className
    }
}
#endif
