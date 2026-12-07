import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private struct LiveActivityRenderModel {
    let accent: Color
    let badgeLabel: String
    let title: String
    let subtitle: String
    let nextLine: String?
    let compactTitle: String
    let timerRange: ClosedRange<Date>?
    let isFinished: Bool
    let isStaleTransition: Bool
}

struct LessonLiveActivityWidget: Widget {
    private let accentRed = Color(red: 215/255, green: 25/255, blue: 33/255)
    private let accentAmber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let accentMuted = Color.white.opacity(0.65)

    private func renderModel(for context: ActivityViewContext<LessonActivityAttributes>) -> LiveActivityRenderModel {
        let s = context.state

        if context.isStale {
            // Automatic zero-wakeup transition the exact second `staleDate` (`endDate`) is reached
            if s.mode == "active" {
                if let nextSubj = s.nextSubject, !nextSubj.isEmpty,
                   let nextStart = s.nextStartDate, nextStart > s.endDate {
                    let roomClean = (s.nextRoom ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let roomSuffix = roomClean.isEmpty ? "" : ", каб. \(roomClean)"
                    return LiveActivityRenderModel(
                        accent: accentAmber,
                        badgeLabel: "ПЕРЕМ",
                        title: "Перемена · Далее: \(nextSubj)\(roomSuffix)",
                        subtitle: roomClean.isEmpty ? "Подготовься к следующему уроку" : "Каб. \(roomClean) · до звонка",
                        nextLine: nil,
                        compactTitle: s.nextShortSubject ?? "Перем",
                        timerRange: s.endDate...nextStart,
                        isFinished: false,
                        isStaleTransition: true
                    )
                } else {
                    return LiveActivityRenderModel(
                        accent: accentMuted,
                        badgeLabel: "ФИНИШ",
                        title: "Уроки завершены",
                        subtitle: "Нажми обновить, чтобы скрыть островок",
                        nextLine: nil,
                        compactTitle: "Готово",
                        timerRange: nil,
                        isFinished: true,
                        isStaleTransition: true
                    )
                }
            } else {
                // Break or pre-lesson countdown reached 0 -> next lesson has started
                let roomClean = s.room.trimmingCharacters(in: .whitespacesAndNewlines)
                let meta = [roomClean.isEmpty ? "" : "каб. \(roomClean)", s.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
                let range: ClosedRange<Date>? = (s.nextStartDate != nil && s.nextStartDate! > s.endDate)
                    ? (s.endDate...s.nextStartDate!)
                    : nil
                return LiveActivityRenderModel(
                    accent: accentRed,
                    badgeLabel: "УРОК",
                    title: s.subject,
                    subtitle: meta.isEmpty ? "Урок начался" : meta,
                    nextLine: nil,
                    compactTitle: s.shortSubject,
                    timerRange: range,
                    isFinished: false,
                    isStaleTransition: true
                )
            }
        }

        // Fresh (non-stale) state
        let isBreak = s.mode == "break"
        let isBefore = s.mode == "before"
        let accent = (isBreak || isBefore) ? accentAmber : accentRed
        let roomClean = s.room.trimmingCharacters(in: .whitespacesAndNewlines)
        let roomSuffix = roomClean.isEmpty ? "" : ", каб. \(roomClean)"

        let title: String
        if isBreak {
            title = "Перемена · Далее: \(s.subject)\(roomSuffix)"
        } else if isBefore {
            title = "Скоро: \(s.subject)\(roomSuffix)"
        } else {
            title = s.subject
        }

        let meta = [roomClean.isEmpty ? "" : "каб. \(roomClean)", s.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
        let nextLine: String?
        if !isBreak && !isBefore, let nextSubj = s.nextSubject, !nextSubj.isEmpty {
            let nr = (s.nextRoom ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            nextLine = nr.isEmpty ? "далее: \(nextSubj)" : "далее: \(nextSubj) (каб. \(nr))"
        } else {
            nextLine = nil
        }

        return LiveActivityRenderModel(
            accent: accent,
            badgeLabel: s.lessonNumLabel,
            title: title,
            subtitle: meta,
            nextLine: nextLine,
            compactTitle: s.shortSubject,
            timerRange: s.startDate <= s.endDate ? (s.startDate...s.endDate) : nil,
            isFinished: false,
            isStaleTransition: false
        )
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            let vm = renderModel(for: context)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(vm.accent)
                        .frame(width: 8, height: 8)
                    Text("\(context.attributes.className) · \(vm.badgeLabel)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.75))
                    Spacer()

                    if let range = vm.timerRange {
                        Text(timerInterval: range, countsDown: true)
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.accent)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    } else {
                        Text(vm.isFinished ? "DONE" : "LIVE")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.accent)
                    }

                    Button(intent: RefreshKiasuoIslandIntent()) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        let bottomMeta = [vm.subtitle, vm.nextLine ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !bottomMeta.isEmpty {
                            Text(bottomMeta)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }

                if let range = vm.timerRange {
                    ProgressView(timerInterval: range, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(vm.accent)
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 8/255, green: 8/255, blue: 12/255))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let vm = renderModel(for: context)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.accent)
                            .frame(width: 8, height: 8)
                        Text(vm.badgeLabel)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    if let range = vm.timerRange {
                        Text(timerInterval: range, countsDown: true)
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.accent)
                            .monospacedDigit()
                            .frame(maxWidth: 68, alignment: .trailing)
                            .padding(.trailing, 4)
                    } else {
                        Text(vm.isFinished ? "ГОТОВО" : "ИДЁТ")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.accent)
                            .padding(.trailing, 4)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(vm.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        HStack(spacing: 8) {
                            let infoLine = [vm.subtitle, vm.nextLine ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !infoLine.isEmpty {
                                Text(infoLine)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.62))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Button(intent: RefreshKiasuoIslandIntent()) {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Обновить")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                        }

                        if let range = vm.timerRange {
                            ProgressView(timerInterval: range, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .tint(vm.accent)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(vm.accent)
                        .frame(width: 6, height: 6)
                    Text(vm.compactTitle)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            } compactTrailing: {
                if let range = vm.timerRange {
                    Text(timerInterval: range, countsDown: true)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(vm.accent)
                        .monospacedDigit()
                        .frame(maxWidth: 46, alignment: .trailing)
                } else {
                    Text(vm.isFinished ? "✓" : "•••")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(vm.accent)
                }
            } minimal: {
                ZStack {
                    Circle().fill(vm.accent.opacity(0.25))
                    Circle().fill(vm.accent).frame(width: 7, height: 7)
                }
            }
        }
    }
}
