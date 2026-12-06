import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.2, *)
struct LessonLiveActivityWidget: Widget {
    private let accentRed = Color(red: 215/255, green: 25/255, blue: 33/255)
    private let accentAmber = Color(red: 251/255, green: 191/255, blue: 36/255)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            // Lock Screen / Notification Banner Live Activity
            let isBreak = context.state.mode == "break"
            let accent = isBreak ? accentAmber : accentRed

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(accent)
                        .frame(width: 8, height: 8)
                    Text("\(context.attributes.className) · \(context.state.lessonNumLabel)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.75))
                    Spacer()
                    Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundColor(accent)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                }

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isBreak ? "Перемена → \(context.state.subject)" : context.state.subject)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        let meta = [context.state.room.isEmpty ? "" : "каб. \(context.state.room)", context.state.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }

                ProgressView(timerInterval: context.state.startDate...context.state.endDate, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accent)
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 8/255, green: 8/255, blue: 12/255))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let isBreak = context.state.mode == "break"
            let accent = isBreak ? accentAmber : accentRed

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(accent)
                            .frame(width: 8, height: 8)
                        Text(context.state.lessonNumLabel)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundColor(accent)
                        .monospacedDigit()
                        .frame(maxWidth: 68, alignment: .trailing)
                        .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isBreak ? "Перемена → \(context.state.subject)" : context.state.subject)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        HStack {
                            if !context.state.room.isEmpty {
                                Text("каб. \(context.state.room)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                            if let next = context.state.nextSubject, !isBreak {
                                Text(context.state.room.isEmpty ? "далее: \(next)" : "· далее: \(next)")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.45))
                                    .lineLimit(1)
                            }
                        }

                        ProgressView(timerInterval: context.state.startDate...context.state.endDate, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(accent)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                    Text(context.state.shortSubject)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            } compactTrailing: {
                Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(accent)
                    .monospacedDigit()
                    .frame(maxWidth: 46, alignment: .trailing)
            } minimal: {
                ZStack {
                    Circle().fill(accent.opacity(0.25))
                    Circle().fill(accent).frame(width: 7, height: 7)
                }
            }
        }
    }
}
