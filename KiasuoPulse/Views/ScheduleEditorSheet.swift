import PhotosUI
import SwiftUI
import UIKit

struct ScheduleEditorSheet: View {
    @ObservedObject var store: KiasuoStore
    let dayKey: Int
    @Environment(\.dismiss) private var dismiss

    @State private var draft: [ParsedPhotoLesson] = []
    @State private var pickedItem: PhotosPickerItem? = nil
    @State private var scannedImage: UIImage? = nil
    @State private var detectedClasses: [String] = []
    @State private var selectedScanClass: String = ""
    @State private var detectedPhotoWeekday: Int? = nil
    @State private var isScanning = false
    @State private var scanNote = ""
    @State private var scanIsError = false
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
                                Text(selectedScanClass.isEmpty ? store.displayClass : selectedScanClass)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(PulseTheme.redBright)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(PulseTheme.red.opacity(0.2)))
                            }

                            Text("Выбери фото расписания от классного руководителя — iPhone нарежет сетку таблицы по строкам, найдёт столбец \(store.displayClass) и расставит уроки и кабинеты.")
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
                                    Text(isScanning ? "НАРЕЗАЮ СЕТКУ И ЧИТАЮ..." : "ВЫБРАТЬ ФОТО РАСПИСАНИЯ")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .liquidGlassBright(cornerRadius: 15)
                            }
                            .disabled(isScanning)

                            // Detected class columns selector (instant 1-tap switch if multiple classes on photo)
                            if !detectedClasses.isEmpty, let img = scannedImage {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("НАЙДЕННЫЕ СТОЛБЦЫ НА ФОТО:")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.45))

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(detectedClasses, id: \.self) { cls in
                                                let active = cls == selectedScanClass
                                                Button {
                                                    runScan(image: img, targetClass: cls)
                                                } label: {
                                                    Text(cls)
                                                        .font(.system(size: 11, weight: active ? .bold : .medium, design: .monospaced))
                                                        .foregroundColor(active ? PulseTheme.bg : .white.opacity(0.85))
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Capsule().fill(active ? Color.white : Color.white.opacity(0.10)))
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(isScanning)
                                            }
                                        }
                                    }
                                }
                            }

                            if let photoWd = detectedPhotoWeekday, photoWd != dayKey, (1...6).contains(photoWd) {
                                Text("Внимание: на фото написано «\(ScheduleEngine.weekdaysFull[photoWd])», а открыт «\(ScheduleEngine.weekdaysFull[dayKey])».")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(PulseTheme.amber)
                            }

                            if !scanNote.isEmpty {
                                Text(scanNote)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(scanIsError ? PulseTheme.amber : PulseTheme.emerald)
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
                                let short30 = draft.first.map { ($0.lessonNum ?? 1) == 1 && BellPreset.isShort30FirstLesson($0.subject) } ?? false
                                VStack(spacing: 8) {
                                    ForEach(Array(draft.enumerated()), id: \.element.id) { idx, item in
                                        let slotNum = item.lessonNum ?? (idx + 1)
                                        let (startT, endT) = store.bellPreset.slot(for: slotNum, firstLessonShort30: short30)
                                        HStack(spacing: 8) {
                                            VStack(spacing: 2) {
                                                Text("\(slotNum)")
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
                                                        .frame(width: 84)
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
                                                    renumberSequentialIfNeeded()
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
                                                let nextSlot = (draft.last?.lessonNum ?? draft.count) + 1
                                                draft.append(ParsedPhotoLesson(lessonNum: nextSlot, subject: subj, room: "", teacher: teacher))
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
                                    let nextSlot = (draft.last?.lessonNum ?? draft.count) + 1
                                    draft.append(ParsedPhotoLesson(
                                        lessonNum: nextSlot,
                                        subject: s,
                                        room: customRoom.trimmingCharacters(in: .whitespacesAndNewlines),
                                        teacher: ""
                                    ))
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
                ParsedPhotoLesson(lessonNum: $0.num, subject: $0.subject, room: $0.room, teacher: $0.teacher)
            }
        }
        .onChange(of: pickedItem) { _, newItem in
            guard let newItem else { return }
            isScanning = true
            scanNote = ""
            scanIsError = false
            Task {
                defer { pickedItem = nil }
                guard let data = try? await newItem.loadTransferable(type: Data.self),
                      let uiImage = UIImage(data: data) else {
                    isScanning = false
                    scanIsError = true
                    scanNote = "Не удалось загрузить фото"
                    return
                }
                scannedImage = uiImage
                await performScan(image: uiImage, targetClass: store.schoolClass)
            }
        }
    }

    private func runScan(image: UIImage, targetClass: String) {
        isScanning = true
        scanNote = ""
        scanIsError = false
        Task {
            await performScan(image: image, targetClass: targetClass)
        }
    }

    @MainActor
    private func performScan(image: UIImage, targetClass: String) async {
        defer { isScanning = false }
        let result = await SchedulePhotoParser.parse(
            image: image,
            targetClass: targetClass,
            knownLessons: store.allKnownLessons
        )
        detectedClasses = result.detectedClasses
        detectedPhotoWeekday = result.detectedWeekday
        selectedScanClass = result.matchedClass ?? SchedulePhotoParser.normalizeClassToken(targetClass)

        if result.lessons.isEmpty {
            scanIsError = true
            if !result.detectedClasses.isEmpty {
                scanNote = "Столбец \(targetClass.isEmpty ? store.displayClass : targetClass) не найден. Выбери свой класс выше (\(result.detectedClasses.joined(separator: ", ")))."
            } else {
                scanNote = "Таблица не распознана — попробуй более чёткое фото или обрежь ближе к столбцу класса."
            }
        } else {
            draft = result.lessons
            scanIsError = false
            let clsLabel = result.matchedClass ?? store.displayClass
            let gridHint = result.usedGridSlicing ? " · сетка \(result.gridRowCount) стр." : ""
            scanNote = "Столбец \(clsLabel)\(gridHint): найдено \(result.lessons.count) ур. Проверь и нажми «Сохранить»."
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
            let slotA = draft[index].lessonNum ?? (index + 1)
            let slotB = draft[target].lessonNum ?? (target + 1)
            draft.swapAt(index, target)
            draft[index].lessonNum = slotA
            draft[target].lessonNum = slotB
        }
    }

    private func renumberSequentialIfNeeded() {
        for idx in draft.indices {
            draft[idx].lessonNum = idx + 1
        }
    }
}
