import Foundation

public struct ScheduleLesson: Identifiable, Codable, Hashable {
    public let num: Int
    public let start: String
    public let end: String
    public let subject: String
    public let short: String
    public let room: String
    public let teacher: String
    public let theme: String
    public let isConsultation: Bool

    public var id: String { "\(num)-\(subject)-\(start)" }

    public var startSeconds: Int { Self.timeToSeconds(start) }
    public var endSeconds: Int { Self.timeToSeconds(end) }

    public init(
        num: Int,
        start: String,
        end: String,
        subject: String,
        short: String,
        room: String,
        teacher: String,
        theme: String,
        isConsultation: Bool
    ) {
        self.num = num
        self.start = start
        self.end = end
        self.subject = subject
        self.short = short
        self.room = room
        self.teacher = teacher
        self.theme = theme
        self.isConsultation = isConsultation
    }

    public static func timeToSeconds(_ hhmm: String) -> Int {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return 0 }
        return parts[0] * 3600 + parts[1] * 60
    }
}

public struct ScheduleDay: Identifiable, Codable, Hashable {
    public let key: Int          // 1 = ПН ... 6 = СБ
    public let name: String
    public let short: String
    public let lessons: [ScheduleLesson]

    public var id: Int { key }

    public init(key: Int, name: String, short: String, lessons: [ScheduleLesson]) {
        self.key = key
        self.name = name
        self.short = short
        self.lessons = lessons
    }
}

public enum BellPreset: String, CaseIterable, Codable, Identifiable {
    case shift820_40 = "08:20 · 40 мин"
    case shift800_45 = "08:00 · 45 мин"
    case shift830_40 = "08:30 · 40 мин"
    case shift830_45 = "08:30 · 45 мин"
    case shift900_45 = "09:00 · 45 мин"

    public var id: String { rawValue }

    public func slot(for lessonNum: Int, firstLessonShort30: Bool = false) -> (String, String) {
        let idx = max(1, lessonNum) - 1
        let startMin: Int
        let dur: Int
        switch self {
        case .shift820_40: startMin = 8 * 60 + 20; dur = 40
        case .shift800_45: startMin = 8 * 60 + 0; dur = 45
        case .shift830_40: startMin = 8 * 60 + 30; dur = 40
        case .shift830_45: startMin = 8 * 60 + 30; dur = 45
        case .shift900_45: startMin = 9 * 60 + 0; dur = 45
        }
        let gap = 10
        if firstLessonShort30 {
            let firstDur = 30
            if idx == 0 {
                return (Self.fmt(startMin), Self.fmt(startMin + firstDur))
            }
            let s = startMin + firstDur + gap + (idx - 1) * (dur + gap)
            return (Self.fmt(s), Self.fmt(s + dur))
        }
        let s = startMin + idx * (dur + gap)
        let e = s + dur
        return (Self.fmt(s), Self.fmt(e))
    }

    public static func isShort30FirstLesson(_ subject: String) -> Bool {
        let lower = subject.lowercased()
        return lower.contains("разговоры о важном")
            || lower.contains("разваж")
            || lower.contains("горизонт")
            || lower.contains("росгор")
    }

    private static func fmt(_ mins: Int) -> String {
        String(format: "%02d:%02d", (mins / 60) % 24, mins % 60)
    }
}

public enum LivePhase: Equatable {
    case active
    case breakTime
    case before
    case done
    case weekend
    case empty
}

public struct LiveScheduleStatus {
    public let phase: LivePhase
    public let badge: String
    public let islandTitle: String
    public let headline: String
    public let subtitle: String
    public let nextHint: String?
    public let rightBadge: String
    public let progress: Double
    public let secsLeft: Int?
    public let activeLessonNum: Int?
    public let nextLessonNum: Int?
    public let targetDayKey: Int
    public let nextDayKey: Int?
    public let nextDayShort: String?
    public let intervalStart: Date?
    public let intervalEnd: Date?
    public let activityLesson: ScheduleLesson?
    public let activityNextSubject: String?
    public let activityNextShortSubject: String?
    public let activityNextRoom: String?
    public let activityNextStartDate: Date?
}

public enum ScheduleEngine {
    public static let weekdaysFull = ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"]
    public static let weekdaysShort = ["ВС", "ПН", "ВТ", "СР", "ЧТ", "ПТ", "СБ"]
    public static let monthsShort = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]

    public static func shortenSubject(_ full: String) -> String {
        let lower = full.lowercased()
        if lower.contains("разговоры о важном") { return "РазВаж" }
        if lower.contains("россия") && lower.contains("горизонт") { return "РосГор" }
        if lower.contains("алгебра") { return "Алгебра" }
        if lower.contains("геометр") { return "Геом" }
        if lower.contains("вероятност") { return "ВерСтат" }
        if lower.contains("иностранный") || lower.contains("английск") { return "Англ.яз" }
        if lower.contains("физическая культура") || lower.contains("физкульт") { return "Физ-ра" }
        if lower.contains("трудн") && lower.contains("русск") { return "ТрРусск" }
        if lower.contains("русский") { return "Рус.яз" }
        if lower.contains("литератур") { return "Литер" }
        if lower.contains("обществозн") { return "Общ" }
        if lower.contains("основы безопасности") || lower.contains("обзр") || lower.contains("обж") { return "ОБЗР" }
        if lower.contains("практикум") && lower.contains("информ") { return "ПрИнф" }
        if lower.contains("информат") { return "Инф" }
        if lower.contains("биолог") { return "Биология" }
        if lower.contains("истор") { return "История" }
        if lower.contains("географ") { return "Геогр" }
        if lower.contains("физик") { return "Физика" }
        if lower.contains("хими") { return "Химия" }
        if lower.contains("математ") { return "Матем" }
        let trimmed = full.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 9 { return trimmed }
        return String(trimmed.prefix(8)) + "."
    }

    public static func jsWeekday(from date: Date) -> Int {
        Calendar.current.component(.weekday, from: date) - 1
    }

    public static func todaySchoolKey(from date: Date, hasSaturday: Bool = false) -> Int? {
        let js = jsWeekday(from: date)
        let maxDay = hasSaturday ? 6 : 5
        return (1...maxDay).contains(js) ? js : nil
    }

    public static func weekdayFull(from date: Date) -> String {
        weekdaysFull[jsWeekday(from: date)]
    }

    public static func weekdayShort(from date: Date) -> String {
        weekdaysShort[jsWeekday(from: date)]
    }

    public static func formattedDate(from date: Date) -> String {
        let cal = Calendar.current
        let day = cal.component(.day, from: date)
        let month = cal.component(.month, from: date)
        return "\(day) \(monthsShort[max(0, min(11, month - 1))])"
    }

    public static func clockString(from date: Date) -> String {
        let cal = Calendar.current
        return String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
    }

    public static func formatCountdown(_ totalSeconds: Int) -> String {
        let s = max(0, totalSeconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return String(format: "%dч %02dм", h, m) }
        return String(format: "%02d:%02d", m, sec)
    }

    public static func currentSeconds(from date: Date) -> Int {
        let cal = Calendar.current
        return cal.component(.hour, from: date) * 3600
            + cal.component(.minute, from: date) * 60
            + cal.component(.second, from: date)
    }

    public static func dateAtSeconds(_ seconds: Int, on dayDate: Date) -> Date {
        Calendar.current.startOfDay(for: dayDate).addingTimeInterval(TimeInterval(seconds))
    }

    private static let isoKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    public static func isoDateKey(from date: Date) -> String {
        isoKeyFormatter.string(from: date)
    }

    public static func targetDate(forWeekday dayKey: Int, relativeTo now: Date) -> Date {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let curJs = jsWeekday(from: now)
        let delta = (curJs == 0) ? dayKey : (dayKey - curJs)
        return cal.date(byAdding: .day, value: delta, to: todayStart) ?? todayStart
    }

    /// Reads effective schedule days directly from SharedAppGroup (used by Widgets and AppIntents).
    public static func loadSharedEffectiveDays(relativeTo now: Date = Date()) -> (days: [Int: ScheduleDay], className: String) {
        let ud = SharedAppGroup.userDefaults
        let cls = ud.string(forKey: "kp_school_class") ?? ""
        let displayCls = cls.isEmpty ? "КИАСУО" : cls

        var baseDays: [Int: ScheduleDay] = [:]
        if let data = ud.data(forKey: "kp_schedule_days_v1"),
           let decoded = try? JSONDecoder().decode([Int: ScheduleDay].self, from: data) {
            baseDays = decoded
        }

        if let data = ud.data(forKey: "kp_schedule_overrides_v1"),
           let overrides = try? JSONDecoder().decode([String: [ScheduleLesson]].self, from: data) {
            for wd in 1...6 {
                let dk = isoDateKey(from: targetDate(forWeekday: wd, relativeTo: now))
                if let custom = overrides[dk] {
                    baseDays[wd] = ScheduleDay(
                        key: wd,
                        name: weekdaysFull[wd],
                        short: weekdaysShort[wd],
                        lessons: custom
                    )
                }
            }
        }
        return (baseDays, displayCls)
    }

    public static func liveStatus(at now: Date, days: [Int: ScheduleDay], className: String) -> LiveScheduleStatus {
        let js = jsWeekday(from: now)
        let shortWd = weekdaysShort[js]
        let fullWd = weekdaysFull[js]
        let clock = clockString(from: now)
        let hasSat = !(days[6]?.lessons.isEmpty ?? true)
        let maxDay = hasSat ? 6 : 5

        if days.values.allSatisfy({ $0.lessons.isEmpty }) {
            return LiveScheduleStatus(
                phase: .empty,
                badge: "\(shortWd) · КИАСУО PULSE",
                islandTitle: "\(shortWd) · КИАСУО PULSE",
                headline: "Войди через Госуслуги",
                subtitle: "Расписание, оценки и домашка подгрузятся автоматически",
                nextHint: nil,
                rightBadge: clock,
                progress: 0,
                secsLeft: nil,
                activeLessonNum: nil,
                nextLessonNum: nil,
                targetDayKey: 1,
                nextDayKey: nil,
                nextDayShort: nil,
                intervalStart: nil,
                intervalEnd: nil,
                activityLesson: nil,
                activityNextSubject: nil,
                activityNextShortSubject: nil,
                activityNextRoom: nil,
                activityNextStartDate: nil
            )
        }

        let firstAvailableKey = (1...maxDay).first { !(days[$0]?.lessons.isEmpty ?? true) } ?? 1

        guard let schoolKey = todaySchoolKey(from: now, hasSaturday: hasSat),
              let dayObj = days[schoolKey],
              !dayObj.lessons.isEmpty else {
            let nextDay = days[firstAvailableKey]
            let firstL = nextDay?.lessons.first
            return LiveScheduleStatus(
                phase: .weekend,
                badge: "\(shortWd) · ВЫХОДНОЙ",
                islandTitle: "\(shortWd) · ВЫХОДНОЙ",
                headline: "Сегодня \(fullWd.lowercased())",
                subtitle: firstL.map {
                    let roomPart = $0.room.isEmpty ? "" : " (каб. \($0.room))"
                    return "Ближайший урок: \(nextDay?.short ?? "ПН") \($0.start) · \($0.subject)\(roomPart)"
                } ?? "Ближайший учебный день: \(nextDay?.name ?? "Понедельник")",
                nextHint: nil,
                rightBadge: clock,
                progress: 0,
                secsLeft: nil,
                activeLessonNum: nil,
                nextLessonNum: nil,
                targetDayKey: firstAvailableKey,
                nextDayKey: firstAvailableKey,
                nextDayShort: nextDay?.short ?? "ПН",
                intervalStart: nil,
                intervalEnd: nil,
                activityLesson: nil,
                activityNextSubject: nil,
                activityNextShortSubject: nil,
                activityNextRoom: nil,
                activityNextStartDate: nil
            )
        }

        let curSec = currentSeconds(from: now)
        let lessons = dayObj.lessons

        for (i, l) in lessons.enumerated() {
            let s = l.startSeconds
            let e = l.endSeconds
            let roomStr = l.room.isEmpty ? "" : " · каб. \(l.room)"
            let teacherStr = l.teacher.isEmpty ? "" : " · \(l.teacher)"

            if curSec >= s && curSec < e {
                let pct = min(1.0, max(0.0, Double(curSec - s) / Double(max(1, e - s))))
                let left = e - curSec
                let nextL = (i + 1 < lessons.count) ? lessons[i + 1] : nil
                let label = l.isConsultation ? "КОНС" : "\(l.num) УР"
                return LiveScheduleStatus(
                    phase: .active,
                    badge: "\(dayObj.short) · СЕЙЧАС ИДЁТ · \(label)",
                    islandTitle: "\(dayObj.short) · \(label) · \(l.short)",
                    headline: l.subject,
                    subtitle: "\(l.start)–\(l.end)\(roomStr)\(teacherStr)",
                    nextHint: nextL.map { "Далее в \($0.start): \($0.subject)" } ?? "Последнее занятие на сегодня",
                    rightBadge: formatCountdown(left),
                    progress: pct,
                    secsLeft: left,
                    activeLessonNum: l.num,
                    nextLessonNum: nextL?.num,
                    targetDayKey: schoolKey,
                    nextDayKey: nil,
                    nextDayShort: nil,
                    intervalStart: dateAtSeconds(s, on: now),
                    intervalEnd: dateAtSeconds(e, on: now),
                    activityLesson: l,
                    activityNextSubject: nextL?.subject,
                    activityNextShortSubject: nextL?.short,
                    activityNextRoom: nextL?.room,
                    activityNextStartDate: nextL.map { dateAtSeconds($0.startSeconds, on: now) }
                )
            }

            if curSec < s {
                let left = s - curSec
                if i == 0 {
                    return LiveScheduleStatus(
                        phase: .before,
                        badge: "\(dayObj.short) · ДО 1 УРОКА",
                        islandTitle: "\(dayObj.short) · ДО 1 УР · \(l.short)",
                        headline: "Скоро: \(l.subject)",
                        subtitle: "Начало в \(l.start)\(roomStr)\(teacherStr)",
                        nextHint: nil,
                        rightBadge: formatCountdown(left),
                        progress: 0,
                        secsLeft: left,
                        activeLessonNum: nil,
                        nextLessonNum: l.num,
                        targetDayKey: schoolKey,
                        nextDayKey: nil,
                        nextDayShort: nil,
                        intervalStart: now,
                        intervalEnd: dateAtSeconds(s, on: now),
                        activityLesson: l,
                        activityNextSubject: l.subject,
                        activityNextShortSubject: l.short,
                        activityNextRoom: l.room,
                        activityNextStartDate: dateAtSeconds(l.endSeconds, on: now)
                    )
                }
                let prevL = lessons[i - 1]
                let prevEnd = prevL.endSeconds
                let breakPct = min(1.0, max(0.0, Double(curSec - prevEnd) / Double(max(1, s - prevEnd))))
                return LiveScheduleStatus(
                    phase: .breakTime,
                    badge: "\(dayObj.short) · ПЕРЕМЕНА",
                    islandTitle: "\(dayObj.short) · ПЕРЕМЕНА → \(l.short)",
                    headline: "Далее \(l.num) урок: \(l.subject)",
                    subtitle: "В \(l.start)\(roomStr)\(teacherStr)",
                    nextHint: nil,
                    rightBadge: formatCountdown(left),
                    progress: breakPct,
                    secsLeft: left,
                    activeLessonNum: nil,
                    nextLessonNum: l.num,
                    targetDayKey: schoolKey,
                    nextDayKey: nil,
                    nextDayShort: nil,
                    intervalStart: dateAtSeconds(prevEnd, on: now),
                    intervalEnd: dateAtSeconds(s, on: now),
                    activityLesson: l,
                    activityNextSubject: l.subject,
                    activityNextShortSubject: l.short,
                    activityNextRoom: l.room,
                    activityNextStartDate: dateAtSeconds(l.endSeconds, on: now)
                )
            }
        }

        let nextKey = (schoolKey >= maxDay) ? firstAvailableKey : (schoolKey + 1)
        let nextDay = days[nextKey] ?? days[firstAvailableKey]
        let nextFirst = nextDay?.lessons.first
        return LiveScheduleStatus(
            phase: .done,
            badge: "\(dayObj.short) · УРОКИ ЗАВЕРШЕНЫ",
            islandTitle: "\(dayObj.short) · УРОКИ ЗАВЕРШЕНЫ",
            headline: "Все занятия на \(dayObj.name.lowercased()) позади",
            subtitle: nextFirst.map { "Следующий: \(nextDay?.short ?? "ПН") \($0.start) · \($0.subject)" } ?? "Отдыхай",
            nextHint: nil,
            rightBadge: clock,
            progress: 1.0,
            secsLeft: nil,
            activeLessonNum: nil,
            nextLessonNum: nil,
            targetDayKey: schoolKey,
            nextDayKey: nextDay?.key ?? firstAvailableKey,
            nextDayShort: nextDay?.short ?? "ПН",
            intervalStart: nil,
            intervalEnd: nil,
            activityLesson: nil,
            activityNextSubject: nil,
            activityNextShortSubject: nil,
            activityNextRoom: nil,
            activityNextStartDate: nil
        )
    }
}
