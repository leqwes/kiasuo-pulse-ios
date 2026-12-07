import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var store: KiasuoStore
    @Environment(\.dismiss) private var dismiss

    @State private var manualToken = ""
    @State private var manualStudentId = ""
    @State private var manualPeriodId = ""
    @State private var manualClass10Id = ""
    @State private var manualClass11Id = ""
    @State private var showAdvanced = false

    var body: some View {
        NavigationView {
            ZStack {
                PulseTheme.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Account & Profile Card
                        VStack(alignment: .leading, spacing: 12) {
                            Label("ПРОФИЛЬ КИАСУО", systemImage: "person.crop.circle.fill")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.75))

                            if !store.studentName.isEmpty {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(store.studentName) · \(store.displayClass)")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.white)
                                    if !store.schoolName.isEmpty {
                                        Text(store.schoolName)
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.55))
                                    }
                                }
                            }

                            if store.profiles.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(store.profiles) { p in
                                            let selected = p.id == store.studentId
                                            Button {
                                                store.selectProfile(p)
                                            } label: {
                                                Text("\(p.fullName) (\(p.schoolClass))")
                                                    .font(.system(size: 11, weight: selected ? .bold : .medium))
                                                    .foregroundColor(selected ? PulseTheme.bg : .white.opacity(0.75))
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 7)
                                                    .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.10)))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                Circle()
                                    .fill(store.authExpired || !store.hasStoredSession ? PulseTheme.red : (store.isSilentRefreshing ? PulseTheme.amber : PulseTheme.emerald))
                                    .frame(width: 8, height: 8)
                                Text(store.tokenStatusText)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white)
                            }

                            if let last = store.lastSyncAt {
                                Text("Последний синк: \(last.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.5))
                            }

                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    store.loginSheetMode = .auth
                                    store.showLoginSheet = true
                                }
                            } label: {
                                Text("ВОЙТИ ЧЕРЕЗ ГОСУСЛУГИ")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .liquidGlassBright(cornerRadius: 16)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task { await store.syncAll(notifyNew: true, allowSilentRefresh: true) }
                                } label: {
                                    Text(store.isSyncing ? "СИНК..." : "СИНХРОНИЗИРОВАТЬ")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.10)))
                                }

                                Button {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                        store.loginSheetMode = .captureFinals
                                        store.showLoginSheet = true
                                    }
                                } label: {
                                    Text("ИТОГОВЫЕ")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.85))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)))
                                }
                            }

                            if store.hasStoredSession {
                                Button {
                                    store.signOut()
                                } label: {
                                    Text("ВЫЙТИ ИЗ АККАУНТА")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundColor(PulseTheme.redBright)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                            }

                            if !store.statusMessage.isEmpty {
                                Text(store.statusMessage)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.78))
                            }

                            // Compact Session & Error Diagnostics (Key Names Only — NEVER Values)
                            sessionDiagnosticsBox
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 24)

                        // Bell Schedule Preset Card
                        VStack(alignment: .leading, spacing: 10) {
                            Label("РАСПИСАНИЕ ЗВОНКОВ", systemImage: "clock.fill")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.75))

                            Text("Используется, если школа не отдаёт точное время начала уроков в КИАСУО.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.55))

                            VStack(spacing: 6) {
                                ForEach(BellPreset.allCases) { preset in
                                    let active = store.bellPreset == preset
                                    Button {
                                        store.setBellPreset(preset)
                                    } label: {
                                        HStack {
                                            Text(preset.rawValue)
                                                .font(.system(size: 12, weight: active ? .bold : .regular, design: .monospaced))
                                                .foregroundColor(active ? PulseTheme.bg : .white.opacity(0.85))
                                            Spacer()
                                            if active {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundColor(PulseTheme.bg)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(active ? Color.white : Color.white.opacity(0.06)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 24)

                        // Notifications Card
                        VStack(alignment: .leading, spacing: 12) {
                            Label("УВЕДОМЛЕНИЯ IPHONE", systemImage: "bell.badge.fill")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.75))

                            Text("iOS периодически проверяет КИАСУО в фоне и присылает уведомление при появлении новой оценки — без сервера и ПК.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.6))

                            HStack(spacing: 10) {
                                Button {
                                    store.requestNotificationPermission()
                                } label: {
                                    Text(store.notificationsAllowed ? "УВЕДОМЛЕНИЯ ВКЛ." : "ВКЛЮЧИТЬ")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .liquidGlassBright(cornerRadius: 14)
                                }

                                Button {
                                    store.sendLocalNotification(
                                        title: "КИАСУО PULSE · Тест",
                                        body: "Локальные уведомления на iPhone работают!"
                                    )
                                } label: {
                                    Text("ТЕСТ")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.10)))
                                }
                            }
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 24)

                        #if ENABLE_LIVE_ACTIVITY
                        VStack(alignment: .leading, spacing: 10) {
                            Label("DYNAMIC ISLAND И КОМАНДЫ", systemImage: "platter.filled.top.iphone")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.75))

                            Text("Показывает текущий урок и автоматически переходит в перемену на звонке. Доступно действие «Обновить островок КИАСУО» в приложении «Команды» для автоматизации по времени.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.6))

                            Button {
                                store.toggleLiveActivity()
                            } label: {
                                Text(store.isLiveActivityRunning ? "ОСТАНОВИТЬ ОСТРОВОК" : "ЗАПУСТИТЬ ДЛЯ ТЕКУЩЕГО УРОКА")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(store.isLiveActivityRunning ? PulseTheme.red : Color.white.opacity(0.12)))
                            }
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 24)
                        #endif

                        // Advanced Manual Parameters
                        DisclosureGroup(isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Student ID: \(store.studentId.isEmpty ? "авто" : store.studentId) · Period: \(store.periodId.isEmpty ? "авто" : store.periodId)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.5))

                                TextField("Student ID (определяется сам)", text: $manualStudentId)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                TextField("Period ID (определяется сам)", text: $manualPeriodId)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                TextField("Итоговые 10 кл. ID (опционально)", text: $manualClass10Id)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                TextField("Итоговые 11 кл. ID (опционально)", text: $manualClass11Id)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                TextField("Bearer JWT (если вставлять вручную)", text: $manualToken)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                Button {
                                    store.saveCredentials(
                                        token: manualToken.isEmpty ? store.bearerToken : manualToken,
                                        studentId: manualStudentId.isEmpty ? nil : manualStudentId,
                                        periodId: manualPeriodId.isEmpty ? nil : manualPeriodId
                                    )
                                    store.saveFinalClassIds(
                                        class10: manualClass10Id,
                                        class11: manualClass11Id
                                    )
                                    manualToken = ""
                                    Task { await store.syncAll(notifyNew: false) }
                                } label: {
                                    Text("СОХРАНИТЬ ПАРАМЕТРЫ")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.12)))
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            Text("РАСШИРЕННЫЕ ПАРАМЕТРЫ API")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.65))
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 24)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundColor(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            manualStudentId = store.studentId
            manualPeriodId = store.periodId
            manualClass10Id = store.class10Id
            manualClass11Id = store.class11Id
            store.reloadSharedCacheIfNewer()
        }
    }

    private var sessionDiagnosticsBox: some View {
        let diag = store.diagnostics
        let httpLabel = diag.lastHttpStatus.map { "HTTP \($0)" } ?? "—"
        let domainLabel = diag.lastFinalDomain.isEmpty ? "—" : diag.lastFinalDomain
        let cookieKeys = diag.cookieKeyNames.isEmpty ? "нет" : diag.cookieKeyNames.joined(separator: ", ")
        let storageKeys = diag.storageKeyNames.isEmpty ? "нет" : diag.storageKeyNames.joined(separator: ", ")
        let appGroupLabel = SharedAppGroup.groupIdentifier ?? "standard (fallback)"

        return VStack(alignment: .leading, spacing: 5) {
            Text("ДИАГНОСТИКА СЕССИИ")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(1.1)
                .foregroundColor(.white.opacity(0.45))

            Text("Код: \(httpLabel) · Домен: \(domainLabel)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.75))

            if !diag.lastErrorDescription.isEmpty {
                Text("Ошибка: \(diag.lastErrorDescription)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(PulseTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Куки (ключи): \(cookieKeys)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)

            Text("Storage (ключи): \(storageKeys)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)

            Text("App Group: \(appGroupLabel)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.42))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}
