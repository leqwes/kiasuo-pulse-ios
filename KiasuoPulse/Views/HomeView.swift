import SwiftUI

struct HomeView: View {
    @ObservedObject var store: KiasuoStore
    let onOpenSchedule: (Int) -> Void
    let onOpenGrades: () -> Void

    @State private var newSubject = ""
    @State private var newText = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 16) {
                // Hero Clock (updates every 15s, zero 1s redraws)
                HomeClockCard(store: store)

                // Live Lesson Status Card (only this small card ticks)
                HomeLiveStatusCard(store: store, onOpenSchedule: onOpenSchedule)

                // Recent Grades Card (100% static between syncs!)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(":: СВЕЖИЕ ОЦЕНКИ")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(1.6)
                            .foregroundColor(.white.opacity(0.6))
                        Spacer()
                        Button {
                            onOpenGrades()
                        } label: {
                            Text("ВСЕ (\(store.grades.count)) →")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.75))
                        }
                    }
                    .padding(.horizontal, 4)

                    if store.recentNumericGrades.isEmpty {
                        Button {
                            store.loginSheetMode = .auth
                            store.showLoginSheet = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Подключи дневник КИАСУО")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text("Войди через Госуслуги — оценки и домашка подгрузятся сами")
                                        .font(.system(size: 12))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(.white.opacity(0.5))
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.05)))
                        }
                    } else {
                        VStack(spacing: 8) {
                            ForEach(Array(store.recentNumericGrades.prefix(4).enumerated()), id: \.element.id) { idx, g in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(g.subject)
                                                .font(.system(size: 14, weight: .semibold))
                                                .lineLimit(1)
                                            if g.isNew {
                                                Circle()
                                                    .fill(PulseTheme.red)
                                                    .frame(width: 7, height: 7)
                                            }
                                        }
                                        Text("\(g.shortDate)\(g.comment.isEmpty ? "" : " · \(g.comment)")")
                                            .font(.system(size: 11))
                                            .opacity(idx == 0 ? 0.65 : 0.50)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(g.value)
                                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .modifier(RecentRowStyle(isFirst: idx == 0))
                            }
                        }
                    }
                }
                .padding(16)
                .liquidGlass(cornerRadius: 28)

                // Real Homework from KIASUO + Personal Tasks
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(":: ДОМАШКА · КИАСУО")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(1.6)
                            .foregroundColor(.white.opacity(0.6))
                        Spacer()
                        let activeCount = store.upcomingHomeworks.filter { !$0.done }.count + store.customTasks.filter { !$0.done }.count
                        Text("\(activeCount) АКТ.")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .padding(.horizontal, 4)

                    HStack(spacing: 8) {
                        TextField("Предмет", text: $newSubject)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .frame(width: 92)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.10)))

                        TextField("Своя задача...", text: $newText)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.10)))

                        Button {
                            store.addCustomTask(subject: newSubject, text: newText)
                            newSubject = ""
                            newText = ""
                        } label: {
                            Text("+")
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundColor(PulseTheme.bg)
                                .frame(width: 36, height: 36)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                        }
                    }

                    VStack(spacing: 8) {
                        ForEach(store.customTasks) { task in
                            Button {
                                store.toggleCustomTask(task)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.subject.uppercased())
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.55))
                                        Text(task.text)
                                            .font(.system(size: 13))
                                            .foregroundColor(.white.opacity(0.92))
                                            .strikethrough(task.done)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                    Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(task.done ? .white : .white.opacity(0.28))
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(task.done ? 0.02 : 0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08)))
                                .opacity(task.done ? 0.5 : 1)
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(store.upcomingHomeworks) { hw in
                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    store.toggleHomework(hw)
                                } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(hw.subject.uppercased())
                                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                    .foregroundColor(.white.opacity(0.60))
                                                    .lineLimit(1)
                                                if !hw.shortCheckDate.isEmpty {
                                                    Text("ДО \(hw.shortCheckDate)")
                                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                        .foregroundColor(PulseTheme.redBright)
                                                }
                                            }
                                            Text(hw.text)
                                                .font(.system(size: 13))
                                                .foregroundColor(.white.opacity(0.90))
                                                .strikethrough(hw.done)
                                                .multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                                .lineLimit(5)
                                        }
                                        Spacer()
                                        Image(systemName: hw.done ? "checkmark.circle.fill" : "circle")
                                            .foregroundColor(hw.done ? .white : .white.opacity(0.28))
                                    }
                                }
                                .buttonStyle(.plain)

                                if !hw.links.isEmpty {
                                    HStack(spacing: 8) {
                                        ForEach(hw.links) { link in
                                            if let url = URL(string: link.url) {
                                                Link(destination: url) {
                                                    Label(link.title, systemImage: "link")
                                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                        .foregroundColor(PulseTheme.sky)
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(Capsule().fill(PulseTheme.sky.opacity(0.14)))
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(hw.done ? 0.02 : 0.05)))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08)))
                            .opacity(hw.done ? 0.45 : 1)
                        }
                    }
                }
                .padding(16)
                .liquidGlass(cornerRadius: 28)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 108)
        }
    }
}

private struct HomeClockCard: View {
    @ObservedObject var store: KiasuoStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15.0)) { context in
            let now = context.date
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(":: \(ScheduleEngine.weekdayFull(from: now).uppercased()) · \(ScheduleEngine.formattedDate(from: now).uppercased()) · \(store.displayClass)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.6)
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                    DotMatrixView(value: ScheduleEngine.clockString(from: now), dotSize: 4.5, gap: 2.5)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("СРЕДНИЙ")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.4)
                        .foregroundColor(.white.opacity(0.5))
                    Text(store.overallAverage.map { String(format: "%.2f", $0) } ?? "—")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(.white)

                    Button {
                        if store.bearerToken.isEmpty || store.authExpired {
                            store.loginSheetMode = .auth
                            store.showLoginSheet = true
                        } else {
                            Task { await store.syncAll(notifyNew: true) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.isSyncing ? "arrow.triangle.2.circlepath" : (store.bearerToken.isEmpty ? "person.badge.key" : "arrow.clockwise"))
                                .font(.system(size: 10, weight: .semibold))
                            Text(store.bearerToken.isEmpty ? "ВОЙТИ" : (store.isSyncing ? "СИНК..." : "СИНК"))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                }
            }
            .padding(20)
            .liquidGlass(cornerRadius: 30)
        }
    }
}

private struct HomeLiveStatusCard: View {
    @ObservedObject var store: KiasuoStore
    let onOpenSchedule: (Int) -> Void

    var body: some View {
        let initial = ScheduleEngine.liveStatus(at: Date(), days: store.effectiveDays(relativeTo: Date()), className: store.displayClass)
        let interval: TimeInterval = (initial.phase == .active || initial.phase == .breakTime || initial.phase == .before) ? 1.0 : 30.0

        TimelineView(.periodic(from: .now, by: interval)) { context in
            let status = ScheduleEngine.liveStatus(at: context.date, days: store.effectiveDays(relativeTo: context.date), className: store.displayClass)
            Button {
                if status.phase == .empty {
                    store.loginSheetMode = .auth
                    store.showLoginSheet = true
                } else {
                    onOpenSchedule(status.targetDayKey)
                }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(status.phase == .active ? PulseTheme.red : (status.phase == .breakTime || status.phase == .before ? PulseTheme.amber : .white.opacity(0.45)))
                                .frame(width: 8, height: 8)
                            Text(status.badge)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(
                            status.phase == .active
                                ? "ост. \(status.rightBadge)"
                                : (status.phase == .breakTime || status.phase == .before ? "через \(status.rightBadge)" : "УРОКИ →")
                        )
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(status.phase == .active ? PulseTheme.redBright : (status.phase == .breakTime || status.phase == .before ? PulseTheme.amber : .white.opacity(0.55)))
                        .monospacedDigit()
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(status.headline)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                        Text(status.subtitle)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.62))
                            .multilineTextAlignment(.leading)
                        if let hint = status.nextHint {
                            Text(hint)
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }

                    if status.phase == .active || status.phase == .breakTime {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule()
                                    .fill(status.phase == .active ? PulseTheme.red : PulseTheme.amber)
                                    .frame(width: geo.size.width * max(0.02, min(1.0, status.progress)))
                            }
                        }
                        .frame(height: 5)
                    }
                }
                .padding(16)
                .modifier(
                    status.phase == .active
                        ? LiquidGlassModifier(cornerRadius: 28, tint: PulseTheme.red, borderColor: PulseTheme.red.opacity(0.75), glowColor: PulseTheme.red)
                        : (status.phase == .breakTime
                            ? LiquidGlassModifier(cornerRadius: 28, tint: PulseTheme.amber, borderColor: PulseTheme.amber.opacity(0.45))
                            : LiquidGlassModifier(cornerRadius: 28))
                )
            }
            .buttonStyle(.plain)
        }
    }
}

private struct RecentRowStyle: ViewModifier {
    let isFirst: Bool
    func body(content: Content) -> some View {
        if isFirst {
            content.liquidGlassBright(cornerRadius: 16)
        } else {
            content
                .foregroundColor(.white)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07)))
        }
    }
}
