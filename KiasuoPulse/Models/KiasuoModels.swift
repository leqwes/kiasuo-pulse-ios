import Foundation

struct GradeItem: Identifiable, Codable, Hashable {
    let uid: String
    let subject: String
    let value: String
    let numericValue: Double?
    let weight: Double
    let dateStr: String     // YYYY-MM-DD
    let comment: String
    let updatedAt: String
    var isNew: Bool
    var isRecentWeek: Bool = false

    var id: String { uid }

    var shortDate: String {
        guard dateStr.count >= 10 else { return "" }
        let idx5 = dateStr.index(dateStr.startIndex, offsetBy: 5)
        let idx7 = dateStr.index(dateStr.startIndex, offsetBy: 7)
        let idx8 = dateStr.index(dateStr.startIndex, offsetBy: 8)
        let idx10 = dateStr.index(dateStr.startIndex, offsetBy: 10)
        return "\(dateStr[idx8..<idx10]).\(dateStr[idx5..<idx7])"
    }

    var isAbsence: Bool {
        let u = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return u == "Н" || u == "H"
    }

    static func computeIsRecentWeek(dateStr: String, relativeTo now: Date) -> Bool {
        guard dateStr.count >= 10 else { return false }
        guard let d = Self.isoDayFormatter.date(from: String(dateStr.prefix(10))) else { return false }
        let diffDays = now.timeIntervalSince(d) / 86400.0
        return diffDays >= -1.0 && diffDays <= 7.0
    }

    private enum CodingKeys: String, CodingKey {
        case uid, subject, value, numericValue, weight, dateStr, comment, updatedAt, isNew
    }

    private static let isoDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

struct SubjectGrades: Identifiable, Codable, Hashable {
    let subject: String
    let colorHex: String?
    let marks: [GradeItem]       // Chronological: oldest -> newest
    let average: Double?
    let absences: Int

    var id: String { subject }
}

struct HomeworkLink: Codable, Hashable, Identifiable {
    let url: String
    let title: String
    var id: String { url + title }
}

struct HomeworkItem: Identifiable, Codable, Hashable {
    let id: Int
    let subject: String
    let text: String
    let lessonDate: String
    let checkAt: String
    let links: [HomeworkLink]
    let files: [HomeworkLink]
    var done: Bool

    var shortCheckDate: String {
        guard checkAt.count >= 10 else { return "" }
        let idx5 = checkAt.index(checkAt.startIndex, offsetBy: 5)
        let idx7 = checkAt.index(checkAt.startIndex, offsetBy: 7)
        let idx8 = checkAt.index(checkAt.startIndex, offsetBy: 8)
        let idx10 = checkAt.index(checkAt.startIndex, offsetBy: 10)
        return "\(checkAt[idx8..<idx10]).\(checkAt[idx5..<idx7])"
    }
}

struct CustomTask: Identifiable, Codable, Hashable {
    let id: UUID
    var subject: String
    var text: String
    var done: Bool
}

// MARK: - Raw KIASUO diaryapi.kiasuo.ru API Decodable Structs

struct KiasuoMarkDTO: Decodable {
    let value: String?
    let weight: String?
}

struct KiasuoSlotDTO: Decodable {
    let lesson_date: String?
    let mark: KiasuoMarkDTO?
    let text: String?
    let short_text: String?
    let remark: String?
    let updated_at: String?
}

struct KiasuoLessonMarksItemDTO: Decodable {
    let id: Int64?
    let subject: String?
    let color: String?
    let slots: [KiasuoSlotDTO]?
}

struct KiasuoLessonMarksResponseDTO: Decodable {
    let lessons: [KiasuoLessonMarksItemDTO]?
}

struct KiasuoScheduleItemDTO: Decodable {
    let lesson_event_id: Int64?
    let subject: String?
    let teacher: String?
    let lesson_date: String?
    let lesson_number: Int?
    let from: String?
    let to: String?
    let theme: String?
    let created_homework_id: Int?
    let homework_to_check_ids: [Int]?
    let slots: [KiasuoSlotDTO]?
}

struct KiasuoSchoolDTO: Decodable {
    let short_name: String?
    let name: String?
}

struct KiasuoChildDTO: Decodable {
    let id: Int
    let first_name: String?
    let last_name: String?
    let school_class: String?
    let school: KiasuoSchoolDTO?
}

struct KiasuoUserResponseDTO: Decodable {
    let username: String?
    let children: [KiasuoChildDTO]?
}

struct StudentProfile: Identifiable, Codable, Hashable {
    let id: String
    let fullName: String
    let schoolClass: String
    let schoolName: String
}

struct StudyPeriodItem: Identifiable, Codable, Hashable {
    let id: String
    let text: String
    let from: String
    let to: String
}

struct KiasuoHWAttachmentDTO: Decodable {
    let url: String?
    let title: String?
}

struct KiasuoHomeworkDTO: Decodable {
    let id: Int
    let lesson_date: String?
    let check_at: String?
    let text: String?
    let files: [KiasuoHWAttachmentDTO]?
    let links: [KiasuoHWAttachmentDTO]?
}

struct KiasuoScheduleResponseDTO: Decodable {
    let schedule: [KiasuoScheduleItemDTO]?
    let homeworks: [KiasuoHomeworkDTO]?
}

struct KiasuoStudyPeriodDTO: Decodable {
    let id: Int
    let text: String?
    let from: String?
    let to: String?
}

struct FinalSubjectRow: Identifiable, Codable, Hashable {
    let subject: String
    let marks: [String: String]   // "7": 1п, "8": 2п, "12": ПА, "4": год, "5": экз, "6": итог
    var id: String { subject }
}

struct FinalClassGrades: Codable, Hashable {
    let gradeKey: String          // "10" | "11"
    let classLabel: String        // "10А" | "11А"
    let lessons: [FinalSubjectRow]
    let annualAverage: Double?
}

struct KiasuoFinalLessonDTO: Decodable {
    let id: Int64?
    let subject: String?
    let color: String?
    let marks: [String: String]

    private enum CodingKeys: String, CodingKey {
        case id, subject, color, marks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int64.self, forKey: .id)
        subject = try container.decodeIfPresent(String.self, forKey: .subject)
        color = try container.decodeIfPresent(String.self, forKey: .color)

        // KIASUO returns {} with Int/String values when present, or [] when empty!
        if let dictInt = try? container.decode([String: Int].self, forKey: .marks) {
            marks = dictInt.mapValues { String($0) }
        } else if let dictStr = try? container.decode([String: String].self, forKey: .marks) {
            marks = dictStr
        } else if let dictAny = try? container.decode([String: FlexibleString].self, forKey: .marks) {
            marks = dictAny.mapValues { $0.value }
        } else {
            marks = [:]
        }
    }
}

struct FlexibleString: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            value = s
        } else if let i = try? c.decode(Int.self) {
            value = String(i)
        } else if let d = try? c.decode(Double.self) {
            value = String(d)
        } else {
            value = ""
        }
    }
}

struct KiasuoStudentMarksResponseDTO: Decodable {
    let lessons: [KiasuoFinalLessonDTO]?
}
