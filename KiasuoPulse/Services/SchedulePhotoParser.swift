import Foundation
import ImageIO
import UIKit
import Vision

struct ParsedPhotoLesson: Identifiable, Hashable {
    let id = UUID()
    var subject: String
    var room: String
    var teacher: String
}

enum SchedulePhotoParser {
    private static let abbreviationMap: [(keyword: String, fullName: String)] = [
        ("разговар", "Разговоры о важном"),
        ("разваж", "Разговоры о важном"),
        ("росгор", "Россия — мои горизонты"),
        ("горизонт", "Россия — мои горизонты"),
        ("верстат", "Вероятность и статистика"),
        ("вероятн", "Вероятность и статистика"),
        ("матсш", "Математика в старшей школе"),
        ("секрет", "Секреты математики"),
        ("принф", "Практикум по Информатике"),
        ("практикум", "Практикум по Информатике"),
        ("тррус", "Трудные разделы русского языка"),
        ("трудн", "Трудные разделы русского языка"),
        ("физ-ра", "Физическая культура"),
        ("физра", "Физическая культура"),
        ("физк", "Физическая культура"),
        ("англ", "Иностранный (английский) язык"),
        ("иностр", "Иностранный (английский) язык"),
        ("рус.яз", "Русский язык"),
        ("русяз", "Русский язык"),
        ("русск", "Русский язык"),
        ("литер", "Литература"),
        ("алгеб", "Алгебра и начала математического анализа"),
        ("геомет", "Геометрия"),
        ("геом", "Геометрия"),
        ("геогр", "География"),
        ("физик", "Физика"),
        ("хими", "Химия"),
        ("биолог", "Биология"),
        ("истор", "История"),
        ("общ", "Обществознание"),
        ("инфор", "Информатика"),
        ("инф", "Информатика"),
        ("обзр", "Основы безопасности и защиты Родины"),
        ("обж", "Основы безопасности и защиты Родины"),
        ("конс", "Консультация"),
        ("матем", "Математика"),
        ("занря", "Занимательный русский язык"),
        ("индив", "Индивидуальный проект"),
    ]

    /// Normalize Latin lookalikes into Cyrillic so "11A" matches "11А"
    static func normalizeClassToken(_ raw: String) -> String {
        let map: [Character: Character] = [
            "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н",
            "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т", "X": "Х", "Y": "У"
        ]
        let upper = raw.uppercased().replacingOccurrences(of: " ", with: "")
        return String(upper.map { map[$0] ?? $0 })
    }

    private struct TextBox {
        let text: String
        let box: CGRect   // Vision normalized coords: origin bottom-left (0...1)
        var midX: CGFloat { box.midX }
        var midY: CGFloat { box.midY }
    }

    static func parse(
        image: UIImage,
        targetClass: String,
        knownLessons: [ScheduleLesson]
    ) async -> [ParsedPhotoLesson] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = cgImageOrientation(from: image.imageOrientation)

        let boxes: [TextBox] = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, _ in
                    let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                    let parsed = obs.compactMap { item -> TextBox? in
                        guard let top = item.topCandidates(1).first else { return nil }
                        let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return nil }
                        return TextBox(text: trimmed, box: item.boundingBox)
                    }
                    continuation.resume(returning: parsed)
                }
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["ru-RU", "en-US"]
                request.usesLanguageCorrection = false

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }

        return extractColumnLessons(from: boxes, targetClass: targetClass, knownLessons: knownLessons)
    }

    private static func extractColumnLessons(
        from boxes: [TextBox],
        targetClass: String,
        knownLessons: [ScheduleLesson]
    ) -> [ParsedPhotoLesson] {
        guard !boxes.isEmpty else { return [] }

        let targetNorm = normalizeClassToken(targetClass)

        // 1. Find exact header box matching the student's class (e.g., "11А")
        let classRegex = try? NSRegularExpression(pattern: "^\\d{1,2}[А-ЯЁ]$")
        func isClassHeader(_ s: String) -> Bool {
            let n = normalizeClassToken(s)
            guard let rx = classRegex else { return false }
            let range = NSRange(n.startIndex..<n.endIndex, in: n)
            return rx.firstMatch(in: n, range: range) != nil
        }

        let headerMatch = boxes.first { normalizeClassToken($0.text) == targetNorm }

        var colMinX: CGFloat = 0.0
        var colMaxX: CGFloat = 1.0
        var topY: CGFloat = 1.0
        var bottomY: CGFloat = 0.06
        var headerHeight: CGFloat = 0.02

        if let header = headerMatch {
            topY = header.box.minY
            headerHeight = max(header.box.height, 0.012)

            // Find sibling class headers on the same table header row (e.g. "10Б", "11А", "11Б")
            let rowTolerance = max(headerHeight * 2.5, 0.025)
            let sameRowHeaders = boxes
                .filter { abs($0.midY - header.midY) <= rowTolerance && isClassHeader($0.text) }
                .sorted { $0.midX < $1.midX }

            if let idx = sameRowHeaders.firstIndex(where: { normalizeClassToken($0.text) == targetNorm }) {
                let leftNeighbor = idx > 0 ? sameRowHeaders[idx - 1] : nil
                let rightNeighbor = idx + 1 < sameRowHeaders.count ? sameRowHeaders[idx + 1] : nil

                if let left = leftNeighbor, let right = rightNeighbor {
                    colMinX = (left.midX + header.midX) / 2.0
                    colMaxX = (header.midX + right.midX) / 2.0
                } else if let left = leftNeighbor {
                    let halfW = (header.midX - left.midX) / 2.0
                    colMinX = header.midX - halfW
                    colMaxX = min(1.0, header.midX + halfW)
                } else if let right = rightNeighbor {
                    let halfW = (right.midX - header.midX) / 2.0
                    colMinX = max(0.0, header.midX - halfW)
                    colMaxX = header.midX + halfW
                }
            }

            // If another table header exists below us, stop above it
            let lowerHeader = boxes
                .filter { $0.box.maxY < topY - 0.12 && isClassHeader($0.text) && abs($0.midX - header.midX) < 0.25 }
                .max(by: { $0.midY < $1.midY })
            if let lh = lowerHeader {
                bottomY = lh.box.maxY + 0.01
            }
        }

        // 2. Collect text boxes inside the target column, below header, sorted top -> bottom (descending midY)
        let padX: CGFloat = 0.012
        let colBoxes = boxes
            .filter {
                $0.midX >= (colMinX - padX) &&
                $0.midX <= (colMaxX + padX) &&
                $0.midY < topY &&
                $0.midY > bottomY
            }
            .sorted { a, b in
                if abs(a.midY - b.midY) > 0.008 { return a.midY > b.midY }
                return a.midX < b.midX
            }

        guard !colBoxes.isEmpty else { return [] }

        // 3. Build subject lookup from the student's known KIASUO lessons (preserves exact subject + teacher!)
        var teacherBySubject: [String: String] = [:]
        var canonicalSubjects: [String] = []
        for l in knownLessons {
            if !canonicalSubjects.contains(l.subject) {
                canonicalSubjects.append(l.subject)
            }
            if !l.teacher.isEmpty && teacherBySubject[l.subject] == nil {
                teacherBySubject[l.subject] = l.teacher
            }
        }

        // 4. Cluster vertical lines into lesson cells
        // Each lesson cell starts when a line matches a subject keyword OR vertical gap > cellGap
        let cellGap = max(headerHeight * 2.1, 0.026)
        var rawCells: [[TextBox]] = []

        for tb in colBoxes {
            // Skip stray phone UI / timestamp text like "15:14", "17:37"
            if tb.text.range(of: "^\\d{1,2}:\\d{2}$", options: .regularExpression) != nil {
                continue
            }
            let hasSubj = matchSubject(in: tb.text, canonicalSubjects: canonicalSubjects) != nil
            if var lastCell = rawCells.last, let prevBox = lastCell.last {
                let yGap = prevBox.midY - tb.midY
                let prevHasSubj = lastCell.contains { matchSubject(in: $0.text, canonicalSubjects: canonicalSubjects) != nil }
                if hasSubj && prevHasSubj {
                    // New subject found -> start new lesson cell
                    rawCells.append([tb])
                } else if yGap <= cellGap {
                    lastCell.append(tb)
                    rawCells[rawCells.count - 1] = lastCell
                } else {
                    rawCells.append([tb])
                }
            } else {
                rawCells.append([tb])
            }
        }

        // 5. Convert each cell into ParsedPhotoLesson
        var results: [ParsedPhotoLesson] = []
        for cell in rawCells {
            let combined = cell.map(\.text).joined(separator: " ")
            guard let matchedSubject = matchSubject(in: combined, canonicalSubjects: canonicalSubjects) else {
                continue
            }
            let room = extractRoom(from: combined)
            let teacher = teacherBySubject[matchedSubject] ?? ""
            results.append(ParsedPhotoLesson(subject: matchedSubject, room: room, teacher: teacher))
        }

        return results
    }

    private static func matchSubject(in rawText: String, canonicalSubjects: [String]) -> String? {
        let lower = rawText.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "a", with: "а")
            .replacingOccurrences(of: "e", with: "е")
            .replacingOccurrences(of: "o", with: "о")
            .replacingOccurrences(of: "c", with: "с")
            .replacingOccurrences(of: "p", with: "р")
            .replacingOccurrences(of: "x", with: "х")

        // First match against known abbreviations
        for pair in abbreviationMap {
            if lower.contains(pair.keyword) {
                // Prefer student's exact subject name from KIASUO if one matches the same root
                if let exact = canonicalSubjects.first(where: {
                    let cl = $0.lowercased().replacingOccurrences(of: "ё", with: "е")
                    return cl.contains(pair.keyword) || cl == pair.fullName.lowercased()
                }) {
                    return exact
                }
                // Secondary match by first word of fullName
                let firstWord = pair.fullName.lowercased().split(separator: " ").first.map(String.init) ?? ""
                if !firstWord.isEmpty,
                   let exact = canonicalSubjects.first(where: { $0.lowercased().contains(firstWord) }) {
                    return exact
                }
                return pair.fullName
            }
        }

        // Fallback: check against any of the student's KIASUO subjects (first 5 letters)
        for subj in canonicalSubjects {
            let prefix = String(subj.lowercased().prefix(5))
            if prefix.count >= 4 && lower.contains(prefix) {
                return subj
            }
        }
        return nil
    }

    private static func extractRoom(from text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("спортзал") { return "Спортзал" }
        if lower.contains("цос") { return "ЦОС" }
        if lower.contains("библ") { return "Библ." }
        if lower.contains("акт") { return "Акт.зал" }

        // Look for standalone 1-3 digit room numbers (avoiding subgroup "1"/"2" when larger room number exists)
        let tokens = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let numericTokens = tokens.compactMap { Int($0) }.filter { $0 >= 1 && $0 <= 500 }
        if let preferred = numericTokens.first(where: { $0 >= 3 }) {
            return String(preferred)
        }
        if let single = numericTokens.first {
            return String(single)
        }
        return ""
    }

    private static func cgImageOrientation(from ui: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch ui {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
