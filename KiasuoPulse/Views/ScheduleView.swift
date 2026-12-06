import SwiftUI

struct ScheduleView: View {
    @ObservedObject var store: KiasuoStore
    @Binding var selectedDay: Int
    @State private var showEditor = false

    var body: some View {
        let initial = ScheduleEngine.liveStatus(at: Date(), days: store.effectiveDays(relativeTo: Date()), className: store.displayClass)
        let interval: TimeInterval = (initial.phase == .active || initial.phase == .breakTime || initial.phase == .before) ? 1.0 : 30.0

        TimelineView(.periodic(from: .now, by: interval)) { context in
            let now = context.date
            let effDays = store.effectiveDays(relativeTo: now)
            let status = ScheduleEngine.liveStatus(at: now, days: effDays, className: store.displayClass)
            let hasSat = store.hasSaturdayClasses
            let dayRange = hasSat ? Array(1...6) : Array(1...5)
            let todayKey = ScheduleEngine.todaySchoolKey(from: now, hasSaturday: hasSat)
            let isViewingToday = todayKey != nil && selectedDay == todayKey
            let curSec = ScheduleEngine.currentSeconds(from: now)
            let lessons = effDays[selectedDay]?.lessons ?? []
            let isOverridden = store.hasOverride(forWeekday: selectedDay, relativeTo: now)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Header
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(":: РАСПИСАНИЕ · \(store.displayClass)")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .tracking(2.0)
                                .foregroundColor(.white.opacity(0.75))
                            Text("\(ScheduleEngine.weekdayFull(from: now)), \(ScheduleEngine.formattedDate(from: now)) · \(ScheduleEngine.clockString(from: now))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white.opacity(0.5))
                        }
                        Spacer()

                        HStack(spacing: 6) {
                            if status.phase != .empty {
                                Button {
                                    showEditor = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "camera.viewfinder")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("ЗАМЕНЫ")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    }
                                    .foregroundColor(isOverridden ? PulseTheme.amber : .white.opacity(0.85))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(isOverridden ? PulseTheme.amber.opacity(0.18) : Color.white.opacity(0.10))
                                    )
                                }
                            }

                            #if ENABLE_LIVE_ACTIVITY
                            if status.activityLesson != nil {
                                Button {
                                    store.toggleLiveActivity(for: now)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: store.isLiveActivityRunning ? "livephoto.slash" : "rectangle.inset.filled.and.person.filled")
                                            .font(.system(size: 11))
                                        Text(store.isLiveActivityRunning ? "СТОП" : "ОСТРОВОК")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    }
                                    .foregroundColor(store.isLiveActivityRunning ? .white : PulseTheme.bg)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(store.isLiveActivityRunning ? PulseTheme.red : Color.white)
                                    )
                                }
                            }
                            #endif
                        }
                    }

                    // Live Banner
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(status.phase == .active ? PulseTheme.red : (status.phase == .breakTime || status.phase == .before ? PulseTheme.amber : .white.opacity(0.45)))
                                    .frame(width: 8, height: 8)
                                Text(status.badge)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .tracking(1.4)
                                    .foregroundColor(.white.opacity(0.78))
                                    .lineLimit(1)
                            }
                            Spacer()

                            if status.phase == .active || status.phase == .breakTime || status.phase == .before {
                                Text(status.phase == .active ? "ост. \(status.rightBadge)" : "через \(status.rightBadge)")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundColor(status.phase == .active ? PulseTheme.redBright : PulseTheme.amber)
                                    .monospacedDigit()
                            }

                            if let tk = todayKey, selectedDay != tk {
                                Button {
                                    selectedDay = tk
                                } label: {
                                    Text("СЕГОДНЯ")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(PulseTheme.bg)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white))
                                }
                            } else if status.phase == .done, let nk = status.nextDayKey, selectedDay != nk {
                                Button {
                                    selectedDay = nk
                                } label: {
                                    Text("\(status.nextDayShort ?? "ПН") →")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white.opacity(0.16)))
                                }
                            }
                        }

                        Text(status.headline)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                        Text(status.subtitle)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.6))

                        if status.phase == .active || status.phase == .breakTime {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.12))
                                    Capsule()
                                        .fill(status.phase == .active ? PulseTheme.red : PulseTheme.amber)
                                        .frame(width: geo.size.width * max(0.02, min(1.0, status.progress)))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                    .padding(14)
                    .modifier(bannerStyle(phase: status.phase))

                    if status.phase == .empty {
                        VStack(spacing: 12) {
                            Text("Расписание загрузится из КИАСУО")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                            Text("Войди через Госуслуги — приложение подтянет твои уроки, учителей и сохранит их офлайн. Время звонков можно настроить в шестерёнке сверху.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.55))
                                .multilineTextAlignment(.center)
                            Button {
                                store.loginSheetMode = .auth
                                store.showLoginSheet = true
                            } label: {
                                Text("ВОЙТИ ЧЕРЕЗ ГОСУСЛУГИ")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 11)
                                    .liquidGlassBright(cornerRadius: 16)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .liquidGlass(cornerRadius: 24)
                    } else {
                        // Day Selector
                        HStack(spacing: 6) {
                            ForEach(dayRange, id: \.self) { d in
                                let label = ScheduleEngine.weekdaysShort[d]
                                let isSelected = selectedDay == d
                                let isToday = todayKey == d
                                Button {
                                    selectedDay = d
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Text(label)
                                            .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .monospaced))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .modifier(DayTabStyle(selected: isSelected))
                                        if isToday {
                                            Circle()
                                                .fill(PulseTheme.red)
                                                .frame(width: 6, height: 6)
                                                .padding(6)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if isOverridden {
                            HStack(spacing: 8) {
                                Circle().fill(PulseTheme.amber).frame(width: 7, height: 7)
                                Text("ЗАМЕНЫ НА \(ScheduleEngine.formattedDate(from: ScheduleEngine.targetDate(forWeekday: selectedDay, relativeTo: now)).uppercased()) · АВТОСБРОС")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(PulseTheme.amber)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    store.clearDayOverride(forWeekday: selectedDay, relativeTo: now)
                                } label: {
                                    Text("СБРОСИТЬ")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(Color.white.opacity(0.14)))
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .liquidGlassBreak(cornerRadius: 14)
                        }

                        if lessons.isEmpty {
                            Text("На этот день уроков в КИАСУО нет")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.white.opacity(0.45))
                                .frame(maxWidth: .infinity)
                                .padding(20)
                                .liquidGlass(cornerRadius: 18)
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(lessons) { l in
                                    let isCurrent = isViewingToday && curSec >= l.startSeconds && curSec < l.endSeconds
                                    let isPassed = isViewingToday && curSec >= l.endSeconds
                                    let isNextToday = isViewingToday && (status.phase == .breakTime || status.phase == .before) && status.nextLessonNum == l.num
                                    let showBreakBefore = isViewingToday && status.phase == .breakTime && status.nextLessonNum == l.num
                                    let isWeekendFirst = status.phase == .weekend && selectedDay == status.targetDayKey && l.num == lessons.first?.num

                                    if showBreakBefore {
                                        HStack {
                                            HStack(spacing: 8) {
                                                Circle().fill(PulseTheme.amber).frame(width: 7, height: 7)
                                                Text("ПЕРЕМЕНА · ДО ЗВОНКА")
                                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                    .foregroundColor(PulseTheme.amber)
                                            }
                                            Spacer()
                                            Text(ScheduleEngine.formatCountdown(status.secsLeft ?? 0))
                                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                .foregroundColor(PulseTheme.amber)
                                                .monospacedDigit()
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .liquidGlassBreak(cornerRadius: 16)
                                    }

                                    VStack(spacing: 8) {
                                        HStack(spacing: 12) {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .fill(isCurrent ? PulseTheme.red : (isNextToday ? Color.white : Color.white.opacity(0.08)))
                                                if isPassed {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundColor(.white.opacity(0.55))
                                                } else {
                                                    Text(l.isConsultation ? "К" : "\(l.num)")
                                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                        .foregroundColor(isNextToday ? PulseTheme.bg : .white)
                                                }
                                            }
                                            .frame(width: 34, height: 34)

                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(l.subject)
                                                        .font(.system(size: 14, weight: .semibold))
                                                        .foregroundColor(.white)
                                                        .lineLimit(1)
                                                    if isCurrent {
                                                        Text("ИДЁТ")
                                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                            .foregroundColor(.white)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(RoundedRectangle(cornerRadius: 5).fill(PulseTheme.red))
                                                    } else if isNextToday {
                                                        Text("СЛЕД.")
                                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                            .foregroundColor(.white)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.16)))
                                                    } else if isWeekendFirst {
                                                        Text("БЛИЖАЙШИЙ")
                                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                            .foregroundColor(.white.opacity(0.8))
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
                                                    } else if l.isConsultation {
                                                        Circle().fill(PulseTheme.red).frame(width: 6, height: 6)
                                                    }
                                                }

                                                let meta = [l.teacher, l.room.isEmpty ? "" : "каб. \(l.room)"].filter { !$0.isEmpty }.joined(separator: " · ")
                                                if !meta.isEmpty {
                                                    Text(meta)
                                                        .font(.system(size: 12))
                                                        .foregroundColor(.white.opacity(0.52))
                                                        .lineLimit(1)
                                                }
                                            }

                                            Spacer()

                                            VStack(alignment: .trailing, spacing: 2) {
                                                if isCurrent {
                                                    Text(ScheduleEngine.formatCountdown(l.endSeconds - curSec))
                                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                        .foregroundColor(PulseTheme.redBright)
                                                        .monospacedDigit()
                                                    Text("до \(l.end)")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.5))
                                                } else {
                                                    Text(l.start)
                                                        .font(.system(size: 12, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.78))
                                                    Text(l.end)
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.4))
                                                }
                                            }
                                        }

                                        if isCurrent {
                                            let pct = min(1.0, max(0.02, Double(curSec - l.startSeconds) / Double(max(1, l.endSeconds - l.startSeconds))))
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(Color.white.opacity(0.12))
                                                    Capsule()
                                                        .fill(PulseTheme.red)
                                                        .frame(width: geo.size.width * pct)
                                                }
                                            }
                                            .frame(height: 4)
                                        }
                                    }
                                    .padding(14)
                                    .modifier(lessonRowStyle(isCurrent: isCurrent, isNext: isNextToday, isConsult: l.isConsultation))
                                    .opacity(isPassed ? 0.45 : 1.0)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 108)
            }
        }
        .sheet(isPresented: $showEditor) {
            ScheduleEditorSheet(store: store, dayKey: selectedDay)
        }
    }

    private func bannerStyle(phase: LivePhase) -> LiquidGlassModifier {
        switch phase {
        case .active:
            return LiquidGlassModifier(cornerRadius: 20, tint: PulseTheme.red, borderColor: PulseTheme.red.opacity(0.75), glowColor: PulseTheme.red)
        case .breakTime:
            return LiquidGlassModifier(cornerRadius: 20, tint: PulseTheme.amber, borderColor: PulseTheme.amber.opacity(0.45))
        default:
            return LiquidGlassModifier(cornerRadius: 20)
        }
    }

    private func lessonRowStyle(isCurrent: Bool, isNext: Bool, isConsult: Bool) -> LiquidGlassModifier {
        if isCurrent {
            return LiquidGlassModifier(cornerRadius: 18, tint: PulseTheme.red, borderColor: PulseTheme.red.opacity(0.85), glowColor: PulseTheme.red)
        }
        if isNext {
            return LiquidGlassModifier(cornerRadius: 18, borderColor: Color.white.opacity(0.36))
        }
        if isConsult {
            return LiquidGlassModifier(cornerRadius: 18, borderColor: PulseTheme.red.opacity(0.4))
        }
        return LiquidGlassModifier(cornerRadius: 18)
    }
}

private struct DayTabStyle: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        if selected {
            content.liquidGlassBright(cornerRadius: 16)
        } else {
            content
                .foregroundColor(.white.opacity(0.72))
                .liquidGlass(cornerRadius: 16)
        }
    }
}
