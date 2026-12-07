import SwiftUI

enum PulseTab: String, CaseIterable {
    case home
    case schedule
    case grades
    case finals

    var title: String {
        switch self {
        case .home: return "Стена"
        case .schedule: return "Уроки"
        case .grades: return "Оценки"
        case .finals: return "Итоги"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .schedule: return "calendar"
        case .grades: return "graduationcap.fill"
        case .finals: return "rosette"
        }
    }
}

struct MainTabView: View {
    @ObservedObject var store: KiasuoStore
    @State private var tab: PulseTab = .home
    @State private var selectedDay: Int = ScheduleEngine.todaySchoolKey(from: Date()) ?? 1
    @State private var islandExpanded = false
    @State private var showSettings = false

    var body: some View {
        ZStack(alignment: .bottom) {
            PulseTheme.bg.ignoresSafeArea()

            // Mount hidden offscreen 1x1 WKWebView (WKWebsiteDataStore.default()) ONLY during foreground 401/403 recovery
            if store.isSilentRefreshing {
                KiasuoWebViewRepresentable(
                    url: URL(string: "https://pwa.kiasuo.ru/")!,
                    reloadToken: store.silentRefreshTrigger,
                    isSilentMode: true,
                    onCaptured: { type, value in
                        if type == "refreshToken" {
                            KiasuoSessionClient.shared.updateRefreshHint(refreshToken: value)
                        } else if type == "refreshEndpoint" {
                            KiasuoSessionClient.shared.updateRefreshHint(refreshEndpoint: value)
                        }
                    },
                    onHarvested: { harvest in
                        store.handleSilentWebHarvest(harvest)
                    },
                    onRedirectedToGosuslugi: { domain in
                        store.handleSilentWebRedirectedToGosuslugi(domain: domain)
                    },
                    onNetworkError: { error in
                        store.handleSilentWebNetworkError(error)
                    }
                )
                .frame(width: 1, height: 1)
                .opacity(0.001)
                .allowsHitTesting(false)
            }

            VStack(spacing: 14) {
                // Top Bar: Isolated Live Island Pill + Settings Gear
                HStack(alignment: .top, spacing: 10) {
                    if !islandExpanded {
                        Color.clear.frame(width: 38, height: 38)
                    }

                    TopIslandPill(store: store, expanded: $islandExpanded)

                    Button {
                        showSettings = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 38, height: 38)
                                .liquidGlass(cornerRadius: 19)
                            if store.authExpired || !store.hasStoredSession {
                                Circle()
                                    .fill(PulseTheme.red)
                                    .frame(width: 8, height: 8)
                                    .offset(x: -2, y: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)

                // Active Tab Content (NO global 1s redraw!)
                Group {
                    switch tab {
                    case .home:
                        HomeView(
                            store: store,
                            onOpenSchedule: { target in
                                selectedDay = target
                                tab = .schedule
                            },
                            onOpenGrades: {
                                tab = .grades
                            }
                        )
                    case .schedule:
                        ScheduleView(
                            store: store,
                            selectedDay: $selectedDay
                        )
                    case .grades:
                        GradesView(store: store)
                    case .finals:
                        FinalsView(store: store)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Floating 4-Tab Liquid Glass Bottom Bar
            HStack(spacing: 6) {
                ForEach(PulseTab.allCases, id: \.self) { item in
                    let isActive = tab == item
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            tab = item
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: item.icon)
                                .font(.system(size: 15, weight: .semibold))
                            if isActive {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .foregroundColor(isActive ? PulseTheme.bg : .white.opacity(0.68))
                        .padding(.horizontal, isActive ? 16 : 14)
                        .padding(.vertical, 10)
                        .background(
                            Capsule().fill(isActive ? Color.white : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .liquidGlass(cornerRadius: 999)
            .padding(.bottom, 10)
        }
        .onAppear {
            selectedDay = ScheduleEngine.todaySchoolKey(from: Date(), hasSaturday: store.hasSaturdayClasses) ?? 1
            store.updateLiveActivityIfRunning(at: Date())
        }
        .sheet(isPresented: $store.showLoginSheet) {
            KiasuoAuthSheetView(store: store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheetView(store: store)
        }
    }
}

private struct TopIslandPill: View {
    @ObservedObject var store: KiasuoStore
    @Binding var expanded: Bool

    var body: some View {
        let initialPhase = ScheduleEngine.liveStatus(at: Date(), days: store.effectiveDays(relativeTo: Date()), className: store.displayClass).phase
        let interval: TimeInterval = (initialPhase == .active || initialPhase == .breakTime || initialPhase == .before) ? 1.0 : 20.0

        TimelineView(.periodic(from: .now, by: interval)) { context in
            let now = context.date
            let status = ScheduleEngine.liveStatus(at: now, days: store.effectiveDays(relativeTo: now), className: store.displayClass)

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(status.phase == .active ? PulseTheme.red : (status.phase == .breakTime || status.phase == .before ? PulseTheme.amber : .white.opacity(0.5)))
                            .frame(width: 8, height: 8)
                        Text(status.islandTitle)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(status.rightBadge)
                            .font(.system(size: 11, weight: status.phase == .active ? .bold : .medium, design: .monospaced))
                            .foregroundColor(status.phase == .active ? PulseTheme.redBright : .white.opacity(0.62))
                            .monospacedDigit()
                    }

                    if expanded {
                        Divider().background(Color.white.opacity(0.12))
                        HStack {
                            Text(status.headline)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer()
                            Text("\(ScheduleEngine.weekdayShort(from: now)) · \(ScheduleEngine.formattedDate(from: now))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.45))
                        }
                        Text(status.subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.75))
                        if let hint = status.nextHint {
                            Text(hint)
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.5))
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
                }
                .padding(.horizontal, 16)
                .padding(.vertical, expanded ? 14 : 10)
                .frame(maxWidth: expanded ? .infinity : 256)
                .background(
                    RoundedRectangle(cornerRadius: expanded ? 26 : 999, style: .continuous)
                        .fill(Color.black)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: expanded ? 26 : 999, style: .continuous)
                        .strokeBorder(status.phase == .active ? PulseTheme.red.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }
}
