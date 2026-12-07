import CryptoKit
import Foundation
import UserNotifications
import WebKit
import WidgetKit

#if ENABLE_LIVE_ACTIVITY && canImport(ActivityKit)
import ActivityKit
#endif

enum SilentRefreshOutcome {
    case refreshed(HarvestedWebSession)
    case redirectedToGosuslugi(String)
    case networkError(String)
    case timedOut
}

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
    @Published var diagnostics: AuthDiagnostics = AuthDiagnostics()

    private var silentRefreshTimeoutTask: Task<Void, Never>? = nil
    private var silentRefreshContinuation: CheckedContinuation<SilentRefreshOutcome, Never>? = nil
    private var tokenBeforeSilentRefresh: String = ""

    enum LoginSheetMode {
        case auth
        case captureFinals
    }

    private let defaults = SharedAppGroup.userDefaults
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

    private var allPersistenceKeys: [String] {
        [
            tokenKey, studentKey, studentNameKey, schoolClassKey, schoolNameKey,
            profilesKey, periodsKey, periodKey, class10Key, class11Key,
            bellPresetKey, scheduleDaysKey, scheduleOverridesKey, gradesKey,
            finalsKey, hwKey, doneHwKey, tasksKey, lastSyncKey
        ]
    }

    private var doneHomeworkIds: Set<Int> = []

    private init() {
        SharedAppGroup.migrateStandardDefaultsIfNeeded(keys: allPersistenceKeys)

        // Mirror any sliding Set-Cookie updates from URLSession back into WKWebsiteDataStore.default()
        KiasuoSessionClient.shared.onCookiesMirrored = { cookies in
            Task { @MainActor in
                KiasuoWebHarvester.mirrorCookiesToWebKit(cookies)
            }
        }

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

    var hasStoredSession: Bool {
        !cleanedToken(bearerToken).isEmpty || KiasuoSessionClient.shared.hasAnyCredentials()
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let authSession = KiasuoSessionClient.shared.reloadFromKeychain()
        if !authSession.bearerToken.isEmpty {
            bearerToken = authSession.bearerToken
        } else if let legacyTok = defaults.string(forKey: tokenKey), !legacyTok.isEmpty {
            bearerToken = cleanedToken(legacyTok)
            KiasuoSessionClient.shared.updateBearerToken(bearerToken)
        } else {
            bearerToken = ""
        }

        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()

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

    /// Reloads grades and diagnostics written in background by `RefreshKiasuoIslandIntent` in the shared App Group.
    func reloadSharedCacheIfNewer() {
        let auth = KiasuoSessionClient.shared.reloadFromKeychain()
        if !auth.bearerToken.isEmpty {
            bearerToken = auth.bearerToken
        }
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
        if let sharedSync = defaults.object(forKey: lastSyncKey) as? Date,
           (lastSyncAt == nil || sharedSync > lastSyncAt!) {
            lastSyncAt = sharedSync
            if let data = defaults.data(forKey: gradesKey),
               let decoded = try? JSONDecoder().decode([GradeItem].self, from: data) {
                grades = decoded
                rebuildSubjects()
            }
        }
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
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
        let isShort30 = items.first.map { ($0.lessonNum ?? 1) == 1 && BellPreset.isShort30FirstLesson($0.subject) } ?? false

        let built: [ScheduleLesson] = items.enumerated().map { idx, item in
            let num = item.lessonNum ?? (idx + 1)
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
        reloadWidgets()
        statusMessage = "Замены сохранены на \(dateKey)"
    }

    func clearDayOverride(forWeekday dayKey: Int, relativeTo now: Date = Date()) {
        let dateKey = ScheduleEngine.isoDateKey(from: ScheduleEngine.targetDate(forWeekday: dayKey, relativeTo: now))
        scheduleOverrides.removeValue(forKey: dateKey)
        persistOverrides()
        updateLiveActivityIfRunning(at: now)
        reloadWidgets()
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
        updateLiveActivityIfRunning()
        reloadWidgets()
    }

    func selectPeriod(_ newPeriodId: String) {
        guard !newPeriodId.isEmpty, newPeriodId != periodId else { return }
        periodId = newPeriodId
        defaults.set(newPeriodId, forKey: periodKey)
        reloadWidgets()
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
        reloadWidgets()
        Task { await syncAll(notifyNew: false) }
    }

    func signOut() {
        cancelSilentRefresh(with: .timedOut)
        KiasuoSessionClient.shared.clearAllAuth()
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()

        // Also clear WKWebsiteDataStore cookies for kiasuo/gosuslugi on explicit user sign-out
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            for c in cookies where KiasuoSessionClient.isRelevantAuthDomain(c.domain) {
                store.delete(c)
            }
        }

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
        reloadWidgets()
    }

    // MARK: - Auth Session & Offscreen WKWebView Recovery

    var tokenStatusText: String {
        guard hasStoredSession else {
            return "Не выполнен вход через Госуслуги"
        }
        if isSilentRefreshing {
            return "Продлеваем сессию через КИАСУО..."
        }
        if authExpired {
            return "Требуется повторный вход через Госуслуги"
        }
        return "Аккаунт подключён · автообновление активно"
    }

    private func cleanedToken(_ raw: String) -> String {
        KiasuoSessionClient.shared.cleanedToken(raw)
    }

    func saveCredentials(token: String, studentId: String? = nil, periodId: String? = nil) {
        let clean = cleanedToken(token)
        if !clean.isEmpty {
            self.bearerToken = clean
            defaults.set(clean, forKey: tokenKey)
            KiasuoSessionClient.shared.updateBearerToken(clean)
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

    func applyWebHarvest(_ harvest: HarvestedWebSession) {
        KiasuoSessionClient.shared.updateFromWebHarvest(
            bearerToken: harvest.bearerToken,
            refreshToken: harvest.refreshToken,
            refreshEndpoint: harvest.refreshEndpoint,
            cookies: harvest.cookies,
            storageTokens: harvest.storageTokens,
            storageKeyNames: harvest.storageKeyNames
        )
        let latest = KiasuoSessionClient.shared.currentSession()
        if !latest.bearerToken.isEmpty {
            self.bearerToken = latest.bearerToken
            defaults.set(latest.bearerToken, forKey: tokenKey)
        }
        self.authExpired = false
        self.diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
    }

    /// Launches a hidden offscreen WKWebView (`WKWebsiteDataStore.default()`) on `https://pwa.kiasuo.ru/`
    /// with a 9-second timeout so the PWA renews its own session just like the Safari Home Screen shortcut.
    func runSilentWebViewRefresh() async -> SilentRefreshOutcome {
        if isSilentRefreshing {
            return .timedOut
        }
        tokenBeforeSilentRefresh = cleanedToken(bearerToken)
        isSilentRefreshing = true
        silentRefreshTrigger += 1
        statusMessage = "Обновляем сессию КИАСУО..."

        return await withCheckedContinuation { cont in
            self.silentRefreshContinuation = cont
            self.silentRefreshTimeoutTask?.cancel()
            self.silentRefreshTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                guard let self, self.isSilentRefreshing else { return }
                self.cancelSilentRefresh(with: .timedOut)
            }
        }
    }

    func handleSilentWebHarvest(_ harvest: HarvestedWebSession) {
        guard isSilentRefreshing else { return }
        let newTok = cleanedToken(harvest.bearerToken ?? "")
        let gotNewToken = !newTok.isEmpty && newTok != tokenBeforeSilentRefresh
        let hasCookies = !harvest.cookies.isEmpty

        // Always persist any newly discovered keys/cookies immediately
        KiasuoSessionClient.shared.updateFromWebHarvest(
            bearerToken: harvest.bearerToken,
            refreshToken: harvest.refreshToken,
            refreshEndpoint: harvest.refreshEndpoint,
            cookies: harvest.cookies,
            storageTokens: harvest.storageTokens,
            storageKeyNames: harvest.storageKeyNames
        )
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()

        if gotNewToken || (newTok.isEmpty && hasCookies) {
            cancelSilentRefresh(with: .refreshed(harvest))
        }
    }

    func handleSilentWebRedirectedToGosuslugi(domain: String) {
        guard isSilentRefreshing else { return }
        cancelSilentRefresh(with: .redirectedToGosuslugi(domain))
    }

    func handleSilentWebNetworkError(_ error: Error) {
        guard isSilentRefreshing else { return }
        cancelSilentRefresh(with: .networkError(error.localizedDescription))
    }

    private func cancelSilentRefresh(with outcome: SilentRefreshOutcome) {
        silentRefreshTimeoutTask?.cancel()
        silentRefreshTimeoutTask = nil
        isSilentRefreshing = false
        if let cont = silentRefreshContinuation {
            silentRefreshContinuation = nil
            cont.resume(returning: outcome)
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

    // MARK: - Authenticated API Requests with 2-Stage Session Recovery

    private func authenticatedGET(
        url: URL,
        allowSilentRefresh: Bool,
        didAttemptRecovery: inout Bool
    ) async -> KiasuoHTTPOutcome {
        let initial = await KiasuoSessionClient.shared.performRequest(url: url, method: "GET")
        syncLocalAuthSnapshot()

        switch initial {
        case .success:
            authExpired = false
            return initial

        case .serverError, .networkError:
            // NEVER drop session on URLError or 500-504
            statusMessage = "Нет связи с КИАСУО"
            return initial

        case .authFailure(let status, let finalDomain, let redirectedToGosuslugi):
            if didAttemptRecovery {
                return initial
            }
            didAttemptRecovery = true

            // Stage (a): Try refreshing via URLSession (works in background too)
            let refreshedByURLSession = await KiasuoSessionClient.shared.attemptTokenRefreshViaURLSession()
            syncLocalAuthSnapshot()
            if refreshedByURLSession {
                let retryA = await KiasuoSessionClient.shared.performRequest(url: url, method: "GET")
                syncLocalAuthSnapshot()
                if case .success = retryA {
                    authExpired = false
                    return retryA
                }
                if case .serverError = retryA {
                    statusMessage = "Нет связи с КИАСУО"
                    return retryA
                }
                if case .networkError = retryA {
                    statusMessage = "Нет связи с КИАСУО"
                    return retryA
                }
            }

            // Stage (b): Foreground hidden offscreen WKWebView with WKWebsiteDataStore.default()
            if allowSilentRefresh {
                let webOutcome = await runSilentWebViewRefresh()
                switch webOutcome {
                case .refreshed(let harvest):
                    applyWebHarvest(harvest)
                    let retryB = await KiasuoSessionClient.shared.performRequest(url: url, method: "GET")
                    syncLocalAuthSnapshot()
                    switch retryB {
                    case .success:
                        authExpired = false
                        return retryB
                    case .serverError, .networkError:
                        statusMessage = "Нет связи с КИАСУО"
                        return retryB
                    case .authFailure(_, let domB, let esiaB):
                        if esiaB {
                            markSessionGenuinelyExpired(httpStatus: status, domain: domB)
                        } else {
                            statusMessage = "Нет связи с КИАСУО"
                        }
                        return retryB
                    }

                case .redirectedToGosuslugi(let domain):
                    // ONLY mark "Требуется повторный вход через Госуслуги" when even hidden WKWebView lands on esia.gosuslugi.ru
                    markSessionGenuinelyExpired(httpStatus: status, domain: domain)
                    return .authFailure(status: status, finalDomain: domain, redirectedToGosuslugi: true)

                case .networkError(let desc):
                    KiasuoSessionClient.shared.recordDiagnostics(
                        httpStatus: nil,
                        finalDomain: "pwa.kiasuo.ru",
                        errorDescription: desc
                    )
                    diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
                    statusMessage = "Нет связи с КИАСУО"
                    return .networkError(code: -1, description: desc)

                case .timedOut:
                    KiasuoSessionClient.shared.recordDiagnostics(
                        httpStatus: status,
                        finalDomain: finalDomain.isEmpty ? "pwa.kiasuo.ru" : finalDomain,
                        errorDescription: "Таймаут скрытого WKWebView (9 сек)"
                    )
                    diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
                    statusMessage = "Нет связи с КИАСУО"
                    return .networkError(code: URLError.timedOut.rawValue, description: "Таймаут обновления сессии")
                }
            } else {
                // Background mode (BGAppRefreshTask): do NOT wipe cookies; notify if session expired (throttled max 1/3h)
                if redirectedToGosuslugi {
                    KiasuoSessionClient.shared.sendSessionExpiredNotificationIfAllowed()
                } else {
                    KiasuoSessionClient.shared.sendSessionExpiredNotificationIfAllowed()
                }
                return initial
            }
        }
    }

    private func markSessionGenuinelyExpired(httpStatus: Int?, domain: String) {
        authExpired = true
        statusMessage = "Требуется повторный вход через Госуслуги"
        KiasuoSessionClient.shared.recordDiagnostics(
            httpStatus: httpStatus,
            finalDomain: domain,
            errorDescription: "Сессия истекла (редирект на \(domain))"
        )
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
        KiasuoSessionClient.shared.sendSessionExpiredNotificationIfAllowed()
    }

    private func syncLocalAuthSnapshot() {
        let s = KiasuoSessionClient.shared.currentSession()
        if !s.bearerToken.isEmpty && s.bearerToken != bearerToken {
            bearerToken = s.bearerToken
            defaults.set(s.bearerToken, forKey: tokenKey)
        }
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
    }

    // MARK: - Universal Direct KIASUO API Sync

    @discardableResult
    func syncAll(notifyNew: Bool = true, allowSilentRefresh: Bool = true) async -> Bool {
        if !hasStoredSession {
            statusMessage = "Войди через Госуслуги для загрузки дневника"
            return false
        }

        if isSyncing { return false }
        isSyncing = true
        defer { isSyncing = false }

        var didAttemptRecovery = false

        // 1. Auto-discover student profile & class from /diary/api/user
        let userOutcome = await syncUserProfile(allowSilentRefresh: allowSilentRefresh, didAttemptRecovery: &didAttemptRecovery)
        switch userOutcome {
        case .networkOrServerError:
            statusMessage = "Нет связи с КИАСУО"
            return false
        case .authFailed:
            return false
        case .ok:
            break
        }

        guard !studentId.isEmpty else {
            statusMessage = "Не удалось определить ученика"
            return false
        }

        // 2. Auto-discover active study period (четверть / полугодие)
        await syncStudyPeriods(allowSilentRefresh: allowSilentRefresh, didAttemptRecovery: &didAttemptRecovery)

        // 3. Fetch grades for active study period
        if !periodId.isEmpty,
           let marksURL = URL(string: "https://diaryapi.kiasuo.ru/diary/api/lesson_marks/\(periodId)?id=\(studentId)") {
            let outcome = await authenticatedGET(
                url: marksURL,
                allowSilentRefresh: allowSilentRefresh,
                didAttemptRecovery: &didAttemptRecovery
            )
            switch outcome {
            case .success(let marksData, _, _):
                if let dto = try? JSONDecoder().decode(KiasuoLessonMarksResponseDTO.self, from: marksData) {
                    let parsed = KiasuoGradeParser.parseLessonMarks(dto)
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
                    defaults.set(Date(), forKey: KiasuoAuthConfig.lastGradeCheckKey)

                    if notifyNew && !newlyDetected.isEmpty {
                        for item in newlyDetected.prefix(5) {
                            KiasuoSessionClient.shared.sendNewGradeNotification(
                                subject: item.subject,
                                value: item.value,
                                shortDate: item.shortDate,
                                comment: item.comment
                            )
                        }
                    }
                }
            case .serverError, .networkError:
                statusMessage = "Нет связи с КИАСУО"
                return false
            case .authFailure:
                return false
            }
        }

        // 4. Fetch real schedule + real homeworks for current & next week
        await syncScheduleAndHomeworks(allowSilentRefresh: allowSilentRefresh, didAttemptRecovery: &didAttemptRecovery)

        // 5. Fetch saved final grade classes (if configured/captured)
        await syncFinalClasses(allowSilentRefresh: allowSilentRefresh, didAttemptRecovery: &didAttemptRecovery)

        authExpired = false
        lastSyncAt = Date()
        defaults.set(lastSyncAt, forKey: lastSyncKey)
        diagnostics = KiasuoSessionClient.shared.loadDiagnostics()
        statusMessage = "Синхронизировано · \(displayClass) (\(grades.count) оц.)"

        updateLiveActivityIfRunning()
        reloadWidgets()
        return true
    }

    private enum ProfileSyncResult {
        case ok
        case authFailed
        case networkOrServerError
    }

    private func syncUserProfile(allowSilentRefresh: Bool, didAttemptRecovery: inout Bool) async -> ProfileSyncResult {
        guard let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/user") else { return .networkOrServerError }
        let outcome = await authenticatedGET(
            url: url,
            allowSilentRefresh: allowSilentRefresh,
            didAttemptRecovery: &didAttemptRecovery
        )
        switch outcome {
        case .success(let data, _, _):
            guard let dto = try? JSONDecoder().decode(KiasuoUserResponseDTO.self, from: data) else {
                return .networkOrServerError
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
            return .ok

        case .authFailure:
            return .authFailed

        case .serverError, .networkError:
            return .networkOrServerError
        }
    }

    private func syncStudyPeriods(allowSilentRefresh: Bool, didAttemptRecovery: inout Bool) async {
        guard let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/study_periods?id=\(studentId)") else { return }
        let outcome = await authenticatedGET(
            url: url,
            allowSilentRefresh: allowSilentRefresh,
            didAttemptRecovery: &didAttemptRecovery
        )
        guard case .success(let data, _, _) = outcome,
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

    private func syncScheduleAndHomeworks(allowSilentRefresh: Bool, didAttemptRecovery: inout Bool) async {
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
            let outcome = await authenticatedGET(
                url: url,
                allowSilentRefresh: allowSilentRefresh,
                didAttemptRecovery: &didAttemptRecovery
            )
            guard case .success(let data, _, _) = outcome,
                  let schedDto = try? JSONDecoder().decode(KiasuoScheduleResponseDTO.self, from: data) else {
                continue
            }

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
        var dummy = false
        let outcome = await authenticatedGET(url: url, allowSilentRefresh: false, didAttemptRecovery: &dummy)
        guard case .success(let data, _, _) = outcome,
              let dto = try? JSONDecoder().decode(KiasuoStudentMarksResponseDTO.self, from: data) else { return }

        let (rows, avg) = Self.parseFinalDTO(dto)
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

    private func syncFinalClasses(allowSilentRefresh: Bool, didAttemptRecovery: inout Bool) async {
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
            let outcome = await authenticatedGET(
                url: url,
                allowSilentRefresh: allowSilentRefresh,
                didAttemptRecovery: &didAttemptRecovery
            )
            guard case .success(let data, _, _) = outcome,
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
            if let y = item.marks["6"] ?? item.marks["4"], let num = KiasuoGradeParser.normalizeNumeric(y) {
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
                self.reloadWidgets()
            }
            return
        }

        let status = ScheduleEngine.liveStatus(at: now, days: effectiveDays(relativeTo: now), className: displayClass)
        guard let built = LessonActivityAttributes.ContentState.from(status: status) else {
            statusMessage = "Сейчас нет активного урока или перемены"
            return
        }

        let attrs = LessonActivityAttributes(className: displayClass)
        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: built.state, staleDate: built.staleDate),
                pushType: nil
            )
            isLiveActivityRunning = true
            statusMessage = "Dynamic Island запущен для: \(built.state.shortSubject)"
            reloadWidgets()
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
        guard let built = LessonActivityAttributes.ContentState.from(status: status) else {
            Task {
                for act in activities {
                    let finalContent = ActivityContent(state: act.content.state, staleDate: nil)
                    await act.end(finalContent, dismissalPolicy: .immediate)
                }
                self.isLiveActivityRunning = false
            }
            return
        }

        let content = ActivityContent(state: built.state, staleDate: built.staleDate)
        Task {
            for act in activities {
                await act.update(content)
            }
        }
        #endif
    }
}
