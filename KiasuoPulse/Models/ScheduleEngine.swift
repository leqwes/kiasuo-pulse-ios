import Foundation

struct ScheduleLesson: Identifiable, Codable, Hashable {
    let num: Int
    let start: String
    let end: String
    let subject: String
    let short: String
    let room: String
    let teacher: String
    let theme: String
    let isConsultation: Bool

    var id: String { "\(num)-\(subject)-\(start)" }

    var startSeconds: Int { Self.timeToSeconds(start) }
    var endSeconds: Int { Self.timeToSeconds(end) }

    static func timeToSeconds(_ hhmm: String) -> Int {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return 0 }
        return parts[0] * 3600 + parts[1] * 60
    }
}

struct ScheduleDay: Identifiable, Codable, Hashable {
    let key: Int          // 1 = ПН ... 6 = СБ
    let name: String
    let short: String
    let lessons: [ScheduleLesson]

    var id: Int { key }
}

enum BellPreset: String, CaseIterable, Codable, Identifiable {
    case shift820_40 = "08:20 · 40 мин"
    case shift800_45 = "08:00 · 45 мин"
    case shift830_40 = "08:30 · 40 мин"
    case shift830_45 = "08:30 · 45 мин"
    case shift900_45 = "09:00 · 45 мин"

    var id: String { rawValue }

    /// Returns (start, end) HH:mm for 1-based lesson number.
    /// If firstLessonShort30 is true (e.g. Разговоры о важном / Россия — мои горизонты), lesson 1 is 30 min.
    func slot(for lessonNum: Int, firstLessonShort30: Bool = false) -> (String, String) {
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

    static func isShort30FirstLesson(_ subject: String) -> Bool {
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

enum LivePhase: Equatable {
    case active
    case breakTime
    case before
    case done
    case weekend
    case empty
}

struct LiveScheduleStatus {
    let phase: LivePhase
    let badge: String
    let islandTitle: String
    let headline: String
    let subtitle: String
    let nextHint: String?
    let rightBadge: String
    let progress: Double
    let secsLeft: Int?
    let activeLessonNum: Int?
    let nextLessonNum: Int?
    let targetDayKey: Int
    let nextDayKey: Int?
    let nextDayShort: String?
    let intervalStart: Date?
    let intervalEnd: Date?
    let activityLesson: ScheduleLesson?
    let activityNextSubject: String?
}

enum ScheduleEngine {
    static let weekdaysFull = ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"]
    static let weekdaysShort = ["ВС", "ПН", "ВТ", "СР", "ЧТ", "ПТ", "СБ"]
    static let monthsShort = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]

    static func shortenSubject(_ full: String) -> String {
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

    static func jsWeekday(from date: Date) -> Int {
        Calendar.current.component(.weekday, from: date) - 1
    }

    static func todaySchoolKey(from date: Date, hasSaturday: Bool = false) -> Int? {
        let js = jsWeekday(from: date)
        let maxDay = hasSaturday ? 6 : 5
        return (1...maxDay).contains(js) ? js : nil
    }

    static func weekdayFull(from date: Date) -> String {
        weekdaysFull[jsWeekday(from: date)]
    }

    static func weekdayShort(from date: Date) -> String {
        weekdaysShort[jsWeekday(from: date)]
    }

    static func formattedDate(from date: Date) -> String {
        let cal = Calendar.current
        let day = cal.component(.day, from: date)
        let month = cal.component(.month, from: date)
        return "\(day) \(monthsShort[max(0, min(11, month - 1))])"
    }

    static func clockString(from date: Date) -> String {
        let cal = Calendar.current
        return String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
    }

    static func formatCountdown(_ totalSeconds: Int) -> String {
        let s = max(0, totalSeconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return String(format: "%dч %02dм", h, m) }
        return String(format: "%02d:%02d", m, sec)
    }

    static func currentSeconds(from date: Date) -> Int {
        let cal = Calendar.current
        return cal.component(.hour, from: date) * 3600
            + cal.component(.minute, from: date) * 60
            + cal.component(.second, from: date)
    }

    static func dateAtSeconds(_ seconds: Int, on dayDate: Date) -> Date {
        Calendar.current.startOfDay(for: dayDate).addingTimeInterval(TimeInterval(seconds))
    }

    private static let isoKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func isoDateKey(from date: Date) -> String {
        isoKeyFormatter.string(from: date)
    }

    /// Maps a weekday key (1=Mon..6=Sat) to the concrete calendar Date of this school week
    /// (on Sunday, maps to the upcoming week starting tomorrow Monday).
    static func targetDate(forWeekday dayKey: Int, relativeTo now: Date) -> Date {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let curJs = jsWeekday(from: now) // 0=Sun, 1=Mon..6=Sat
        let delta: Int
        if curJs == 0 {
            delta = dayKey // Sun -> Mon is +1, Tue is +2 ...
        } else {
            delta = dayKey - curJs
        }
        return cal.date(byAdding: .day, value: delta, to: todayStart) ?? todayStart
    }

    static func liveStatus(at now: Date, days: [Int: ScheduleDay], className: String) -> LiveScheduleStatus {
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
                activityNextSubject: nil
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
                activityNextSubject: nil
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
                    activityNextSubject: nextL?.subject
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
                        activityNextSubject: nil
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
                    activityNextSubject: l.subject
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
            activityNextSubject: nil
        )
    }
}
