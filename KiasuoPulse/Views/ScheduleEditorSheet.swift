import PhotosUI
import SwiftUI
import UIKit

struct ScheduleEditorSheet: View {
    @ObservedObject var store: KiasuoStore
    let dayKey: Int
    @Environment(\.dismiss) private var dismiss

    @State private var draft: [ParsedPhotoLesson] = []
    @State private var pickedItem: PhotosPickerItem? = nil
    @State private var isScanning = false
    @State private var scanNote = ""
    @State private var customSubject = ""
    @State private var customRoom = ""

    private var targetDate: Date {
        ScheduleEngine.targetDate(forWeekday: dayKey, relativeTo: Date())
    }

    private var dayTitle: String {
        let name = ScheduleEngine.weekdaysFull[max(1, min(6, dayKey))]
        return "\(name), \(ScheduleEngine.formattedDate(from: targetDate))"
    }

    var body: some View {
        NavigationView {
            ZStack {
                PulseTheme.bg.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        // Photo OCR Recognition Card
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("РАСПОЗНАТЬ С ФОТО ИЗ ЧАТА", systemImage: "camera.viewfinder")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .tracking(1.2)
                                    .foregroundColor(.white.opacity(0.8))
                                Spacer()
                                Text(store.displayClass)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(PulseTheme.redBright)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(PulseTheme.red.opacity(0.2)))
                            }

                            Text("Выбери фото расписания от классного руководителя — iPhone сам найдёт столбец \(store.displayClass) и расставит уроки и кабинеты.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.58))

                            PhotosPicker(selection: $pickedItem, matching: .images) {
                                HStack(spacing: 8) {
                                    if isScanning {
                                        ProgressView()
                                            .tint(PulseTheme.bg)
                                    } else {
                                        Image(systemName: "photo.on.rectangle.angled")
                                            .font(.system(size: 13, weight: .bold))
                                    }
                                    Text(isScanning ? "РАСПОЗНАЮ ТАБЛИЦУ..." : "ВЫБРАТЬ ФОТО РАСПИСАНИЯ")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .liquidGlassBright(cornerRadius: 15)
                            }
                            .disabled(isScanning)

                            if !scanNote.isEmpty {
                                Text(scanNote)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(PulseTheme.emerald)
                            }
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 22)

                        // Editable Lessons List
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(":: ПОРЯДОК УРОКОВ (\(draft.count))")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .tracking(1.4)
                                    .foregroundColor(.white.opacity(0.55))
                                Spacer()
                                Text("ТОЛЬКО НА \(ScheduleEngine.formattedDate(from: targetDate).uppercased())")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundColor(PulseTheme.amber)
                            }
                            .padding(.horizontal, 4)

                            if draft.isEmpty {
                                Text("Список пуст — выбери фото выше или добавь уроки кнопками ниже.")
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.45))
                                    .frame(maxWidth: .infinity)
                                    .padding(16)
                                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.04)))
                            } else {
                                let short30 = draft.first.map { BellPreset.isShort30FirstLesson($0.subject) } ?? false
                                VStack(spacing: 8) {
                                    ForEach(Array(draft.enumerated()), id: \.element.id) { idx, item in
                                        let (startT, endT) = store.bellPreset.slot(for: idx + 1, firstLessonShort30: short30)
                                        HStack(spacing: 8) {
                                            VStack(spacing: 2) {
                                                Text("\(idx + 1)")
                                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                    .foregroundColor(.white)
                                                Text(startT)
                                                    .font(.system(size: 9, design: .monospaced))
                                                    .foregroundColor(.white.opacity(0.45))
                                            }
                                            .frame(width: 34)

                                            VStack(alignment: .leading, spacing: 4) {
                                                TextField("Предмет", text: bindingSubject(at: idx))
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundColor(.white)
                                                HStack(spacing: 6) {
                                                    TextField("Каб.", text: bindingRoom(at: idx))
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.75))
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .frame(width: 78)
                                                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))
                                                    Text("\(startT)–\(endT)")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.4))
                                                }
                                            }

                                            Spacer(minLength: 4)

                                            HStack(spacing: 4) {
                                                Button {
                                                    moveLesson(from: idx, by: -1)
                                                } label: {
                                                    Image(systemName: "chevron.up")
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundColor(idx == 0 ? .white.opacity(0.18) : .white.opacity(0.8))
                                                        .frame(width: 28, height: 28)
                                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                                                }
                                                .disabled(idx == 0)

                                                Button {
                                                    moveLesson(from: idx, by: 1)
                                                } label: {
                                                    Image(systemName: "chevron.down")
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundColor(idx >= draft.count - 1 ? .white.opacity(0.18) : .white.opacity(0.8))
                                                        .frame(width: 28, height: 28)
                                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                                                }
                                                .disabled(idx >= draft.count - 1)

                                                Button {
                                                    draft.remove(at: idx)
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundColor(PulseTheme.redBright)
                                                        .frame(width: 28, height: 28)
                                                        .background(RoundedRectangle(cornerRadius: 8).fill(PulseTheme.red.opacity(0.15)))
                                                }
                                            }
                                        }
                                        .padding(10)
                                        .background(RoundedRectangle(cornerRadius: 15).fill(Color.white.opacity(0.05)))
                                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.09)))
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .liquidGlass(cornerRadius: 22)

                        // Quick Add Lesson Card
                        VStack(alignment: .leading, spacing: 10) {
                            Text(":: ДОБАВИТЬ УРОК / ЗАМЕНУ")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.white.opacity(0.55))

                            if !store.allKnownSubjectNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(store.allKnownSubjectNames, id: \.self) { subj in
                                            Button {
                                                let teacher = store.allKnownLessons.first(where: { $0.subject == subj })?.teacher ?? ""
                                                draft.append(ParsedPhotoLesson(subject: subj, room: "", teacher: teacher))
                                            } label: {
                                                Text("+ \(ScheduleEngine.shortenSubject(subj))")
                                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                    .foregroundColor(.white.opacity(0.88))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(Capsule().fill(Color.white.opacity(0.09)))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                TextField("Другой предмет / Консультация", text: $customSubject)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                TextField("Каб.", text: $customRoom)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 9)
                                    .frame(width: 64)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))

                                Button {
                                    let s = customSubject.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !s.isEmpty else { return }
                                    draft.append(ParsedPhotoLesson(subject: s, room: customRoom.trimmingCharacters(in: .whitespacesAndNewlines), teacher: ""))
                                    customSubject = ""
                                    customRoom = ""
                                } label: {
                                    Text("+")
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .foregroundColor(PulseTheme.bg)
                                        .frame(width: 36, height: 36)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                                }
                            }
                        }
                        .padding(14)
                        .liquidGlass(cornerRadius: 22)

                        if store.hasOverride(forWeekday: dayKey) {
                            Button {
                                store.clearDayOverride(forWeekday: dayKey)
                                dismiss()
                            } label: {
                                Text("СБРОСИТЬ И ВЕРНУТЬ ИЗ КИАСУО")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(PulseTheme.redBright)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 16).fill(PulseTheme.red.opacity(0.14)))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(PulseTheme.red.opacity(0.35)))
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(dayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundColor(.white.opacity(0.75))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Сохранить") {
                        let cleaned = draft.filter { !$0.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        store.saveDayOverride(forWeekday: dayKey, items: cleaned)
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            let existing = store.effectiveDays()[dayKey]?.lessons ?? []
            draft = existing.map {
                ParsedPhotoLesson(subject: $0.subject, room: $0.room, teacher: $0.teacher)
            }
        }
        .onChange(of: pickedItem) { newItem in
            guard let newItem else { return }
            isScanning = true
            scanNote = ""
            Task {
                defer {
                    isScanning = false
                    pickedItem = nil
                }
                guard let data = try? await newItem.loadTransferable(type: Data.self),
                      let uiImage = UIImage(data: data) else {
                    scanNote = "Не удалось загрузить фото"
                    return
                }
                let parsed = await SchedulePhotoParser.parse(
                    image: uiImage,
                    targetClass: store.schoolClass,
                    knownLessons: store.allKnownLessons
                )
                if parsed.isEmpty {
                    scanNote = "Столбец \(store.displayClass) не найден — попробуй обрезать фото ближе к таблице"
                } else {
                    draft = parsed
                    scanNote = "Найдено уроков для \(store.displayClass): \(parsed.count). Проверь и нажми «Сохранить»."
                }
            }
        }
    }

    private func bindingSubject(at index: Int) -> Binding<String> {
        Binding(
            get: { index < draft.count ? draft[index].subject : "" },
            set: { if index < draft.count { draft[index].subject = $0 } }
        )
    }

    private func bindingRoom(at index: Int) -> Binding<String> {
        Binding(
            get: { index < draft.count ? draft[index].room : "" },
            set: { if index < draft.count { draft[index].room = $0 } }
        )
    }

    private func moveLesson(from index: Int, by delta: Int) {
        let target = index + delta
        guard draft.indices.contains(index), draft.indices.contains(target) else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            draft.swapAt(index, target)
        }
    }
}
