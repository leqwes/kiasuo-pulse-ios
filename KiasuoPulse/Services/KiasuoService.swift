import CryptoKit
import Foundation
import UserNotifications

#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
final class KiasuoStore: ObservableObject {
    static let shared = KiasuoStore()

    @Published var profiles: [StudentProfile] = []
    @Published var studentId: String = ""
    @Published var studentName: String = ""
    @Published var schoolClass: String = ""
    @Published var schoolName: String = ""

    @Published var studyPeriods: [StudyPeriodItem] = []
    @Published var periodId: String = ""

    @Published var scheduleDays: [Int: ScheduleDay] = [:]
    @Published var scheduleOverrides: [String: [ScheduleLesson]] = [:]  // "YYYY-MM-DD" -> overridden lessons
    @Published var bellPreset: BellPreset = .shift820_40

    @Published var grades: [GradeItem] = []
    @Published var subjects: [SubjectGrades] = []
    @Published var overallAverage: Double? = nil
    @Published var finalClasses: [String: FinalClassGrades] = [:]
    @Published var homeworks: [HomeworkItem] = []
    @Published var customTasks: [CustomTask] = []

    @Published var bearerToken: String = ""
    @Published var class10Id: String = ""
    @Published var class11Id: String = ""

    @Published var isSyncing: Bool = false
    @Published var lastSyncAt: Date? = nil
    @Published var statusMessage: String = ""
    @Published var authExpired: Bool = false
    @Published var notificationsAllowed: Bool = false
    @Published var showLoginSheet: Bool = false
    @Published var loginSheetMode: LoginSheetMode = .auth
    @Published var isSilentRefreshing: Bool = false
    @Published var silentRefreshTrigger: Int = 0
    @Published var isLiveActivityRunning: Bool = false

    private var silentRefreshTimeoutTask: Task<Void, Never>? = nil

    enum LoginSheetMode {
        case auth
        case captureFinals
    }

    private let defaults = UserDefaults.standard
    private let tokenKey = "kp_bearer_token"
    private let studentKey = "kp_student_id"
    private let studentNameKey = "kp_student_name"
    private let schoolClassKey = "kp_school_class"
    private let schoolNameKey = "kp_school_name"
    private let profilesKey = "kp_profiles_v1"
    private let periodsKey = "kp_periods_v1"
    private let periodKey = "kp_period_id"
    private let class10Key = "kp_class10_id"
    private let class11Key = "kp_class11_id"
    private let bellPresetKey = "kp_bell_preset"
    private let scheduleDaysKey = "kp_schedule_days_v1"
    private let scheduleOverridesKey = "kp_schedule_overrides_v1"
    private let gradesKey = "kp_cached_grades_v1"
    private let finalsKey = "kp_cached_finals_v1"
    private let hwKey = "kp_cached_hw_v1"
    private let doneHwKey = "kp_done_hw_ids_v1"
    private let tasksKey = "kp_custom_tasks_v1"
    private let lastSyncKey = "kp_last_sync_at"

    private var doneHomeworkIds: Set<Int> = []

    private init() {
        loadPersistedState()
        refreshNotificationAuthStatus()
        syncLiveActivityRunningFlag()
    }

    var displayClass: String {
        schoolClass.isEmpty ? "КИАСУО" : schoolClass
    }

    var currentPeriodName: String {
        studyPeriods.first(where: { $0.id == periodId })?.text ?? "Текущий период"
    }

    var hasSaturdayClasses: Bool {
        !(scheduleDays[6]?.lessons.isEmpty ?? true)
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        bearerToken = defaults.string(forKey: tokenKey) ?? ""
        studentId = defaults.string(forKey: studentKey) ?? ""
        studentName = defaults.string(forKey: studentNameKey) ?? ""
        schoolClass = defaults.string(forKey: schoolClassKey) ?? ""
        schoolName = defaults.string(forKey: schoolNameKey) ?? ""
        periodId = defaults.string(forKey: periodKey) ?? ""
        class10Id = defaults.string(forKey: class10Key) ?? ""
        class11Id = defaults.string(forKey: class11Key) ?? ""

        if let rawPreset = defaults.string(forKey: bellPresetKey),
           let preset = BellPreset(rawValue: rawPreset) {
            bellPreset = preset
        }
        if let ts = defaults.object(forKey: lastSyncKey) as? Date {
            lastSyncAt = ts
        }
        if let doneArr = defaults.array(forKey: doneHwKey) as? [Int] {
            doneHomeworkIds = Set(doneArr)
        }
        if let data = defaults.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([StudentProfile].self, from: data) {
            profiles = decoded
        }
        if let data = defaults.data(forKey: periodsKey),
           let decoded = try? JSONDecoder().decode([StudyPeriodItem].self, from: data) {
            studyPeriods = decoded
        }
        if let data = defaults.data(forKey: scheduleDaysKey),
           let decoded = try? JSONDecoder().decode([Int: ScheduleDay].self, from: data) {
            scheduleDays = decoded
        }
        if let data = defaults.data(forKey: scheduleOverridesKey),
           let decoded = try? JSONDecoder().decode([String: [ScheduleLesson]].self, from: data) {
            // Auto-prune overrides older than 2 days so next week automatically reverts to KIASUO
            let cutoff = ScheduleEngine.isoDateKey(from: Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date())
            scheduleOverrides = decoded.filter { $0.key >= cutoff }
        }
        if let data = defaults.data(forKey: finalsKey),
           let decoded = try? JSONDecoder().decode([String: FinalClassGrades].self, from: data) {
            finalClasses = decoded
        }
        if let data = defaults.data(forKey: gradesKey),
           let decoded = try? JSONDecoder().decode([GradeItem].self, from: data) {
            grades = decoded
            rebuildSubjects()
        }
        if let data = defaults.data(forKey: hwKey),
           let decoded = try? JSONDecoder().decode([HomeworkItem].self, from: data) {
            homeworks = decoded.map { hw in
                var copy = hw
                copy.done = doneHomeworkIds.contains(hw.id)
                return copy
            }
        }
        if let data = defaults.data(forKey: tasksKey),
           let decoded = try? JSONDecoder().decode([CustomTask].self, from: data) {
            customTasks = decoded
        }
    }

    private func persistProfile() {
        defaults.set(studentId, forKey: studentKey)
        defaults.set(studentName, forKey: studentNameKey)
        defaults.set(schoolClass, forKey: schoolClassKey)
        defaults.set(schoolName, forKey: schoolNameKey)
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: profilesKey)
        }
    }

    private func persistPeriods() {
        defaults.set(periodId, forKey: periodKey)
        if let data = try? JSONEncoder().encode(studyPeriods) {
            defaults.set(data, forKey: periodsKey)
        }
    }

    private func persistSchedule() {
        if let data = try? JSONEncoder().encode(scheduleDays) {
            defaults.set(data, forKey: scheduleDaysKey)
        }
    }

    private func persistOverrides() {
        if let data = try? JSONEncoder().encode(scheduleOverrides) {
            defaults.set(data, forKey: scheduleOverridesKey)
        }
    }

    func effectiveDays(relativeTo now: Date = Date()) -> [Int: ScheduleDay] {
        var result = scheduleDays
        for wd in 1...6 {
            let dateKey = ScheduleEngine.isoDateKey(from: ScheduleEngine.targetDate(forWeekday: wd, relativeTo: now))
            if let customLessons = scheduleOverrides[dateKey] {
                result[wd] = ScheduleDay(
                    key: wd,
                    name: ScheduleEngine.weekdaysFull[wd],
                    short: ScheduleEngine.weekdaysShort[wd],
                    lessons: customLessons
                )
            }
        }
        return result
    }

    func hasOverride(forWeekday dayKey: Int, relativeTo now: Date = Date()) -> Bool {
        let dateKey = ScheduleEngine.isoDateKey(from: ScheduleEngine.targetDate(forWeekday: dayKey, relativeTo: now))
        return scheduleOverrides[dateKey] != nil
    }

    var allKnownLessons: [ScheduleLesson] {
        scheduleDays.values.flatMap(\.lessons)
    }

    var allKnownSubjectNames: [String] {
        let fromSched = scheduleDays.values.flatMap(\.lessons).map(\.subject)
        let fromGrades = subjects.map(\.subject)
        return Array(Set(fromSched + fromGrades)).sorted()
    }

    func saveDayOverride(forWeekday dayKey: Int, items: [ParsedPhotoLesson], relativeTo now: Date = Date()) {
        let dateKey = ScheduleEngine.isoDateKey(from: ScheduleEngine.targetDate(forWeekday: dayKey, relativeTo: now))
        let isShort30 = items.first.map { BellPreset.isShort30FirstLesson($0.subject) } ?? false

        let built: [ScheduleLesson] = items.enumerated().map { idx, item in
            let num = idx + 1
            let (s, e) = bellPreset.slot(for: num, firstLessonShort30: isShort30)
            return ScheduleLesson(
                num: num,
                start: s,
                end: e,
                subject: item.subject.trimmingCharacters(in: .whitespacesAndNewlines),
                short: ScheduleEngine.shortenSubject(item.subject),
                room: item.room.trimmingCharacters(in: .whitespacesAndNewlines),
                teacher: item.teacher.trimmingCharacters(in: .whitespacesAndNewlines),
                theme: "",
                isConsultation: item.subject.lowercased().contains("консультац")
            )
        }
        scheduleOverrides[dateKey] = built
        persistOverrides()
        updateLiveActivityIfRunning(at: now)
        statusMessage = "Замены сохранены на \(dateKey)"
    }

    func clearDayOverride(forWeekday dayKey: Int, relativeTo now: Date = Date()) {
        let dateKey = ScheduleEngine.isoDateKey(from: ScheduleEngine.targetDate(forWeekday: dayKey, relativeTo: now))
        scheduleOverrides.removeValue(forKey: dateKey)
        persistOverrides()
        updateLiveActivityIfRunning(at: now)
        statusMessage = "Возвращено расписание КИАСУО"
    }

    private func persistGrades() {
        if let data = try? JSONEncoder().encode(grades) {
            defaults.set(data, forKey: gradesKey)
        }
    }

    private func persistHomeworks() {
        if let data = try? JSONEncoder().encode(homeworks) {
            defaults.set(data, forKey: hwKey)
        }
        defaults.set(Array(doneHomeworkIds), forKey: doneHwKey)
    }

    private func persistTasks() {
        if let data = try? JSONEncoder().encode(customTasks) {
            defaults.set(data, forKey: tasksKey)
        }
    }

    private func persistFinals() {
        if let data = try? JSONEncoder().encode(finalClasses) {
            defaults.set(data, forKey: finalsKey)
        }
    }

    func setBellPreset(_ preset: BellPreset) {
        bellPreset = preset
        defaults.set(preset.rawValue, forKey: bellPresetKey)
        var updated: [Int: ScheduleDay] = [:]
        for (k, day) in scheduleDays {
            let short30 = day.lessons.first.map { $0.num == 1 && BellPreset.isShort30FirstLesson($0.subject) } ?? false
            let newLessons = day.lessons.map { l in
                let (s, e) = preset.slot(for: l.num, firstLessonShort30: short30)
                return ScheduleLesson(
                    num: l.num, start: s, end: e, subject: l.subject, short: l.short,
                    room: l.room, teacher: l.teacher, theme: l.theme, isConsultation: l.isConsultation
                )
            }
            updated[k] = ScheduleDay(key: day.key, name: day.name, short: day.short, lessons: newLessons)
        }
        scheduleDays = updated
        persistSchedule()

        // Also recompute times in active date overrides
        var updatedOverrides: [String: [ScheduleLesson]] = [:]
        for (dk, list) in scheduleOverrides {
            let short30 = list.first.map { $0.num == 1 && BellPreset.isShort30FirstLesson($0.subject) } ?? false
            updatedOverrides[dk] = list.map { l in
                let (s, e) = preset.slot(for: l.num, firstLessonShort30: short30)
                return ScheduleLesson(
                    num: l.num, start: s, end: e, subject: l.subject, short: l.short,
                    room: l.room, teacher: l.teacher, theme: l.theme, isConsultation: l.isConsultation
                )
            }
        }
        scheduleOverrides = updatedOverrides
        persistOverrides()
    }

    func selectPeriod(_ newPeriodId: String) {
        guard !newPeriodId.isEmpty, newPeriodId != periodId else { return }
        periodId = newPeriodId
        defaults.set(newPeriodId, forKey: periodKey)
        Task { await syncAll(notifyNew: false) }
    }

    func selectProfile(_ profile: StudentProfile) {
        studentId = profile.id
        studentName = profile.fullName
        schoolClass = profile.schoolClass
        schoolName = profile.schoolName
        periodId = ""
        grades = []
        subjects = []
        scheduleDays = [:]
        homeworks = []
        finalClasses = [:]
        persistProfile()
        Task { await syncAll(notifyNew: false) }
    }

    func signOut() {
        bearerToken = ""
        studentId = ""
        studentName = ""
        schoolClass = ""
        schoolName = ""
        periodId = ""
        class10Id = ""
        class11Id = ""
        profiles = []
        studyPeriods = []
        scheduleDays = [:]
        grades = []
        subjects = []
        overallAverage = nil
        finalClasses = [:]
        homeworks = []
        lastSyncAt = nil
        authExpired = false
        statusMessage = "Вышли из аккаунта"

        for key in [tokenKey, studentKey, studentNameKey, schoolClassKey, schoolNameKey,
                    profilesKey, periodsKey, periodKey, class10Key, class11Key,
                    scheduleDaysKey, gradesKey, finalsKey, hwKey, lastSyncKey] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - JWT Helpers

    var tokenExpiryDate: Date? {
        let raw = cleanedToken(bearerToken)
        let parts = raw.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? TimeInterval else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    var tokenStatusText: String {
        guard !cleanedToken(bearerToken).isEmpty else {
            return "Не выполнен вход через Госуслуги"
        }
        if isSilentRefreshing {
            return "Обновляем сессию..."
        }
        if authExpired {
            return "Требуется повторный вход через Госуслуги"
        }
        return "Аккаунт подключён · автообновление активно"
    }

    func triggerSilentRefresh() {
        guard !isSilentRefreshing else { return }
        isSilentRefreshing = true
        silentRefreshTrigger += 1
        silentRefreshTimeoutTask?.cancel()
        silentRefreshTimeoutTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if self.isSilentRefreshing {
                self.isSilentRefreshing = false
            }
        }
    }

    func finishSilentRefresh(withNewToken token: String) {
        silentRefreshTimeoutTask?.cancel()
        isSilentRefreshing = false
        saveCredentials(token: token)
        Task { await syncAll(notifyNew: true, allowSilentRefresh: false) }
    }

    var isTokenExpiredLocally: Bool {
        if cleanedToken(bearerToken).isEmpty { return true }
        if let exp = tokenExpiryDate {
            return exp.timeIntervalSinceNow < 30
        }
        return false
    }

    private func cleanedToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    func saveCredentials(token: String, studentId: String? = nil, periodId: String? = nil) {
        let clean = cleanedToken(token)
        if !clean.isEmpty {
            self.bearerToken = clean
            defaults.set(clean, forKey: tokenKey)
            self.authExpired = false
        }
        if let sid = studentId, !sid.isEmpty {
            self.studentId = sid
            defaults.set(sid, forKey: studentKey)
        }
        if let pid = periodId, !pid.isEmpty {
            self.periodId = pid
            defaults.set(pid, forKey: periodKey)
        }
    }

    func saveFinalClassIds(class10: String? = nil, class11: String? = nil) {
        if let c10 = class10?.trimmingCharacters(in: .whitespacesAndNewlines) {
            class10Id = c10
            defaults.set(c10, forKey: class10Key)
        }
        if let c11 = class11?.trimmingCharacters(in: .whitespacesAndNewlines) {
            class11Id = c11
            defaults.set(c11, forKey: class11Key)
        }
    }

    func handleCapturedFinalMarkId(_ sourceId: String) {
        let clean = sourceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        Task {
            await fetchAndClassifyFinalClass(sourceId: clean)
        }
    }

    // MARK: - Notifications

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in
                self.notificationsAllowed = granted
                self.statusMessage = granted
                    ? "Уведомления iPhone включены"
                    : "Разрешение отклонено (включи в Настройках iOS)"
            }
        }
    }

    func refreshNotificationAuthStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            Task { @MainActor in
                self.notificationsAllowed = ok
            }
        }
    }

    func sendLocalNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: - Tasks & Homeworks

    func toggleHomework(_ hw: HomeworkItem) {
        if doneHomeworkIds.contains(hw.id) {
            doneHomeworkIds.remove(hw.id)
        } else {
            doneHomeworkIds.insert(hw.id)
        }
        homeworks = homeworks.map { item in
            var copy = item
            if copy.id == hw.id { copy.done = doneHomeworkIds.contains(hw.id) }
            return copy
        }
        persistHomeworks()
    }

    func addCustomTask(subject: String, text: String) {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return }
        let cleanSubj = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let task = CustomTask(id: UUID(), subject: cleanSubj.isEmpty ? displayClass : cleanSubj, text: cleanText, done: false)
        customTasks.insert(task, at: 0)
        persistTasks()
    }

    func toggleCustomTask(_ task: CustomTask) {
        if let idx = customTasks.firstIndex(where: { $0.id == task.id }) {
            customTasks[idx].done.toggle()
            persistTasks()
        }
    }

    func deleteCustomTask(_ task: CustomTask) {
        customTasks.removeAll { $0.id == task.id }
        persistTasks()
    }

    func markAllGradesRead() {
        grades = grades.map { g in
            var copy = g
            copy.isNew = false
            return copy
        }
        rebuildSubjects()
        persistGrades()
    }

    // MARK: - Universal Direct KIASUO API Sync

    private func makeRequest(url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 20
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("https://pwa.kiasuo.ru", forHTTPHeaderField: "Origin")
        req.setValue("https://pwa.kiasuo.ru/", forHTTPHeaderField: "Referer")
        req.setValue("Bearer \(cleanedToken(bearerToken))", forHTTPHeaderField: "Authorization")
        return req
    }

    @discardableResult
    func syncAll(notifyNew: Bool = true, allowSilentRefresh: Bool = true) async -> Bool {
        let token = cleanedToken(bearerToken)
        if token.isEmpty {
            authExpired = true
            statusMessage = "Войди через Госуслуги для загрузки дневника"
            return false
        }

        if isTokenExpiredLocally && allowSilentRefresh {
            triggerSilentRefresh()
        }

        isSyncing = true
        defer { isSyncing = false }

        do {
            // 1. Auto-discover student profile & class from /diary/api/user
            let userOk = await syncUserProfile()
            if !userOk && authExpired {
                if allowSilentRefresh { triggerSilentRefresh() }
                return false
            }

            guard !studentId.isEmpty else {
                statusMessage = "Не удалось определить ученика"
                return false
            }

            // 2. Auto-discover active study period (четверть / полугодие) from /diary/api/study_periods
            await syncStudyPeriods()

            // 3. Fetch grades for active study period
            if !periodId.isEmpty,
               let marksURL = URL(string: "https://diaryapi.kiasuo.ru/diary/api/lesson_marks/\(periodId)?id=\(studentId)") {
                let (marksData, marksResp) = try await URLSession.shared.data(for: makeRequest(url: marksURL))
                if let http = marksResp as? HTTPURLResponse {
                    if http.statusCode == 401 || http.statusCode == 403 {
                        authExpired = true
                        statusMessage = "Обновляем сессию..."
                        if allowSilentRefresh { triggerSilentRefresh() }
                        return false
                    }
                    if (200...299).contains(http.statusCode),
                       let dto = try? JSONDecoder().decode(KiasuoLessonMarksResponseDTO.self, from: marksData) {
                        let parsed = Self.parseLessonMarks(dto)
                        let hadExisting = !grades.isEmpty
                        let existingByUid = Dictionary(uniqueKeysWithValues: grades.map { ($0.uid, $0) })
                        var newlyDetected: [GradeItem] = []

                        let merged: [GradeItem] = parsed.map { item in
                            if let old = existingByUid[item.uid] {
                                var copy = item
                                copy.isNew = old.isNew
                                return copy
                            } else {
                                var copy = item
                                copy.isNew = hadExisting
                                if hadExisting { newlyDetected.append(copy) }
                                return copy
                            }
                        }

                        grades = merged
                        rebuildSubjects()
                        persistGrades()

                        if notifyNew && !newlyDetected.isEmpty {
                            for item in newlyDetected.prefix(5) {
                                let note = item.comment.isEmpty ? "" : " (\(item.comment))"
                                sendLocalNotification(
                                    title: "Новая оценка: \(item.value) · \(item.subject)",
                                    body: "\(item.shortDate)\(note)"
                                )
                            }
                        }
                    }
                }
            }

            // 4. Fetch real schedule + real homeworks for current & next week
            await syncScheduleAndHomeworks()

            // 5. Fetch saved final grade classes (if configured/captured)
            await syncFinalClasses()

            authExpired = false
            lastSyncAt = Date()
            defaults.set(lastSyncAt, forKey: lastSyncKey)
            statusMessage = "Синхронизировано · \(displayClass) (\(grades.count) оц.)"
            return true
        } catch {
            statusMessage = "Ошибка сети: \(error.localizedDescription)"
            return false
        }
    }

    private func syncUserProfile() async -> Bool {
        guard let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/user") else { return false }
        guard let (data, resp) = try? await URLSession.shared.data(for: makeRequest(url: url)),
              let http = resp as? HTTPURLResponse else {
            return false
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            authExpired = true
            statusMessage = "Сессия истекла — обнови вход"
            return false
        }
        guard (200...299).contains(http.statusCode),
              let dto = try? JSONDecoder().decode(KiasuoUserResponseDTO.self, from: data) else {
            return false
        }

        let mapped = (dto.children ?? []).map { ch in
            let name = [ch.last_name, ch.first_name].compactMap { $0 }.joined(separator: " ")
            return StudentProfile(
                id: String(ch.id),
                fullName: name.isEmpty ? (dto.username ?? "Ученик") : name,
                schoolClass: (ch.school_class ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                schoolName: ch.school?.short_name ?? ch.school?.name ?? ""
            )
        }
        if !mapped.isEmpty {
            profiles = mapped
            let chosen = mapped.first(where: { $0.id == studentId }) ?? mapped[0]
            studentId = chosen.id
            studentName = chosen.fullName
            schoolClass = chosen.schoolClass
            schoolName = chosen.schoolName
            persistProfile()
        }
        return true
    }

    private func syncStudyPeriods() async {
        guard let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/study_periods?id=\(studentId)") else { return }
        guard let (data, resp) = try? await URLSession.shared.data(for: makeRequest(url: url)),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let arr = try? JSONDecoder().decode([KiasuoStudyPeriodDTO].self, from: data) else {
            return
        }

        let mapped = arr.map {
            StudyPeriodItem(
                id: String($0.id),
                text: $0.text ?? "Период \($0.id)",
                from: String(($0.from ?? "").prefix(10)),
                to: String(($0.to ?? "").prefix(10))
            )
        }
        guard !mapped.isEmpty else { return }
        studyPeriods = mapped

        // Keep user's selected period if it belongs to this student, otherwise auto-pick active date period
        if !mapped.contains(where: { $0.id == periodId }) {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            df.locale = Locale(identifier: "en_US_POSIX")
            let todayStr = df.string(from: Date())

            if let active = mapped.first(where: { !$0.from.isEmpty && !$0.to.isEmpty && todayStr >= $0.from && todayStr <= $0.to }) {
                periodId = active.id
            } else if let upcoming = mapped.first(where: { $0.to >= todayStr }) {
                periodId = upcoming.id
            } else {
                periodId = mapped.last?.id ?? mapped[0].id
            }
        }
        persistPeriods()
    }

    private func syncScheduleAndHomeworks() async {
        let cal = Calendar(identifier: .iso8601)
        let now = Date()
        let curWeek = cal.component(.weekOfYear, from: now)
        let curYear = cal.component(.yearForWeekOfYear, from: now)

        var weeksToFetch: [(Int, Int)] = [(curWeek, curYear)]
        if let nextWeekDate = cal.date(byAdding: .day, value: 7, to: now) {
            let nw = cal.component(.weekOfYear, from: nextWeekDate)
            let ny = cal.component(.yearForWeekOfYear, from: nextWeekDate)
            if nw != curWeek { weeksToFetch.append((nw, ny)) }
        }

        let isoFmt = DateFormatter()
        isoFmt.dateFormat = "yyyy-MM-dd"
        isoFmt.locale = Locale(identifier: "en_US_POSIX")

        var collectedHWById: [Int: HomeworkItem] = [:]
        var builtDays: [Int: [ScheduleLesson]] = [:]

        for (wIdx, (wk, yr)) in weeksToFetch.enumerated() {
            guard let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/schedule?id=\(studentId)&week=\(wk)&year=\(yr)") else {
                continue
            }
            guard let (data, resp) = try? await URLSession.shared.data(for: makeRequest(url: url)),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let schedDto = try? JSONDecoder().decode(KiasuoScheduleResponseDTO.self, from: data) else {
                continue
            }

            // Use current week's schedule (or next week if current week is empty e.g. holidays)
            let useForSchedule = (wIdx == 0) || builtDays.isEmpty
            var hwSubjectMap: [Int: String] = [:]

            for item in schedDto.schedule ?? [] {
                let subj = (item.subject ?? "Предмет").trimmingCharacters(in: .whitespacesAndNewlines)
                if let cid = item.created_homework_id { hwSubjectMap[cid] = subj }
                for hid in item.homework_to_check_ids ?? [] { hwSubjectMap[hid] = subj }

                if useForSchedule,
                   let dateStr = item.lesson_date,
                   let d = isoFmt.date(from: String(dateStr.prefix(10))) {
                    let jsWd = ScheduleEngine.jsWeekday(from: d)
                    if (1...6).contains(jsWd) {
                        let num = item.lesson_number ?? ((builtDays[jsWd]?.count ?? 0) + 1)
                        let (defStart, defEnd) = bellPreset.slot(for: num)
                        let startStr = Self.cleanHHMM(item.from) ?? defStart
                        let endStr = Self.cleanHHMM(item.to) ?? defEnd
                        let lesson = ScheduleLesson(
                            num: num,
                            start: startStr,
                            end: endStr,
                            subject: subj,
                            short: ScheduleEngine.shortenSubject(subj),
                            room: "",
                            teacher: (item.teacher ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            theme: (item.theme ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            isConsultation: subj.lowercased().contains("консультац")
                        )
                        builtDays[jsWd, default: []].append(lesson)
                    }
                }
            }

            for hw in schedDto.homeworks ?? [] {
                let text = (hw.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let links = (hw.links ?? []).compactMap { l -> HomeworkLink? in
                    guard let u = l.url, !u.isEmpty else { return nil }
                    return HomeworkLink(url: u, title: (l.title?.isEmpty == false ? l.title! : "Ссылка"))
                }
                let files = (hw.files ?? []).compactMap { f -> HomeworkLink? in
                    guard let u = f.url, !u.isEmpty else { return nil }
                    let full = u.hasPrefix("http") ? u : "https://diaryapi.kiasuo.ru\(u)"
                    return HomeworkLink(url: full, title: (f.title?.isEmpty == false ? f.title! : "Файл"))
                }
                if (text.isEmpty || text.lowercased() == "без задания") && links.isEmpty && files.isEmpty {
                    continue
                }
                collectedHWById[hw.id] = HomeworkItem(
                    id: hw.id,
                    subject: hwSubjectMap[hw.id] ?? "Предмет",
                    text: text.isEmpty ? (links.first?.title ?? files.first?.title ?? "Вложение") : text,
                    lessonDate: String((hw.lesson_date ?? "").prefix(10)),
                    checkAt: String((hw.check_at ?? "").prefix(10)),
                    links: links,
                    files: files,
                    done: doneHomeworkIds.contains(hw.id)
                )
            }
        }

        if !builtDays.isEmpty {
            var daysOut: [Int: ScheduleDay] = [:]
            for (wd, list) in builtDays {
                let sorted = list.sorted { $0.num < $1.num }
                let short30 = sorted.first.map { $0.num == 1 && BellPreset.isShort30FirstLesson($0.subject) } ?? false
                let timed: [ScheduleLesson] = sorted.map { l in
                    // Re-apply smart 30m first-lesson shift when KIASUO didn't supply explicit start/end
                    let (defS, defE) = bellPreset.slot(for: l.num, firstLessonShort30: short30)
                    let (plainS, plainE) = bellPreset.slot(for: l.num, firstLessonShort30: false)
                    let useSmart = (l.start == plainS && l.end == plainE)
                    return ScheduleLesson(
                        num: l.num,
                        start: useSmart ? defS : l.start,
                        end: useSmart ? defE : l.end,
                        subject: l.subject,
                        short: l.short,
                        room: l.room,
                        teacher: l.teacher,
                        theme: l.theme,
                        isConsultation: l.isConsultation
                    )
                }
                daysOut[wd] = ScheduleDay(
                    key: wd,
                    name: ScheduleEngine.weekdaysFull[wd],
                    short: ScheduleEngine.weekdaysShort[wd],
                    lessons: timed
                )
            }
            scheduleDays = daysOut
            persistSchedule()
        }

        if !collectedHWById.isEmpty {
            homeworks = collectedHWById.values.sorted { a, b in
                if a.checkAt != b.checkAt { return a.checkAt > b.checkAt }
                return a.subject < b.subject
            }
            persistHomeworks()
        }
    }

    private func fetchAndClassifyFinalClass(sourceId: String) async {
        guard !studentId.isEmpty,
              let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/student_marks/\(sourceId)?id=\(studentId)") else { return }
        guard let (data, resp) = try? await URLSession.shared.data(for: makeRequest(url: url)),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let dto = try? JSONDecoder().decode(KiasuoStudentMarksResponseDTO.self, from: data) else { return }

        let (rows, avg) = Self.parseFinalDTO(dto)
        // Heuristic: if it has annual ("4") marks -> previous completed year (10th), else current year (11th)
        let hasAnnual = rows.contains { ($0.marks["4"] ?? "").isEmpty == false }
        let key = hasAnnual ? "10" : "11"
        let label = hasAnnual ? "10 кл." : (schoolClass.isEmpty ? "11 кл." : schoolClass)

        if key == "10" {
            class10Id = sourceId
            defaults.set(sourceId, forKey: class10Key)
        } else {
            class11Id = sourceId
            defaults.set(sourceId, forKey: class11Key)
        }
        finalClasses[key] = FinalClassGrades(gradeKey: key, classLabel: label, lessons: rows, annualAverage: avg)
        persistFinals()
        statusMessage = "Итоговые (\(label)) загружены!"
    }

    private func syncFinalClasses() async {
        let targets: [(String, String, String)] = [
            ("10", "10 кл.", class10Id),
            ("11", schoolClass.isEmpty ? "11 кл." : schoolClass, class11Id),
        ]
        var updated = false
        for (gradeKey, label, sourceId) in targets {
            let trimmed = sourceId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/student_marks/\(trimmed)?id=\(studentId)") else {
                continue
            }
            guard let (data, resp) = try? await URLSession.shared.data(for: makeRequest(url: url)),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let dto = try? JSONDecoder().decode(KiasuoStudentMarksResponseDTO.self, from: data) else {
                continue
            }
            let (rows, avg) = Self.parseFinalDTO(dto)
            finalClasses[gradeKey] = FinalClassGrades(gradeKey: gradeKey, classLabel: label, lessons: rows, annualAverage: avg)
            updated = true
        }
        if updated {
            persistFinals()
        }
    }

    private static func parseFinalDTO(_ dto: KiasuoStudentMarksResponseDTO) -> ([FinalSubjectRow], Double?) {
        var rows: [FinalSubjectRow] = []
        var annualNums: [Double] = []
        for item in dto.lessons ?? [] {
            let subj = (item.subject ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !subj.isEmpty else { continue }
            rows.append(FinalSubjectRow(subject: subj, marks: item.marks))
            if let y = item.marks["6"] ?? item.marks["4"], let num = Self.normalizeNumeric(y) {
                annualNums.append(num)
            }
        }
        rows.sort { $0.subject < $1.subject }
        let avg = annualNums.isEmpty ? nil : (annualNums.reduce(0, +) / Double(annualNums.count))
        return (rows, avg)
    }

    private static func cleanHHMM(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 5, t.contains(":") else { return nil }
        let prefix5 = String(t.prefix(5))
        let parts = prefix5.split(separator: ":")
        guard parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil else { return nil }
        return prefix5
    }

    private func rebuildSubjects() {
        let now = Date()
        let numericAll = grades.compactMap { $0.numericValue }
        overallAverage = numericAll.isEmpty ? nil : (numericAll.reduce(0, +) / Double(numericAll.count))

        var grouped: [String: [GradeItem]] = [:]
        for var g in grades {
            g.isRecentWeek = GradeItem.computeIsRecentWeek(dateStr: g.dateStr, relativeTo: now)
            grouped[g.subject, default: []].append(g)
        }

        subjects = grouped.map { (subj, list) in
            let sorted = list.sorted { a, b in
                if a.dateStr != b.dateStr { return a.dateStr < b.dateStr }
                return a.updatedAt < b.updatedAt
            }
            let nums = sorted.compactMap { $0.numericValue }
            let avg = nums.isEmpty ? nil : (nums.reduce(0, +) / Double(nums.count))
            let absCount = sorted.filter { $0.isAbsence }.count
            return SubjectGrades(
                subject: subj,
                colorHex: nil,
                marks: sorted,
                average: avg,
                absences: absCount
            )
        }.sorted { $0.subject < $1.subject }
    }

    var recentNumericGrades: [GradeItem] {
        grades
            .filter { $0.numericValue != nil }
            .sorted { a, b in
                if a.dateStr != b.dateStr { return a.dateStr > b.dateStr }
                return a.updatedAt > b.updatedAt
            }
    }

    var upcomingHomeworks: [HomeworkItem] {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        let cutoff = df.string(from: Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        let upcoming = homeworks.filter { $0.checkAt >= cutoff }.sorted { $0.checkAt < $1.checkAt }
        return upcoming.isEmpty ? Array(homeworks.prefix(8)) : upcoming
    }

    // MARK: - Parser

    private static func normalizeNumeric(_ s: String) -> Double? {
        let clean = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if let exact = Double(clean), (1.0...5.0).contains(exact) { return exact }
        if clean.hasPrefix("5") { return 5 }
        if clean.hasPrefix("4") { return 4 }
        if clean.hasPrefix("3") { return 3 }
        if clean.hasPrefix("2") { return 2 }
        return nil
    }

    private static func sha256Short(_ str: String) -> String {
        let digest = SHA256.hash(data: Data(str.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private static func parseLessonMarks(_ dto: KiasuoLessonMarksResponseDTO) -> [GradeItem] {
        var result: [GradeItem] = []
        var seen: [String: Int] = [:]

        for lesson in dto.lessons ?? [] {
            let subj = (lesson.subject ?? "Предмет").trimmingCharacters(in: .whitespacesAndNewlines)
            let lid = lesson.id.map { String($0) } ?? ""
            for slot in lesson.slots ?? [] {
                guard let rawVal = slot.mark?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !rawVal.isEmpty else {
                    continue
                }
                let weightStr = (slot.mark?.weight ?? "1.0").replacingOccurrences(of: ",", with: ".")
                let weight = Double(weightStr) ?? 1.0
                let dateVal = String((slot.lesson_date ?? "").prefix(10))
                let updatedAt = (slot.updated_at ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                var parts: [String] = []
                if let t = slot.text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    parts.append(t)
                } else if let st = slot.short_text?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
                    parts.append(st)
                }
                if let r = slot.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
                    parts.append(r)
                }
                if abs(weight - 1.0) > 1e-6 {
                    parts.append(String(format: "вес %g", weight))
                }

                let baseKey = "kiasuo_lm|\(lid)|\(subj)|\(dateVal)|\(rawVal)|\(updatedAt.isEmpty ? (slot.short_text ?? "") : updatedAt)"
                let occ = seen[baseKey, default: 0]
                seen[baseKey] = occ + 1
                let uid = sha256Short("\(baseKey)#\(occ)")

                result.append(GradeItem(
                    uid: uid,
                    subject: subj,
                    value: rawVal,
                    numericValue: normalizeNumeric(rawVal),
                    weight: weight,
                    dateStr: dateVal,
                    comment: parts.joined(separator: " · "),
                    updatedAt: updatedAt,
                    isNew: false
                ))
            }
        }
        return result
    }

    // MARK: - Dynamic Island Live Activity

    func syncLiveActivityRunningFlag() {
        #if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            isLiveActivityRunning = !Activity<LessonActivityAttributes>.activities.isEmpty
        }
        #else
        isLiveActivityRunning = false
        #endif
    }

    func toggleLiveActivity(for now: Date = Date()) {
        #if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        if !Activity<LessonActivityAttributes>.activities.isEmpty {
            Task {
                for act in Activity<LessonActivityAttributes>.activities {
                    let finalContent = ActivityContent(state: act.content.state, staleDate: nil)
                    await act.end(finalContent, dismissalPolicy: .immediate)
                }
                self.isLiveActivityRunning = false
                self.statusMessage = "Dynamic Island остановлен"
            }
            return
        }

        let status = ScheduleEngine.liveStatus(at: now, days: effectiveDays(relativeTo: now), className: displayClass)
        guard let lesson = status.activityLesson,
              let startD = status.intervalStart,
              let endD = status.intervalEnd else {
            statusMessage = "Сейчас нет активного урока или перемены"
            return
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

        let state = LessonActivityAttributes.ContentState(
            mode: mode,
            lessonNumLabel: numLabel,
            subject: lesson.subject,
            shortSubject: lesson.short,
            room: lesson.room,
            teacher: lesson.teacher,
            startDate: startD,
            endDate: endD,
            nextSubject: status.activityNextSubject
        )
        let attrs = LessonActivityAttributes(className: displayClass)
        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: endD),
                pushType: nil
            )
            isLiveActivityRunning = true
            statusMessage = "Dynamic Island запущен для: \(lesson.short)"
        } catch {
            statusMessage = "Не удалось запустить Островок: \(error.localizedDescription)"
        }
        #endif
    }

    func updateLiveActivityIfRunning(at now: Date = Date()) {
        #if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let activities = Activity<LessonActivityAttributes>.activities
        guard !activities.isEmpty else {
            isLiveActivityRunning = false
            return
        }
        let status = ScheduleEngine.liveStatus(at: now, days: effectiveDays(relativeTo: now), className: displayClass)
        guard let lesson = status.activityLesson,
              let startD = status.intervalStart,
              let endD = status.intervalEnd else {
            Task {
                for act in activities {
                    let finalContent = ActivityContent(state: act.content.state, staleDate: nil)
                    await act.end(finalContent, dismissalPolicy: .immediate)
                }
                self.isLiveActivityRunning = false
            }
            return
        }

        let mode = status.phase == .active ? "active" : (status.phase == .breakTime ? "break" : "before")
        let numLabel = status.phase == .active
            ? (lesson.isConsultation ? "КОНС" : "\(lesson.num) УР")
            : (status.phase == .breakTime ? "ПЕРЕМ" : "1 УР")
        let state = LessonActivityAttributes.ContentState(
            mode: mode,
            lessonNumLabel: numLabel,
            subject: lesson.subject,
            shortSubject: lesson.short,
            room: lesson.room,
            teacher: lesson.teacher,
            startDate: startD,
            endDate: endD,
            nextSubject: status.activityNextSubject
        )
        Task {
            for act in activities {
                await act.update(ActivityContent(state: state, staleDate: endD))
            }
        }
        #endif
    }
}
