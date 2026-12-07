import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Next Lesson / Schedule Widget

struct NextLessonEntry: TimelineEntry {
    let date: Date
    let className: String
    let status: LiveScheduleStatus
    let upcomingLessons: [ScheduleLesson]
}

struct NextLessonProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextLessonEntry {
        makeEntry(at: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (NextLessonEntry) -> Void) {
        completion(makeEntry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextLessonEntry>) -> Void) {
        let now = Date()
        let (days, _) = ScheduleEngine.loadSharedEffectiveDays(relativeTo: now)

        var dates: [Date] = [now]
        let hasSat = !(days[6]?.lessons.isEmpty ?? true)
        if let wd = ScheduleEngine.todaySchoolKey(from: now, hasSaturday: hasSat),
           let today = days[wd] {
            for lesson in today.lessons {
                let sDate = ScheduleEngine.dateAtSeconds(lesson.startSeconds, on: now)
                let eDate = ScheduleEngine.dateAtSeconds(lesson.endSeconds, on: now)
                if sDate > now { dates.append(sDate) }
                if eDate > now { dates.append(eDate) }
            }
        }

        // Deduplicate & sort transition timestamps
        let uniqueDates = Array(Set(dates)).sorted()
        let entries = uniqueDates.map { makeEntry(at: $0) }
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }

    private func makeEntry(at date: Date) -> NextLessonEntry {
        let (days, className) = ScheduleEngine.loadSharedEffectiveDays(relativeTo: date)
        let status = ScheduleEngine.liveStatus(at: date, days: days, className: className)
        let curSec = ScheduleEngine.currentSeconds(from: date)
        let targetLessons = days[status.targetDayKey]?.lessons ?? []
        let upcoming: [ScheduleLesson]
        if status.phase == .done || status.phase == .weekend {
            upcoming = Array((days[status.nextDayKey ?? status.targetDayKey]?.lessons ?? []).prefix(3))
        } else {
            upcoming = Array(targetLessons.filter { $0.endSeconds > curSec }.prefix(3))
        }
        return NextLessonEntry(date: date, className: className, status: status, upcomingLessons: upcoming)
    }
}

struct NextLessonWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextLessonEntry

    private let bgColor = Color(red: 8/255, green: 8/255, blue: 12/255)
    private let accentRed = Color(red: 215/255, green: 25/255, blue: 33/255)
    private let accentAmber = Color(red: 251/255, green: 191/255, blue: 36/255)

    private var phaseAccent: Color {
        switch entry.status.phase {
        case .active: return accentRed
        case .breakTime, .before: return accentAmber
        default: return .white.opacity(0.55)
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                accessoryView
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .containerBackground(bgColor, for: .widget)
    }

    private var accessoryView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(entry.status.badge)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let s = entry.status.intervalStart, let e = entry.status.intervalEnd, s <= e {
                    Text(timerInterval: s...e, countsDown: true)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                }
            }
            Text(entry.status.headline)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(entry.status.subtitle)
                .font(.system(size: 10))
                .opacity(0.75)
                .lineLimit(1)
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(phaseAccent).frame(width: 7, height: 7)
                Text(entry.className)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
                Spacer()
                Button(intent: RefreshKiasuoIslandIntent()) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            Text(entry.status.headline)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(2)

            Text(entry.status.subtitle)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.62))
                .lineLimit(2)

            Spacer(minLength: 2)

            if let s = entry.status.intervalStart, let e = entry.status.intervalEnd, s <= e {
                HStack {
                    Text(entry.status.phase == .active ? "ДО ЗВОНКА" : "ДО УРОКА")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                    Text(timerInterval: s...e, countsDown: true)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(phaseAccent)
                        .monospacedDigit()
                }
            } else {
                Text(entry.status.badge)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
    }

    private var mediumView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(phaseAccent).frame(width: 7, height: 7)
                    Text(entry.status.badge)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.68))
                        .lineLimit(1)
                }

                Text(entry.status.headline)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text(entry.status.subtitle)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)

                Spacer(minLength: 0)

                if let s = entry.status.intervalStart, let e = entry.status.intervalEnd, s <= e {
                    Text(timerInterval: s...e, countsDown: true)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundColor(phaseAccent)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("РАСПИСАНИЕ")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                    Button(intent: RefreshKiasuoIslandIntent()) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }

                if entry.upcomingLessons.isEmpty {
                    Text("Открой КИАСУО для синка")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))
                } else {
                    ForEach(entry.upcomingLessons) { lesson in
                        HStack(spacing: 5) {
                            Text(lesson.start)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.5))
                            Text(lesson.short)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if !lesson.room.isEmpty {
                                Text(lesson.room)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.55))
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct NextLessonWidget: Widget {
    let kind = "NextLessonWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NextLessonProvider()) { entry in
            NextLessonWidgetView(entry: entry)
        }
        .configurationDisplayName("Текущий урок")
        .description("Показывает текущий урок, перемену и обратный отсчёт до звонка.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - Grades Summary Widget

struct GradesWidgetEntry: TimelineEntry {
    let date: Date
    let className: String
    let average: Double?
    let totalCount: Int
    let recentGrades: [GradeItem]
    let lastSyncAt: Date?
}

struct GradesWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> GradesWidgetEntry {
        loadEntry(at: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (GradesWidgetEntry) -> Void) {
        completion(loadEntry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GradesWidgetEntry>) -> Void) {
        let now = Date()
        let entry = loadEntry(at: now)
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry(at date: Date) -> GradesWidgetEntry {
        let ud = SharedAppGroup.userDefaults
        let cls = ud.string(forKey: "kp_school_class") ?? ""
        let displayCls = cls.isEmpty ? "КИАСУО" : cls
        let lastSync = ud.object(forKey: "kp_last_sync_at") as? Date

        var grades: [GradeItem] = []
        if let data = ud.data(forKey: "kp_cached_grades_v1"),
           let decoded = try? JSONDecoder().decode([GradeItem].self, from: data) {
            grades = decoded
        }

        let numeric = grades.compactMap(\.numericValue)
        let avg = numeric.isEmpty ? nil : (numeric.reduce(0, +) / Double(numeric.count))
        let recent = grades
            .filter { $0.numericValue != nil }
            .sorted { a, b in
                if a.dateStr != b.dateStr { return a.dateStr > b.dateStr }
                return a.updatedAt > b.updatedAt
            }

        return GradesWidgetEntry(
            date: date,
            className: displayCls,
            average: avg,
            totalCount: grades.count,
            recentGrades: Array(recent.prefix(4)),
            lastSyncAt: lastSync
        )
    }
}

struct GradesSummaryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GradesWidgetEntry

    private let bgColor = Color(red: 8/255, green: 8/255, blue: 12/255)
    private let accentRed = Color(red: 215/255, green: 25/255, blue: 33/255)

    private func gradeColor(_ val: String) -> Color {
        if val.hasPrefix("5") { return Color(red: 52/255, green: 211/255, blue: 153/255) }
        if val.hasPrefix("4") { return Color(red: 56/255, green: 189/255, blue: 248/255) }
        if val.hasPrefix("3") { return Color(red: 251/255, green: 191/255, blue: 36/255) }
        return Color(red: 248/255, green: 113/255, blue: 113/255)
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumGradesView
            } else {
                smallGradesView
            }
        }
        .containerBackground(bgColor, for: .widget)
    }

    private var smallGradesView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("ОЦЕНКИ · \(entry.className)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                Spacer()
                Button(intent: RefreshKiasuoIslandIntent()) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            Text(entry.average.map { String(format: "%.2f", $0) } ?? "—")
                .font(.system(size: 32, weight: .bold, design: .monospaced))
                .foregroundColor(.white)

            Spacer(minLength: 2)

            if let latest = entry.recentGrades.first {
                HStack(spacing: 6) {
                    Text(latest.value)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(gradeColor(latest.value))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(gradeColor(latest.value).opacity(0.18)))
                    Text(ScheduleEngine.shortenSubject(latest.subject))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
            } else {
                Text("Нет оценок")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
            }
        }
    }

    private var mediumGradesView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(accentRed).frame(width: 7, height: 7)
                    Text("СРЕДНИЙ БАЛЛ")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.6))
                }
                Text(entry.average.map { String(format: "%.2f", $0) } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Spacer(minLength: 0)
                Text("\(entry.totalCount) оц. · \(entry.className)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
            }
            .frame(maxWidth: 125, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("ПОСЛЕДНИЕ")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                    Button(intent: RefreshKiasuoIslandIntent()) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }
                if entry.recentGrades.isEmpty {
                    Text("Войди в КИАСУО")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))
                } else {
                    ForEach(entry.recentGrades) { g in
                        HStack(spacing: 6) {
                            Text(g.value)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(gradeColor(g.value))
                                .frame(width: 22)
                            Text(ScheduleEngine.shortenSubject(g.subject))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(g.shortDate)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct GradesSummaryWidget: Widget {
    let kind = "GradesSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GradesWidgetProvider()) { entry in
            GradesSummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("Оценки КИАСУО")
        .description("Средний балл и последние оценки прямо на экране «Домой».")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
