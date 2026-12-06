import SwiftUI

private enum FinalsTab: String, CaseIterable {
    case class10 = "10 КЛАСС"
    case class11 = "ТЕКУЩИЙ"
    case attestat = "АТТЕСТАТ"
}

private struct AttestatRow: Identifiable {
    let subject: String
    let p1_10: String?
    let p2_10: String?
    let y10: String?
    let p1_11: String?
    let p2_11: String?
    let y11: String?
    let exactMean: Double?
    let projected: Int
    var id: String { subject }
}

struct GradesView: View {
    @ObservedObject var store: KiasuoStore
    let now: Date
    @State private var selectedMark: GradeItem? = nil

    private let columns = [
        GridItem(.adaptive(minimum: 42, maximum: 48), spacing: 8)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(":: ОБЩИЙ СРЕДНИЙ БАЛЛ")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .tracking(1.6)
                            .foregroundColor(.white.opacity(0.5))
                        DotMatrixView(
                            value: store.overallAverage.map { String(format: "%.2f", $0) } ?? "0.00",
                            dotSize: 4,
                            gap: 2.2
                        )
                    }
                    Spacer()
                    Button {
                        if store.bearerToken.isEmpty || store.authExpired {
                            store.loginSheetMode = .auth
                            store.showLoginSheet = true
                        } else {
                            Task { await store.syncAll(notifyNew: true) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .bold))
                            Text(store.isSyncing ? "..." : "ОБНОВИТЬ")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlassBright(cornerRadius: 16)
                    }
                }
                .padding(18)
                .liquidGlass(cornerRadius: 28)

                if store.studyPeriods.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.studyPeriods) { p in
                                let active = store.periodId == p.id
                                Button {
                                    store.selectPeriod(p.id)
                                } label: {
                                    Text(p.text.uppercased())
                                        .font(.system(size: 10, weight: active ? .bold : .medium, design: .monospaced))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .modifier(FinalPillStyle(selected: active))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if let mark = selectedMark {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(mark.subject) · \(mark.value)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                            Text("\(mark.shortDate)\(mark.comment.isEmpty ? "" : " · \(mark.comment)")")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                        Button {
                            selectedMark = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 16)
                }

                if store.subjects.isEmpty {
                    VStack(spacing: 12) {
                        Text("Оценок пока нет")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                        Text("Войди через Госуслуги, чтобы подтянуть все оценки за полугодие с датами и средними баллами.")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.55))
                            .multilineTextAlignment(.center)
                        Button {
                            store.loginSheetMode = .auth
                            store.showLoginSheet = true
                        } label: {
                            Text("ВОЙТИ В КИАСУО")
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
                    VStack(spacing: 12) {
                        ForEach(store.subjects) { subj in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .center, spacing: 8) {
                                    Text(subj.subject)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(2)

                                    Spacer()

                                    if subj.absences > 0 {
                                        Text("Н \(subj.absences)")
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.65))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12)))
                                    }

                                    Text(subj.average.map { String(format: "%.2f", $0) } ?? "—")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundColor(PulseTheme.avgColor(subj.average))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(PulseTheme.avgColor(subj.average).opacity(0.16)))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(PulseTheme.avgColor(subj.average).opacity(0.35)))
                                }

                                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                                    ForEach(subj.marks) { m in
                                        let fresh = m.isFresh(relativeTo: now)
                                        Button {
                                            selectedMark = m
                                        } label: {
                                            VStack(spacing: 4) {
                                                ZStack(alignment: .topTrailing) {
                                                    Text(m.value)
                                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                                        .foregroundColor(PulseTheme.markForeground(m.value))
                                                        .frame(width: 38, height: 38)
                                                        .background(
                                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                                .fill(PulseTheme.markBackground(m.value))
                                                        )
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                                .strokeBorder(
                                                                    m.isNew
                                                                        ? PulseTheme.red
                                                                        : (fresh ? Color.white.opacity(0.55) : PulseTheme.markBorder(m.value)),
                                                                    lineWidth: m.isNew ? 2 : 1
                                                                )
                                                        )
                                                        .shadow(
                                                            color: m.isNew
                                                                ? PulseTheme.red.opacity(0.65)
                                                                : (fresh ? Color.white.opacity(0.25) : .clear),
                                                            radius: m.isNew ? 8 : 5
                                                        )

                                                    if m.isNew || fresh {
                                                        Circle()
                                                            .fill(m.isNew ? PulseTheme.red : Color.white)
                                                            .frame(width: 7, height: 7)
                                                            .offset(x: 2, y: -2)
                                                    }
                                                }

                                                Text(m.shortDate)
                                                    .font(.system(size: 9, weight: fresh ? .semibold : .regular, design: .monospaced))
                                                    .foregroundColor(fresh ? .white.opacity(0.85) : .white.opacity(0.40))
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(16)
                            .liquidGlass(cornerRadius: 20)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 108)
        }
        .onAppear {
            if store.grades.contains(where: { $0.isNew }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                    store.markAllGradesRead()
                }
            }
        }
    }
}

struct FinalsView: View {
    @ObservedObject var store: KiasuoStore
    @State private var finalsTab: FinalsTab = .class11

    var body: some View {
        let cls10 = store.finalClasses["10"]
        let cls11 = store.finalClasses["11"]
        let live11BySubj = Dictionary(uniqueKeysWithValues: store.subjects.compactMap { s in
            s.average.map { (s.subject, $0) }
        })
        let map10 = Dictionary(uniqueKeysWithValues: (cls10?.lessons ?? []).map { ($0.subject, $0.marks) })
        let map11 = Dictionary(uniqueKeysWithValues: (cls11?.lessons ?? []).map { ($0.subject, $0.marks) })
        let all11Subjects = Array(Set((cls11?.lessons.map(\.subject) ?? []) + store.subjects.map(\.subject))).sorted()
        let attestatRows = buildAttestatRows(map10: map10, map11: map11, live11BySubj: live11BySubj, all11Subjects: all11Subjects)
        let attestatAvg: Double? = attestatRows.isEmpty ? nil : (Double(attestatRows.reduce(0) { $0 + $1.projected }) / Double(attestatRows.count))

        let heroVal: Double? = {
            switch finalsTab {
            case .class10: return cls10?.annualAverage
            case .class11: return cls11?.annualAverage ?? store.overallAverage
            case .attestat: return attestatAvg
            }
        }()
        let heroTitle: String = {
            switch finalsTab {
            case .class10: return ":: СРЕДНИЙ ЗА 10 КЛАСС"
            case .class11: return ":: ИТОГОВЫЕ \(store.displayClass)"
            case .attestat: return ":: ПРОГНОЗ АТТЕСТАТА"
            }
        }()

        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(FinalsTab.allCases, id: \.self) { t in
                        let active = finalsTab == t
                        Button {
                            finalsTab = t
                        } label: {
                            Text(t.rawValue)
                                .font(.system(size: 11, weight: active ? .bold : .medium, design: .monospaced))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .modifier(FinalPillStyle(selected: active))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(heroTitle)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .tracking(1.4)
                            .foregroundColor(.white.opacity(0.5))
                        DotMatrixView(value: heroVal.map { String(format: "%.2f", $0) } ?? "0.00", dotSize: 4, gap: 2.2)
                    }
                    Spacer()
                    if finalsTab == .attestat {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("5: \(attestatRows.filter { $0.projected == 5 }.count)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(PulseTheme.emerald)
                            Text("4: \(attestatRows.filter { $0.projected == 4 }.count)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(PulseTheme.sky)
                            let c3 = attestatRows.filter { $0.projected <= 3 }.count
                            if c3 > 0 {
                                Text("3: \(c3)")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(PulseTheme.amber)
                            }
                        }
                    }
                }
                .padding(18)
                .liquidGlass(cornerRadius: 28)

                if finalsTab == .class10 {
                    let rows10 = (cls10?.lessons ?? []).filter { !$0.marks.isEmpty }
                    if rows10.isEmpty {
                        VStack(spacing: 12) {
                            Text("Итоговые за 10 класс ещё не загружены")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                            Text("Нажми кнопку ниже, открой вкладку «5» (Итоговые) и кликни по своему 10 классу — оценки подтянутся сами.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.55))
                                .multilineTextAlignment(.center)
                            Button {
                                store.loginSheetMode = .captureFinals
                                store.showLoginSheet = true
                            } label: {
                                Text("ЗАГРУЗИТЬ ИЗ КИАСУО")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .liquidGlassBright(cornerRadius: 14)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .liquidGlass(cornerRadius: 20)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(rows10) { row in
                                HStack(spacing: 10) {
                                    Text(row.subject)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                    Spacer()
                                    HStack(spacing: 6) {
                                        finalCell(val: row.marks["7"], label: "1п", emphasize: false)
                                        finalCell(val: row.marks["8"], label: "2п", emphasize: false)
                                        finalCell(val: row.marks["4"], label: "год", emphasize: true)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .liquidGlass(cornerRadius: 18)
                            }
                        }
                    }
                } else if finalsTab == .class11 {
                    VStack(spacing: 8) {
                        ForEach(all11Subjects, id: \.self) { subj in
                            let official = map11[subj] ?? [:]
                            let liveAvg = live11BySubj[subj]
                            let liveRound = liveAvg.map { Int(floor($0 + 0.5)) }
                            if !official.isEmpty || liveRound != nil {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(subj)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(.white)
                                            .lineLimit(2)
                                        if let avg = liveAvg {
                                            Text(String(format: "тек. ср. 1п: %.2f", avg))
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.45))
                                        }
                                    }
                                    Spacer()
                                    HStack(spacing: 5) {
                                        let p1 = official["7"] ?? liveRound.map { "~\($0)" }
                                        let isForecast = official["7"] == nil && liveRound != nil
                                        finalCell(val: p1, label: "1п", emphasize: false, forecastVal: isForecast ? liveRound.map(String.init) : nil)
                                        finalCell(val: official["8"], label: "2п", emphasize: false)
                                        finalCell(val: official["4"], label: "год", emphasize: false)
                                        finalCell(val: official["6"], label: "итог", emphasize: true)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .liquidGlass(cornerRadius: 18)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(attestatRows) { r in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.subject)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                    let s10 = [r.p1_10, r.p2_10, r.y10].compactMap { $0 }.joined(separator: "·")
                                    let s11 = [r.p1_11, r.p2_11, r.y11].compactMap { $0 }.joined(separator: "·")
                                    let meanStr = r.exactMean.map { String(format: " (%.2f)", $0) } ?? ""
                                    Text("10кл: \(s10.isEmpty ? "—" : s10) · 11кл: \(s11.isEmpty ? "—" : s11)\(meanStr)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.45))
                                        .lineLimit(1)
                                }
                                Spacer()
                                let pStr = String(r.projected)
                                Text(pStr)
                                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                                    .foregroundColor(PulseTheme.markForeground(pStr))
                                    .frame(width: 40, height: 40)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(PulseTheme.markBackground(pStr)))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(PulseTheme.markBorder(pStr)))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .liquidGlass(cornerRadius: 18)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 108)
        }
    }

    private func finalCell(val: String?, label: String, emphasize: Bool, forecastVal: String? = nil) -> some View {
        let colorKey = forecastVal ?? val ?? ""
        return VStack(spacing: 3) {
            Text(val ?? "—")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(val == nil ? .white.opacity(0.25) : PulseTheme.markForeground(colorKey))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(val == nil ? Color.white.opacity(0.03) : PulseTheme.markBackground(colorKey))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            emphasize && val != nil ? Color.white.opacity(0.45) : (val == nil ? Color.white.opacity(0.10) : PulseTheme.markBorder(colorKey)),
                            lineWidth: 1
                        )
                )
                .opacity(forecastVal != nil ? 0.8 : 1.0)
            Text(label)
                .font(.system(size: 9, design: .monospaced))
                .foregroundColor(.white.opacity(0.40))
        }
    }

    private func buildAttestatRows(
        map10: [String: [String: String]],
        map11: [String: [String: String]],
        live11BySubj: [String: Double],
        all11Subjects: [String]
    ) -> [AttestatRow] {
        let allSubjs = Array(Set(Array(map10.keys) + all11Subjects)).sorted()
        return allSubjs.compactMap { subj in
            let m10 = map10[subj] ?? [:]
            let m11 = map11[subj] ?? [:]
            let liveRound = live11BySubj[subj].map { Int(floor($0 + 0.5)) }

            var nums: [Double] = []
            for key in ["7", "8", "4"] {
                if let s = m10[key], let v = Double(s), (1...5).contains(v) { nums.append(v) }
            }
            let hasOfficial11 = ["7", "8", "4", "6"].contains { k in
                if let s = m11[k], let v = Double(s), v >= 1 { return true }
                return false
            }
            if hasOfficial11 {
                for key in ["7", "8", "4"] {
                    if let s = m11[key], let v = Double(s), (1...5).contains(v) { nums.append(v) }
                }
            } else if let lr = liveRound {
                nums.append(Double(lr))
            }

            let officialFinal = m11["6"].flatMap { Int($0) }
            let exactMean: Double? = nums.isEmpty ? nil : (nums.reduce(0, +) / Double(nums.count))
            guard let projected = officialFinal ?? exactMean.map({ Int(floor($0 + 0.5)) }) else {
                return nil
            }
            return AttestatRow(
                subject: subj,
                p1_10: m10["7"],
                p2_10: m10["8"],
                y10: m10["4"] ?? m10["6"],
                p1_11: m11["7"] ?? liveRound.map { "~\($0)" },
                p2_11: m11["8"],
                y11: m11["4"],
                exactMean: exactMean,
                projected: projected
            )
        }
    }
}

private struct FinalPillStyle: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        if selected {
            content.liquidGlassBright(cornerRadius: 14)
        } else {
            content
                .foregroundColor(.white.opacity(0.7))
                .liquidGlass(cornerRadius: 14)
        }
    }
}
