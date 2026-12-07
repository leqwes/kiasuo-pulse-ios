import Foundation

public struct AuthDiagnostics: Codable, Hashable {
    public var lastHttpStatus: Int?
    public var lastFinalDomain: String
    public var lastErrorDescription: String
    public var cookieKeyNames: [String]
    public var storageKeyNames: [String]
    public var updatedAt: Date?

    public init(
        lastHttpStatus: Int? = nil,
        lastFinalDomain: String = "",
        lastErrorDescription: String = "",
        cookieKeyNames: [String] = [],
        storageKeyNames: [String] = [],
        updatedAt: Date? = nil
    ) {
        self.lastHttpStatus = lastHttpStatus
        self.lastFinalDomain = lastFinalDomain
        self.lastErrorDescription = lastErrorDescription
        self.cookieKeyNames = cookieKeyNames
        self.storageKeyNames = storageKeyNames
        self.updatedAt = updatedAt
    }
}

public struct GradeItem: Identifiable, Codable, Hashable {
    public let uid: String
    public let subject: String
    public let value: String
    public let numericValue: Double?
    public let weight: Double
    public let dateStr: String     // YYYY-MM-DD
    public let comment: String
    public let updatedAt: String
    public var isNew: Bool
    public var isRecentWeek: Bool = false

    public var id: String { uid }

    public init(
        uid: String,
        subject: String,
        value: String,
        numericValue: Double?,
        weight: Double,
        dateStr: String,
        comment: String,
        updatedAt: String,
        isNew: Bool,
        isRecentWeek: Bool = false
    ) {
        self.uid = uid
        self.subject = subject
        self.value = value
        self.numericValue = numericValue
        self.weight = weight
        self.dateStr = dateStr
        self.comment = comment
        self.updatedAt = updatedAt
        self.isNew = isNew
        self.isRecentWeek = isRecentWeek
    }

    public var shortDate: String {
        guard dateStr.count >= 10 else { return "" }
        let idx5 = dateStr.index(dateStr.startIndex, offsetBy: 5)
        let idx7 = dateStr.index(dateStr.startIndex, offsetBy: 7)
        let idx8 = dateStr.index(dateStr.startIndex, offsetBy: 8)
        let idx10 = dateStr.index(dateStr.startIndex, offsetBy: 10)
        return "\(dateStr[idx8..<idx10]).\(dateStr[idx5..<idx7])"
    }

    public var isAbsence: Bool {
        let u = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return u == "Н" || u == "H"
    }

    public static func computeIsRecentWeek(dateStr: String, relativeTo now: Date) -> Bool {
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

public struct SubjectGrades: Identifiable, Codable, Hashable {
    public let subject: String
    public let colorHex: String?
    public let marks: [GradeItem]       // Chronological: oldest -> newest
    public let average: Double?
    public let absences: Int

    public var id: String { subject }

    public init(subject: String, colorHex: String?, marks: [GradeItem], average: Double?, absences: Int) {
        self.subject = subject
        self.colorHex = colorHex
        self.marks = marks
        self.average = average
        self.absences = absences
    }
}

public struct HomeworkLink: Codable, Hashable, Identifiable {
    public let url: String
    public let title: String
    public var id: String { url + title }

    public init(url: String, title: String) {
        self.url = url
        self.title = title
    }
}

public struct HomeworkItem: Identifiable, Codable, Hashable {
    public let id: Int
    public let subject: String
    public let text: String
    public let lessonDate: String
    public let checkAt: String
    public let links: [HomeworkLink]
    public let files: [HomeworkLink]
    public var done: Bool

    public init(id: Int, subject: String, text: String, lessonDate: String, checkAt: String, links: [HomeworkLink], files: [HomeworkLink], done: Bool) {
        self.id = id
        self.subject = subject
        self.text = text
        self.lessonDate = lessonDate
        self.checkAt = checkAt
        self.links = links
        self.files = files
        self.done = done
    }

    public var shortCheckDate: String {
        guard checkAt.count >= 10 else { return "" }
        let idx5 = checkAt.index(checkAt.startIndex, offsetBy: 5)
        let idx7 = checkAt.index(checkAt.startIndex, offsetBy: 7)
        let idx8 = checkAt.index(checkAt.startIndex, offsetBy: 8)
        let idx10 = checkAt.index(checkAt.startIndex, offsetBy: 10)
        return "\(checkAt[idx8..<idx10]).\(checkAt[idx5..<idx7])"
    }
}

public struct CustomTask: Identifiable, Codable, Hashable {
    public let id: UUID
    public var subject: String
    public var text: String
    public var done: Bool

    public init(id: UUID, subject: String, text: String, done: Bool) {
        self.id = id
        self.subject = subject
        self.text = text
        self.done = done
    }
}

public struct StudentProfile: Identifiable, Codable, Hashable {
    public let id: String
    public let fullName: String
    public let schoolClass: String
    public let schoolName: String

    public init(id: String, fullName: String, schoolClass: String, schoolName: String) {
        self.id = id
        self.fullName = fullName
        self.schoolClass = schoolClass
        self.schoolName = schoolName
    }
}

public struct StudyPeriodItem: Identifiable, Codable, Hashable {
    public let id: String
    public let text: String
    public let from: String
    public let to: String

    public init(id: String, text: String, from: String, to: String) {
        self.id = id
        self.text = text
        self.from = from
        self.to = to
    }
}

public struct FinalSubjectRow: Identifiable, Codable, Hashable {
    public let subject: String
    public let marks: [String: String]   // "7": 1п, "8": 2п, "12": ПА, "4": год, "5": экз, "6": итог
    public var id: String { subject }

    public init(subject: String, marks: [String: String]) {
        self.subject = subject
        self.marks = marks
    }
}

public struct FinalClassGrades: Codable, Hashable {
    public let gradeKey: String          // "10" | "11"
    public let classLabel: String
    public let lessons: [FinalSubjectRow]
    public let annualAverage: Double?

    public init(gradeKey: String, classLabel: String, lessons: [FinalSubjectRow], annualAverage: Double?) {
        self.gradeKey = gradeKey
        self.classLabel = classLabel
        self.lessons = lessons
        self.annualAverage = annualAverage
    }
}

// MARK: - Raw KIASUO diaryapi.kiasuo.ru API Decodable Structs

public struct KiasuoMarkDTO: Decodable {
    public let value: String?
    public let weight: String?
}

public struct KiasuoSlotDTO: Decodable {
    public let lesson_date: String?
    public let mark: KiasuoMarkDTO?
    public let text: String?
    public let short_text: String?
    public let remark: String?
    public let updated_at: String?
}

public struct KiasuoLessonMarksItemDTO: Decodable {
    public let id: Int64?
    public let subject: String?
    public let color: String?
    public let slots: [KiasuoSlotDTO]?
}

public struct KiasuoLessonMarksResponseDTO: Decodable {
    public let lessons: [KiasuoLessonMarksItemDTO]?
}

public struct KiasuoScheduleItemDTO: Decodable {
    public let lesson_event_id: Int64?
    public let subject: String?
    public let teacher: String?
    public let lesson_date: String?
    public let lesson_number: Int?
    public let from: String?
    public let to: String?
    public let theme: String?
    public let created_homework_id: Int?
    public let homework_to_check_ids: [Int]?
    public let slots: [KiasuoSlotDTO]?
}

public struct KiasuoSchoolDTO: Decodable {
    public let short_name: String?
    public let name: String?
}

public struct KiasuoChildDTO: Decodable {
    public let id: Int
    public let first_name: String?
    public let last_name: String?
    public let school_class: String?
    public let school: KiasuoSchoolDTO?
}

public struct KiasuoUserResponseDTO: Decodable {
    public let username: String?
    public let children: [KiasuoChildDTO]?
}

public struct KiasuoHWAttachmentDTO: Decodable {
    public let url: String?
    public let title: String?
}

public struct KiasuoHomeworkDTO: Decodable {
    public let id: Int
    public let lesson_date: String?
    public let check_at: String?
    public let text: String?
    public let files: [KiasuoHWAttachmentDTO]?
    public let links: [KiasuoHWAttachmentDTO]?
}

public struct KiasuoScheduleResponseDTO: Decodable {
    public let schedule: [KiasuoScheduleItemDTO]?
    public let homeworks: [KiasuoHomeworkDTO]?
}

public struct KiasuoStudyPeriodDTO: Decodable {
    public let id: Int
    public let text: String?
    public let from: String?
    public let to: String?
}

public struct FlexibleString: Decodable {
    public let value: String
    public init(from decoder: Decoder) throws {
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

public struct KiasuoFinalLessonDTO: Decodable {
    public let id: Int64?
    public let subject: String?
    public let color: String?
    public let marks: [String: String]

    private enum CodingKeys: String, CodingKey {
        case id, subject, color, marks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int64.self, forKey: .id)
        subject = try container.decodeIfPresent(String.self, forKey: .subject)
        color = try container.decodeIfPresent(String.self, forKey: .color)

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

public struct KiasuoStudentMarksResponseDTO: Decodable {
    public let lessons: [KiasuoFinalLessonDTO]?
}
