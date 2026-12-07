import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UIKit
import Vision

struct ParsedPhotoLesson: Identifiable, Hashable {
    let id = UUID()
    var lessonNum: Int? = nil
    var subject: String
    var room: String
    var teacher: String
}

struct SchedulePhotoParseResult {
    let lessons: [ParsedPhotoLesson]
    let matchedClass: String?
    let detectedClasses: [String]
    let detectedWeekday: Int?       // 1 = ПН ... 6 = СБ
    let usedGridSlicing: Bool
    let gridRowCount: Int
}

enum SchedulePhotoParser {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private static let abbreviationMap: [(keyword: String, fullName: String)] = [
        ("разговар", "Разговоры о важном"),
        ("разваж", "Разговоры о важном"),
        ("разв.", "Разговоры о важном"),
        ("росгор", "Россия — мои горизонты"),
        ("осгор", "Россия — мои горизонты"),
        ("горизонт", "Россия — мои горизонты"),
        ("верстат", "Вероятность и статистика"),
        ("вер.стат", "Вероятность и статистика"),
        ("вероятн", "Вероятность и статистика"),
        ("матсш", "Математика в старшей школе"),
        ("мат.сш", "Математика в старшей школе"),
        ("секрет", "Секреты математики"),
        ("принф", "Практикум по Информатике"),
        ("практикум", "Практикум по Информатике"),
        ("тррус", "Трудные разделы русского языка"),
        ("трудн", "Трудные разделы русского языка"),
        ("занря", "Занимательный русский язык"),
        ("заним", "Занимательный русский язык"),
        ("физ-ра", "Физическая культура"),
        ("физра", "Физическая культура"),
        ("физ.ра", "Физическая культура"),
        ("физк", "Физическая культура"),
        ("англ", "Иностранный (английский) язык"),
        ("иностр", "Иностранный (английский) язык"),
        ("ин.яз", "Иностранный (английский) язык"),
        ("рус.яз", "Русский язык"),
        ("русяз", "Русский язык"),
        ("русск", "Русский язык"),
        ("литер", "Литература"),
        ("лит-ра", "Литература"),
        ("литра", "Литература"),
        ("алгеб", "Алгебра и начала математического анализа"),
        ("геомет", "Геометрия"),
        ("геом", "Геометрия"),
        ("геогр", "География"),
        ("физик", "Физика"),
        ("хими", "Химия"),
        ("биолог", "Биология"),
        ("биол", "Биология"),
        ("истор", "История"),
        ("общ", "Обществознание"),
        ("инфор", "Информатика"),
        ("инф.", "Информатика"),
        ("инф", "Информатика"),
        ("обзр", "Основы безопасности и защиты Родины"),
        ("обж", "Основы безопасности и защиты Родины"),
        ("безопасн", "Основы безопасности и защиты Родины"),
        ("конс", "Консультация"),
        ("матем", "Математика"),
        ("индив", "Индивидуальный проект"),
        ("проект", "Индивидуальный проект"),
        ("эконом", "Экономика"),
        ("право", "Право"),
        ("астрон", "Астрономия"),
        ("технол", "Технология"),
        ("изо", "ИЗО"),
        ("музык", "Музыка"),
    ]

    /// Extracts canonical class token like `"11А"`, `"11Б"`, `"10Б"` from arbitrary formats
    /// such as `"11 «А»"`, `"11-А"`, `"11А класс"`, `"11A"`, `"11 Б"`.
    static func normalizeClassToken(_ raw: String) -> String {
        let latinToCyr: [Character: Character] = [
            "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н",
            "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т", "X": "Х", "Y": "У"
        ]
        let upper = raw.uppercased()
        let mapped = String(upper.map { latinToCyr[$0] ?? $0 })
        // Match leading/embedded grade number (1..11) + single Cyrillic class letter (ignoring quotes/spaces/dashes)
        if let rx = try? NSRegularExpression(pattern: "(?:^|[^0-9])([1-9]|1[01])\\s*[«\"'\\-–—\\.]*\\s*([А-ЯЁ])(?=$|[^А-ЯЁ0-9])"),
           let m = rx.firstMatch(in: mapped, range: NSRange(mapped.startIndex..<mapped.endIndex, in: mapped)),
           let r1 = Range(m.range(at: 1), in: mapped),
           let r2 = Range(m.range(at: 2), in: mapped) {
            return String(mapped[r1]) + String(mapped[r2])
        }
        return mapped.replacingOccurrences(of: " ", with: "")
    }

    private struct TextBox {
        let text: String
        let box: CGRect   // Vision normalized coords: origin bottom-left (0...1)
        var midX: CGFloat { box.midX }
        var midY: CGFloat { box.midY }
    }

    private struct ClassHeader {
        let canonical: String
        let box: CGRect   // Vision normalized coords: origin bottom-left
        var midX: CGFloat { box.midX }
        var midY: CGFloat { box.midY }
    }

    private struct GrayBuffer {
        let width: Int
        let height: Int
        let pixels: [UInt8]  // row-major, top-left origin (y=0 is TOP of image)

        @inline(__always)
        func lum(x: Int, y: Int) -> Double {
            let cx = max(0, min(width - 1, x))
            let cy = max(0, min(height - 1, y))
            return Double(pixels[cy * width + cx])
        }
    }

    // MARK: - Public Entry Point

    static func parse(
        image: UIImage,
        targetClass: String,
        knownLessons: [ScheduleLesson]
    ) async -> SchedulePhotoParseResult {
        guard let upright = renderUprightCGImage(from: image, maxDimension: 2200) else {
            return SchedulePhotoParseResult(
                lessons: [], matchedClass: nil, detectedClasses: [],
                detectedWeekday: nil, usedGridSlicing: false, gridRowCount: 0
            )
        }

        // PASS 1: Word-level Vision OCR on full upright image to locate all class headers & weekday
        let wordBoxes = await recognizeWordBoxes(in: upright, languages: ["ru-RU", "en-US"])
        let detectedWeekday = detectWeekday(from: wordBoxes)
        let allHeaders = detectClassHeaders(from: wordBoxes)
        let detectedClassNames = Array(NSOrderedSet(array: allHeaders.map(\.canonical))) as? [String] ?? []

        let targetNorm = normalizeClassToken(targetClass)
        let chosenHeader: ClassHeader? = {
            if !targetNorm.isEmpty {
                if let exact = allHeaders.first(where: { $0.canonical == targetNorm }) {
                    return exact
                }
                // Try matching grade digits if user only has e.g. "11"
                if let byDigits = allHeaders.first(where: { $0.canonical.hasPrefix(targetNorm) }) {
                    return byDigits
                }
            }
            return nil
        }()

        // Build known subject/teacher lookup from KIASUO
        var teacherBySubject: [String: String] = [:]
        var canonicalSubjects: [String] = []
        var subjectsByTeacherSurname: [String: Set<String>] = [:]
        for l in knownLessons {
            if !canonicalSubjects.contains(l.subject) {
                canonicalSubjects.append(l.subject)
            }
            if !l.teacher.isEmpty {
                if teacherBySubject[l.subject] == nil {
                    teacherBySubject[l.subject] = l.teacher
                }
                if let surname = extractSurnameKey(from: l.teacher), surname.count >= 5 {
                    subjectsByTeacherSurname[surname, default: []].insert(l.subject)
                }
            }
        }
        let uniqueTeacherToSubject: [String: String] = subjectsByTeacherSurname.compactMapValues { set in
            set.count == 1 ? set.first : nil
        }

        // If no class header matched:
        // - If OTHER class headers exist on the table, do NOT dump wrong columns; return detectedClasses so user can pick in 1 tap!
        // - If NO class headers exist at all (single-column crop or WhatsApp text message), parse as single column!
        if chosenHeader == nil {
            if !detectedClassNames.isEmpty && !targetNorm.isEmpty {
                return SchedulePhotoParseResult(
                    lessons: [],
                    matchedClass: nil,
                    detectedClasses: detectedClassNames,
                    detectedWeekday: detectedWeekday,
                    usedGridSlicing: false,
                    gridRowCount: 0
                )
            }
            let singleCol = parseFallbackBoxes(
                boxes: wordBoxes,
                colMinX: 0.0,
                colMaxX: 1.0,
                topY: 1.0,
                bottomY: 0.04,
                headerHeight: 0.02,
                canonicalSubjects: canonicalSubjects,
                teacherBySubject: teacherBySubject,
                uniqueTeacherToSubject: uniqueTeacherToSubject
            )
            return SchedulePhotoParseResult(
                lessons: singleCol,
                matchedClass: nil,
                detectedClasses: detectedClassNames,
                detectedWeekday: detectedWeekday,
                usedGridSlicing: false,
                gridRowCount: 0
            )
        }

        let header = chosenHeader!

        // Sibling headers on the same table header row (e.g. 10Б | 11А | 11Б)
        let rowTolerance = max(header.box.height * 2.8, 0.028)
        let sameRowHeaders = allHeaders
            .filter { abs($0.midY - header.midY) <= rowTolerance }
            .sorted { $0.midX < $1.midX }

        // Estimate fallback horizontal bounds from header midpoints
        var estMinX: CGFloat = max(0.0, header.midX - 0.14)
        var estMaxX: CGFloat = min(1.0, header.midX + 0.14)
        if let idx = sameRowHeaders.firstIndex(where: { $0.canonical == header.canonical }) {
            let leftNeighbor = idx > 0 ? sameRowHeaders[idx - 1] : nil
            let rightNeighbor = idx + 1 < sameRowHeaders.count ? sameRowHeaders[idx + 1] : nil
            if let l = leftNeighbor, let r = rightNeighbor {
                estMinX = (l.midX + header.midX) / 2.0
                estMaxX = (header.midX + r.midX) / 2.0
            } else if let l = leftNeighbor {
                let halfW = max(0.06, (header.midX - l.midX) / 2.0)
                estMinX = header.midX - halfW
                estMaxX = min(1.0, header.midX + halfW)
            } else if let r = rightNeighbor {
                let halfW = max(0.06, (r.midX - header.midX) / 2.0)
                estMinX = max(0.0, header.midX - halfW)
                estMaxX = header.midX + halfW
            }
        }

        // Check if another table exists below this header row (e.g. 7А..7Г above 10Б..11Б)
        let lowerHeader = allHeaders
            .filter { $0.box.maxY < header.box.minY - 0.10 }
            .max(by: { $0.midY < $1.midY })
        let lowerLimitVisionY: CGFloat = lowerHeader.map { $0.box.maxY + 0.015 } ?? 0.04

        // PASS 2: Pixel-level horizontal & sheared vertical grid detection + high-res per-cell OCR!
        if let gray = makeGrayscaleBuffer(from: upright, targetWidth: 640) {
            let headerTopDownY = 1.0 - header.midY   // Convert Vision bottom-left Y -> top-down Y (0...1)
            let lowerLimitTopDownY = 1.0 - lowerLimitVisionY

            let hLines = detectHorizontalRowLines(
                gray: gray,
                centerXNorm: header.midX,
                headerCenterYNorm: headerTopDownY,
                maxBottomYNorm: lowerLimitTopDownY
            )

            // Valid grid needs at least 3 horizontal borders below header (= 2+ lesson rows)
            if hLines.count >= 3 {
                let tableTopPx = hLines.first!
                let tableBottomPx = hLines.last!
                let (vLines, tiltPxOverHeight) = detectShearedVerticalBorders(
                    gray: gray,
                    topY: tableTopPx,
                    bottomY: tableBottomPx
                )

                let headerXPx = Double(header.midX) * Double(gray.width)
                let estWidthPx = Double(estMaxX - estMinX) * Double(gray.width)

                // Find tightest vertical borders enclosing headerXPx
                let leftBorderPx = vLines.filter { $0 < headerXPx - 8 }.max()
                let rightBorderPx = vLines.filter { $0 > headerXPx + 8 }.min()

                var colLeftNorm = Double(estMinX)
                var colRightNorm = Double(estMaxX)

                if let lb = leftBorderPx, let rb = rightBorderPx, (rb - lb) >= estWidthPx * 0.45 && (rb - lb) <= estWidthPx * 1.65 {
                    colLeftNorm = lb / Double(gray.width)
                    colRightNorm = rb / Double(gray.width)
                } else if let lb = leftBorderPx, (headerXPx - lb) <= estWidthPx * 0.9 {
                    let w = max(estWidthPx, (headerXPx - lb) * 2.0)
                    colLeftNorm = lb / Double(gray.width)
                    colRightNorm = min(1.0, (lb + w) / Double(gray.width))
                } else if let rb = rightBorderPx, (rb - headerXPx) <= estWidthPx * 0.9 {
                    let w = max(estWidthPx, (rb - headerXPx) * 2.0)
                    colRightNorm = rb / Double(gray.width)
                    colLeftNorm = max(0.0, (rb - w) / Double(gray.width))
                }

                let rowCount = min(hLines.count - 1, 10)
                let tableHeightPx = max(1.0, Double(tableBottomPx - tableTopPx))

                // Run high-res upscaled OCR on each individual cell (100% isolated from neighbor columns & neighbor rows!)
                var cellLessons: [(slot: Int, lesson: ParsedPhotoLesson)] = []
                for rowIdx in 0..<rowCount {
                    let y0Norm = Double(hLines[rowIdx]) / Double(gray.height)
                    let y1Norm = Double(hLines[rowIdx + 1]) / Double(gray.height)
                    let rowMidFrac = (Double(hLines[rowIdx] + hLines[rowIdx + 1]) * 0.5 - Double(tableTopPx)) / tableHeightPx
                    let tiltShiftNorm = (tiltPxOverHeight * rowMidFrac) / Double(gray.width)

                    // Inset slightly from black border lines so border strokes don't create OCR artifacts
                    let insetX = 0.004
                    let insetY = 0.0015
                    let cx0 = max(0.0, colLeftNorm + tiltShiftNorm + insetX)
                    let cx1 = min(1.0, colRightNorm + tiltShiftNorm - insetX)
                    let cy0 = max(0.0, y0Norm + insetY)
                    let cy1 = min(1.0, y1Norm - insetY)

                    guard cx1 > cx0 + 0.02, cy1 > cy0 + 0.005 else { continue }

                    // Fast check: skip completely blank white cells before invoking Vision
                    if isCellVisuallyEmpty(gray: gray, x0: cx0, x1: cx1, y0: cy0, y1: cy1) {
                        continue
                    }

                    guard let cellImage = cropAndEnhanceCell(
                        from: upright,
                        x0: cx0, x1: cx1,
                        y0: cy0, y1: cy1
                    ) else { continue }

                    let cellText = await recognizeCellText(in: cellImage)
                    if cellText.isEmpty { continue }

                    if let parsed = parseSingleCell(
                        text: cellText,
                        slotNum: rowIdx + 1,
                        canonicalSubjects: canonicalSubjects,
                        teacherBySubject: teacherBySubject,
                        uniqueTeacherToSubject: uniqueTeacherToSubject
                    ) {
                        cellLessons.append((rowIdx + 1, parsed))
                    }
                }

                if !cellLessons.isEmpty {
                    let finalLessons = cellLessons.map(\.lesson)
                    return SchedulePhotoParseResult(
                        lessons: finalLessons,
                        matchedClass: header.canonical,
                        detectedClasses: detectedClassNames,
                        detectedWeekday: detectedWeekday,
                        usedGridSlicing: true,
                        gridRowCount: rowCount
                    )
                }
            }
        }

        // Fallback if table has no crisp black borders (e.g. borderless screenshot or dark theme table):
        // Use Pass 1 word-level boxes strictly inside the target column (NO outward bleed padding!)
        let fallbackLessons = parseFallbackBoxes(
            boxes: wordBoxes,
            colMinX: estMinX + 0.003,
            colMaxX: estMaxX - 0.003,
            topY: header.box.minY,
            bottomY: lowerLimitVisionY,
            headerHeight: max(header.box.height, 0.012),
            canonicalSubjects: canonicalSubjects,
            teacherBySubject: teacherBySubject,
            uniqueTeacherToSubject: uniqueTeacherToSubject
        )
        return SchedulePhotoParseResult(
            lessons: fallbackLessons,
            matchedClass: header.canonical,
            detectedClasses: detectedClassNames,
            detectedWeekday: detectedWeekday,
            usedGridSlicing: false,
            gridRowCount: 0
        )
    }

    // MARK: - Image Normalization & Grid Geometry

    private static func renderUprightCGImage(from image: UIImage, maxDimension: CGFloat) -> CGImage? {
        let origSize = image.size
        guard origSize.width > 10, origSize.height > 10 else { return image.cgImage }
        let maxSide = max(origSize.width, origSize.height)
        let scale = maxSide > maxDimension ? (maxDimension / maxSide) : 1.0
        let targetSize = CGSize(width: floor(origSize.width * scale), height: floor(origSize.height * scale))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.cgImage
    }

    private static func makeGrayscaleBuffer(from cgImage: CGImage, targetWidth: Int) -> GrayBuffer? {
        let origW = cgImage.width
        let origH = cgImage.height
        guard origW > 20, origH > 20 else { return nil }
        let w = min(targetWidth, origW)
        let h = max(20, Int(round(Double(origH) * Double(w) / Double(origW))))

        var pixels = [UInt8](repeating: 255, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let ok = pixels.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        return GrayBuffer(width: w, height: h, pixels: pixels)
    }

    /// Detects crisp dark horizontal table grid lines below the class header row using local-contrast projection.
    /// Returns top-down pixel Y positions `[headerBottomLine, row1Bottom, ..., lastRowBottom]`.
    private static func detectHorizontalRowLines(
        gray: GrayBuffer,
        centerXNorm: CGFloat,
        headerCenterYNorm: CGFloat,
        maxBottomYNorm: CGFloat
    ) -> [Int] {
        let w = gray.width
        let h = gray.height
        let xCenter = Int(Double(centerXNorm) * Double(w))
        let halfSpan = max(24, Int(Double(w) * 0.085))
        let x0 = max(4, xCenter - halfSpan)
        let x1 = min(w - 4, xCenter + halfSpan)
        guard x1 > x0 + 10 else { return [] }

        let yStart = max(12, Int(Double(headerCenterYNorm) * Double(h)))
        let yEnd = min(h - 12, Int(Double(maxBottomYNorm) * Double(h)))
        guard yEnd > yStart + 30 else { return [] }

        var rowAvg = [Double](repeating: 255.0, count: h)
        for y in max(0, yStart - 12)..<min(h, yEnd + 12) {
            var sum = 0.0
            var cnt = 0
            var x = x0
            while x < x1 {
                sum += gray.lum(x: x, y: y)
                cnt += 1
                x += 2
            }
            rowAvg[y] = cnt > 0 ? (sum / Double(cnt)) : 255.0
        }

        // Local-contrast dark horizontal border peaks
        var peaks: [(y: Int, drop: Double)] = []
        let minSep = max(10, Int(Double(h) * 0.012))
        for y in yStart..<yEnd {
            var bgSum = 0.0
            var bgCnt = 0
            for dy in [-10, -8, -6, -4, 4, 6, 8, 10] {
                let ny = y + dy
                if ny >= 0 && ny < h {
                    bgSum += rowAvg[ny]
                    bgCnt += 1
                }
            }
            let bg = bgCnt > 0 ? (bgSum / Double(bgCnt)) : 0
            let drop = bg - rowAvg[y]
            if drop > 22.0 && bg > 110.0 {
                if let last = peaks.last, (y - last.y) < minSep {
                    if drop > last.drop {
                        peaks[peaks.count - 1] = (y, drop)
                    }
                } else {
                    peaks.append((y, drop))
                }
            }
        }

        guard peaks.count >= 3 else { return [] }

        // Keep only the contiguous table below the header (break if gap > 2.2 * median row spacing)
        var diffs: [Int] = []
        for i in 1..<min(peaks.count, 9) {
            let d = peaks[i].y - peaks[i - 1].y
            if d >= minSep && d <= Int(Double(h) * 0.14) {
                diffs.append(d)
            }
        }
        guard !diffs.isEmpty else { return [] }
        diffs.sort()
        let medianStep = Double(diffs[diffs.count / 2])

        var contiguous: [Int] = [peaks[0].y]
        for i in 1..<peaks.count {
            let step = Double(peaks[i].y - contiguous.last!)
            if step > medianStep * 2.15 {
                break
            }
            if step >= medianStep * 0.55 {
                contiguous.append(peaks[i].y)
            }
        }
        return contiguous
    }

    /// Detects sheared vertical column borders inside `[topY ... bottomY]`, automatically compensating for 1–3° photo tilt.
    private static func detectShearedVerticalBorders(
        gray: GrayBuffer,
        topY: Int,
        bottomY: Int
    ) -> (lines: [Double], bestTiltPx: Double) {
        let w = gray.width
        let h = gray.height
        let y0 = max(0, topY)
        let y1 = min(h - 1, bottomY)
        let dy = y1 - y0
        guard dy > 30, w > 40 else { return ([], 0) }

        var bestTilt = 0.0
        var bestEnergy = -1.0
        var bestProfile = [Double](repeating: 255.0, count: w)

        let maxTilt = max(10, Int(Double(dy) * 0.07))
        var tiltInt = -maxTilt
        while tiltInt <= maxTilt {
            let tilt = Double(tiltInt)
            var prof = [Double](repeating: 255.0, count: w)
            for x in 10..<(w - 10) {
                var sum = 0.0
                var cnt = 0
                var y = 0
                while y < dy {
                    let sx = x + Int(round(tilt * (Double(y) / Double(dy))))
                    if sx >= 0 && sx < w {
                        sum += gray.lum(x: sx, y: y0 + y)
                        cnt += 1
                    }
                    y += 2
                }
                prof[x] = cnt > 0 ? (sum / Double(cnt)) : 255.0
            }

            var energy = 0.0
            for x in 12..<(w - 12) {
                let bg = (prof[x - 6] + prof[x - 4] + prof[x + 4] + prof[x + 6]) * 0.25
                let drop = bg - prof[x]
                if drop > 18.0 && bg > 110.0 {
                    energy += drop * drop
                }
            }
            if energy > bestEnergy {
                bestEnergy = energy
                bestTilt = tilt
                bestProfile = prof
            }
            tiltInt += 2
        }

        var vLines: [(x: Int, drop: Double)] = []
        let minColGap = max(20, Int(Double(w) * 0.045))
        for x in 12..<(w - 12) {
            let bg = (bestProfile[x - 6] + bestProfile[x - 4] + bestProfile[x + 4] + bestProfile[x + 6]) * 0.25
            let drop = bg - bestProfile[x]
            if drop > 18.0 && bg > 110.0 {
                if let last = vLines.last, (x - last.x) < minColGap {
                    if drop > last.drop {
                        vLines[vLines.count - 1] = (x, drop)
                    }
                } else {
                    vLines.append((x, drop))
                }
            }
        }
        return (vLines.map { Double($0.x) }, bestTilt)
    }

    private static func isCellVisuallyEmpty(
        gray: GrayBuffer,
        x0: Double, x1: Double,
        y0: Double, y1: Double
    ) -> Bool {
        let px0 = max(0, Int(x0 * Double(gray.width)))
        let px1 = min(gray.width - 1, Int(x1 * Double(gray.width)))
        let py0 = max(0, Int(y0 * Double(gray.height)))
        let py1 = min(gray.height - 1, Int(y1 * Double(gray.height)))
        guard px1 > px0 + 4, py1 > py0 + 2 else { return true }

        // Estimate cell background brightness (75th-ish mean) and count ink pixels noticeably darker than background
        var sum = 0.0
        var total = 0
        for y in py0..<py1 {
            for x in px0..<px1 {
                sum += gray.lum(x: x, y: y)
                total += 1
            }
        }
        guard total > 0 else { return true }
        let avg = sum / Double(total)
        let threshold = avg - 26.0
        var darkPixels = 0
        for y in py0..<py1 {
            for x in px0..<px1 {
                if gray.lum(x: x, y: y) < threshold {
                    darkPixels += 1
                }
            }
        }
        return Double(darkPixels) / Double(total) < 0.008
    }

    /// Crops a single lesson cell from the upright image, upscales it ~3x with contrast & sharpening,
    /// and adds clean white padding so Apple Vision reads tiny printed fonts accurately.
    private static func cropAndEnhanceCell(
        from upright: CGImage,
        x0: Double, x1: Double,
        y0: Double, y1: Double
    ) -> CGImage? {
        let imgW = Double(upright.width)
        let imgH = Double(upright.height)
        let rect = CGRect(
            x: floor(x0 * imgW),
            y: floor(y0 * imgH),
            width: ceil((x1 - x0) * imgW),
            height: ceil((y1 - y0) * imgH)
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard rect.width >= 12, rect.height >= 6,
              let cropped = upright.cropping(to: rect) else { return nil }

        let targetScale = max(2.0, min(4.0, 96.0 / rect.height))
        var ci = CIImage(cgImage: cropped)

        // Upscale smoothly
        ci = ci.transformed(by: CGAffineTransform(scaleX: targetScale, y: targetScale))

        // Boost contrast & remove color cast for crisp black-on-white print
        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(ci, forKey: kCIInputImageKey)
            controls.setValue(0.0, forKey: kCIInputSaturationKey)
            controls.setValue(1.45, forKey: kCIInputContrastKey)
            controls.setValue(0.04, forKey: kCIInputBrightnessKey)
            if let out = controls.outputImage { ci = out }
        }
        if let sharpen = CIFilter(name: "CISharpenLuminance") {
            sharpen.setValue(ci, forKey: kCIInputImageKey)
            sharpen.setValue(0.55, forKey: kCIInputSharpnessKey)
            if let out = sharpen.outputImage { ci = out }
        }

        let extent = ci.extent
        let pad: CGFloat = 14
        let paddedRect = CGRect(
            x: extent.minX - pad,
            y: extent.minY - pad,
            width: extent.width + pad * 2,
            height: extent.height + pad * 2
        )
        let whiteBg = CIImage(color: .white).cropped(to: paddedRect)
        let composited = ci.composited(over: whiteBg)
        return ciContext.createCGImage(composited, from: paddedRect)
    }

    // MARK: - Vision OCR Helpers

    private static func recognizeWordBoxes(in cgImage: CGImage, languages: [String]) async -> [TextBox] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, _ in
                    let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                    var result: [TextBox] = []
                    for item in obs {
                        guard let top = item.topCandidates(1).first else { continue }
                        let str = top.string
                        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { continue }

                        // Split merged horizontal table lines into word-level bounding boxes!
                        var startIdx = str.startIndex
                        var extractedAny = false
                        while startIdx < str.endIndex {
                            while startIdx < str.endIndex && str[startIdx].isWhitespace {
                                startIdx = str.index(after: startIdx)
                            }
                            if startIdx >= str.endIndex { break }
                            var endIdx = startIdx
                            while endIdx < str.endIndex && !str[endIdx].isWhitespace {
                                endIdx = str.index(after: endIdx)
                            }
                            let word = String(str[startIdx..<endIdx])
                            if !word.isEmpty {
                                if let rectObs = try? top.boundingBox(for: startIdx..<endIdx) {
                                    result.append(TextBox(text: word, box: rectObs.boundingBox))
                                } else {
                                    result.append(TextBox(text: word, box: item.boundingBox))
                                }
                                extractedAny = true
                            }
                            startIdx = endIdx
                        }
                        if !extractedAny {
                            result.append(TextBox(text: trimmed, box: item.boundingBox))
                        }
                    }
                    continuation.resume(returning: result)
                }
                request.recognitionLevel = .accurate
                request.recognitionLanguages = languages
                request.usesLanguageCorrection = false

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    private static func recognizeCellText(in cgImage: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, _ in
                    let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                    // Sort top-to-bottom, left-to-right
                    let sorted = obs.sorted { a, b in
                        if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.14 {
                            return a.boundingBox.midY > b.boundingBox.midY
                        }
                        return a.boundingBox.midX < b.boundingBox.midX
                    }
                    let lines = sorted.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    continuation.resume(returning: lines.joined(separator: " "))
                }
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["ru-RU", "en-US"]
                request.usesLanguageCorrection = false

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    // MARK: - Header & Weekday Detection

    private static func detectClassHeaders(from boxes: [TextBox]) -> [ClassHeader] {
        let exactRx = try? NSRegularExpression(pattern: "^([1-9]|1[01])[А-ЯЁ]$")
        func isStrictClass(_ norm: String) -> Bool {
            guard let rx = exactRx else { return false }
            let r = NSRange(norm.startIndex..<norm.endIndex, in: norm)
            return rx.firstMatch(in: norm, range: r) != nil
        }

        var headers: [ClassHeader] = []

        // 1. Direct single-token class headers ("11А", "10Б", "7В")
        for tb in boxes {
            let norm = normalizeClassToken(tb.text)
            if isStrictClass(norm) {
                headers.append(ClassHeader(canonical: norm, box: tb.box))
            }
        }

        // 2. Adjacent split-token headers like "11" + "А" sitting right next to each other
        let digitRx = try? NSRegularExpression(pattern: "^([1-9]|1[01])$")
        let letterRx = try? NSRegularExpression(pattern: "^[А-ЯЁA-Z]$")
        for a in boxes {
            guard let drx = digitRx,
                  drx.firstMatch(in: a.text, range: NSRange(a.text.startIndex..<a.text.endIndex, in: a.text)) != nil else { continue }
            for b in boxes {
                guard let lrx = letterRx else { continue }
                let bUp = b.text.uppercased()
                guard lrx.firstMatch(in: bUp, range: NSRange(bUp.startIndex..<bUp.endIndex, in: bUp)) != nil else { continue }
                let sameLine = abs(a.midY - b.midY) < max(a.box.height, 0.015) * 1.4
                let gapX = b.box.minX - a.box.maxX
                if sameLine && gapX >= -0.005 && gapX <= 0.035 {
                    let norm = normalizeClassToken(a.text + b.text)
                    if isStrictClass(norm) {
                        let unionBox = a.box.union(b.box)
                        if !headers.contains(where: { $0.canonical == norm && abs($0.midY - unionBox.midY) < 0.03 }) {
                            headers.append(ClassHeader(canonical: norm, box: unionBox))
                        }
                    }
                }
            }
        }

        // 3. OCR confusion rescue on verified header rows:
        //    e.g. "116" -> "11Б", "106" -> "10Б", "76" -> "7Б", "118" -> "11В" when sitting on the exact same row as other class headers!
        let confusedMap: [(pattern: String, fixed: String)] = [
            ("116", "11Б"), ("106", "10Б"), ("96", "9Б"), ("86", "8Б"), ("76", "7Б"), ("66", "6Б"), ("56", "5Б"),
            ("118", "11В"), ("108", "10В"), ("98", "9В"), ("88", "8В"), ("78", "7В")
        ]
        let verifiedHeadersSnapshot = headers
        for tb in boxes {
            let clean = tb.text.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard let pair = confusedMap.first(where: { $0.pattern == clean }) else { continue }
            let onHeaderRow = verifiedHeadersSnapshot.contains { abs($0.midY - tb.midY) < 0.025 && abs($0.midX - tb.midX) > 0.05 }
            if onHeaderRow && !headers.contains(where: { $0.canonical == pair.fixed && abs($0.midY - tb.midY) < 0.03 }) {
                headers.append(ClassHeader(canonical: pair.fixed, box: tb.box))
            }
        }

        return headers.sorted { a, b in
            if abs(a.midY - b.midY) > 0.04 { return a.midY > b.midY }
            return a.midX < b.midX
        }
    }

    private static func detectWeekday(from boxes: [TextBox]) -> Int? {
        let joined = boxes.map(\.text).joined(separator: " ").lowercased()
        if joined.contains("понедельн") { return 1 }
        if joined.contains("вторник") { return 2 }
        if joined.contains("среда") || joined.contains("среду") { return 3 }
        if joined.contains("четверг") { return 4 }
        if joined.contains("пятниц") { return 5 }
        if joined.contains("суббот") { return 6 }
        return nil
    }

    // MARK: - Cell Parsing (Subject + Room + Teacher)

    private static func parseSingleCell(
        text: String,
        slotNum: Int,
        canonicalSubjects: [String],
        teacherBySubject: [String: String],
        uniqueTeacherToSubject: [String: String]
    ) -> ParsedPhotoLesson? {
        // Ignore pure timestamps like "15:14" or UI badges like "701 из 701"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.range(of: "^\\d{1,2}:\\d{2}$", options: .regularExpression) != nil { return nil }
        if trimmed.lowercased().contains(" из ") && trimmed.range(of: "\\d+\\s+из\\s+\\d+", options: .regularExpression) != nil { return nil }

        let matched = matchSubject(
            in: trimmed,
            canonicalSubjects: canonicalSubjects,
            uniqueTeacherToSubject: uniqueTeacherToSubject
        )
        guard let subject = matched else { return nil }

        let room = extractRoom(from: trimmed)
        let teacher = teacherBySubject[subject] ?? ""
        return ParsedPhotoLesson(lessonNum: slotNum, subject: subject, room: room, teacher: teacher)
    }

    private static func parseFallbackBoxes(
        boxes: [TextBox],
        colMinX: CGFloat,
        colMaxX: CGFloat,
        topY: CGFloat,
        bottomY: CGFloat,
        headerHeight: CGFloat,
        canonicalSubjects: [String],
        teacherBySubject: [String: String],
        uniqueTeacherToSubject: [String: String]
    ) -> [ParsedPhotoLesson] {
        let colBoxes = boxes
            .filter {
                $0.midX >= colMinX &&
                $0.midX <= colMaxX &&
                $0.midY < topY &&
                $0.midY > bottomY
            }
            .sorted { a, b in
                if abs(a.midY - b.midY) > 0.008 { return a.midY > b.midY }
                return a.midX < b.midX
            }

        guard !colBoxes.isEmpty else { return [] }

        // Group word boxes into horizontal text lines first
        var lines: [(midY: CGFloat, text: String)] = []
        let lineTol: CGFloat = 0.010
        for tb in colBoxes {
            if tb.text.range(of: "^\\d{1,2}:\\d{2}$", options: .regularExpression) != nil { continue }
            if let last = lines.last, abs(last.midY - tb.midY) <= lineTol {
                lines[lines.count - 1].text += " " + tb.text
            } else {
                lines.append((tb.midY, tb.text))
            }
        }

        let cellGap = max(headerHeight * 1.9, 0.022)
        var cells: [[(midY: CGFloat, text: String)]] = []
        for ln in lines {
            let hasSubj = matchSubject(in: ln.text, canonicalSubjects: canonicalSubjects, uniqueTeacherToSubject: uniqueTeacherToSubject) != nil
            if var lastCell = cells.last, let prev = lastCell.last {
                let yGap = prev.midY - ln.midY
                let prevHasSubj = lastCell.contains {
                    matchSubject(in: $0.text, canonicalSubjects: canonicalSubjects, uniqueTeacherToSubject: uniqueTeacherToSubject) != nil
                }
                if hasSubj && prevHasSubj {
                    cells.append([ln])
                } else if yGap <= cellGap {
                    lastCell.append(ln)
                    cells[cells.count - 1] = lastCell
                } else {
                    cells.append([ln])
                }
            } else {
                cells.append([ln])
            }
        }

        var results: [ParsedPhotoLesson] = []
        for (idx, cell) in cells.enumerated() {
            let combined = cell.map(\.text).joined(separator: " ")
            if let parsed = parseSingleCell(
                text: combined,
                slotNum: idx + 1,
                canonicalSubjects: canonicalSubjects,
                teacherBySubject: teacherBySubject,
                uniqueTeacherToSubject: uniqueTeacherToSubject
            ) {
                results.append(parsed)
            }
        }
        return results
    }

    private static func normalizeCyrillicForMatch(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "a", with: "а")
            .replacingOccurrences(of: "b", with: "в")
            .replacingOccurrences(of: "c", with: "с")
            .replacingOccurrences(of: "e", with: "е")
            .replacingOccurrences(of: "h", with: "н")
            .replacingOccurrences(of: "k", with: "к")
            .replacingOccurrences(of: "m", with: "м")
            .replacingOccurrences(of: "o", with: "о")
            .replacingOccurrences(of: "p", with: "р")
            .replacingOccurrences(of: "t", with: "т")
            .replacingOccurrences(of: "x", with: "х")
            .replacingOccurrences(of: "y", with: "у")
            .replacingOccurrences(of: "r", with: "г")
    }

    private static func matchSubject(
        in rawText: String,
        canonicalSubjects: [String],
        uniqueTeacherToSubject: [String: String]
    ) -> String? {
        let lower = normalizeCyrillicForMatch(rawText)
        let compact = lower.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")

        // 1. Direct match against known school abbreviations (ordered longest/most specific first)
        for pair in abbreviationMap {
            let kwCompact = pair.keyword.replacingOccurrences(of: ".", with: "")
            if lower.contains(pair.keyword) || compact.contains(kwCompact) {
                if let exact = canonicalSubjects.first(where: {
                    let cl = $0.lowercased().replacingOccurrences(of: "ё", with: "е")
                    return cl.contains(pair.keyword) || cl == pair.fullName.lowercased()
                }) {
                    return exact
                }
                let firstWord = pair.fullName.lowercased().split(separator: " ").first.map(String.init) ?? ""
                if !firstWord.isEmpty,
                   let exact = canonicalSubjects.first(where: { $0.lowercased().contains(firstWord) }) {
                    return exact
                }
                return pair.fullName
            }
        }

        // 2. Match against student's KIASUO subjects (first 5 letters)
        for subj in canonicalSubjects {
            let normSubj = normalizeCyrillicForMatch(subj)
            let prefix = String(normSubj.prefix(5))
            if prefix.count >= 4 && lower.contains(prefix) {
                return subj
            }
        }

        // 3. Smart fallback: if subject abbreviation was obscured/blurry, match unique teacher surname from KIASUO!
        for (surname, subject) in uniqueTeacherToSubject {
            if lower.contains(surname) {
                return subject
            }
        }

        return nil
    }

    private static func extractSurnameKey(from teacher: String) -> String? {
        let first = teacher.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .first
            .map(String.init) ?? ""
        let norm = normalizeCyrillicForMatch(first).trimmingCharacters(in: CharacterSet.letters.inverted)
        guard norm.count >= 5 else { return nil }
        // Drop last character to handle OCR ending noise (e.g. "первушина" -> "первушин")
        return norm.count >= 7 ? String(norm.dropLast()) : norm
    }

    /// Extracts room number(s) or special room names even when glued directly onto letters (`"Физика27"`, `"Общ12"`, `"Алгебра1"`),
    /// while ignoring subgroup markers attached to teacher initials (`"А. 1"`, `"В. 2"`).
    private static func extractRoom(from text: String) -> String {
        let lower = normalizeCyrillicForMatch(text)
        var namedRooms: [String] = []
        if lower.contains("спорт") || lower.contains("сп.з") || lower.contains("с/з") {
            namedRooms.append("Спортзал")
        }
        if lower.contains("цос") || lower.contains("ц0с") || lower.contains("uoc") {
            namedRooms.append("ЦОС")
        }
        if lower.contains("библ") {
            namedRooms.append("Библ.")
        }
        if lower.contains("акт.з") || lower.contains("актов") {
            namedRooms.append("Акт.зал")
        }

        // Strip subgroup numbers immediately following teacher initials like "Е.Т. 1", "А. 1", "Ю. 2"
        var cleanedForDigits = text
        if let subRx = try? NSRegularExpression(pattern: "([А-ЯЁA-Z]\\.)\\s*[12](?!\\d)") {
            cleanedForDigits = subRx.stringByReplacingMatches(
                in: cleanedForDigits,
                range: NSRange(cleanedForDigits.startIndex..<cleanedForDigits.endIndex, in: cleanedForDigits),
                withTemplate: "$1 "
            )
        }
        // Strip leading lesson number if present like "3. " or "3) "
        if let leadRx = try? NSRegularExpression(pattern: "^\\s*[1-8][\\.)]\\s+") {
            cleanedForDigits = leadRx.stringByReplacingMatches(
                in: cleanedForDigits,
                range: NSRange(cleanedForDigits.startIndex..<cleanedForDigits.endIndex, in: cleanedForDigits),
                withTemplate: ""
            )
        }

        // Extract ALL 1-3 digit numbers even when glued to words (e.g. "Физика27", "Общ12", "Алгебра1")
        var nums: [Int] = []
        if let numRx = try? NSRegularExpression(pattern: "(?<!\\d)(\\d{1,3})(?!\\d)") {
            let matches = numRx.matches(in: cleanedForDigits, range: NSRange(cleanedForDigits.startIndex..<cleanedForDigits.endIndex, in: cleanedForDigits))
            for m in matches {
                if let r = Range(m.range(at: 1), in: cleanedForDigits),
                   let val = Int(cleanedForDigits[r]),
                   (1...500).contains(val) {
                    if !nums.contains(val) {
                        nums.append(val)
                    }
                }
            }
        }

        // Dual subgroup rooms like "10" + "ЦОС" -> "10/ЦОС"
        if let firstNum = nums.first(where: { $0 >= 3 }) ?? nums.first, !namedRooms.isEmpty {
            // If Спортзал appears for PE, ignore stray subgroup 1/2
            if namedRooms.contains("Спортзал") && firstNum <= 2 {
                return "Спортзал"
            }
            if namedRooms.contains("ЦОС") && firstNum >= 3 {
                return "\(firstNum)/ЦОС"
            }
            return namedRooms[0]
        }

        if !namedRooms.isEmpty {
            return namedRooms[0]
        }

        let bigRooms = nums.filter { $0 >= 3 }
        if bigRooms.count >= 2 {
            return "\(bigRooms[0])/\(bigRooms[1])"
        }
        if let firstBig = bigRooms.first {
            return String(firstBig)
        }
        if let single = nums.first {
            return String(single)
        }
        return ""
    }
}
