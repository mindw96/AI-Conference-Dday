import DdayCore
import Foundation

struct CustomDeadlineDraft: Identifiable {
    let id: String
    let createdAt: Date
    let editing: Bool
    var name = ""
    var label = "Deadline"
    var wallTime: Date
    var hasTime = true
    var timezone = "AoE"
    var url = ""
    var note = ""

    // Keep picker numbers independent of the device zone, including its DST gaps.
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    init(now: Date = .now, localZone: TimeZone = .current) {
        id = UUID().uuidString
        createdAt = now
        editing = false
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localZone
        var day = calendar.dateComponents([.year, .month, .day], from: now)
        day.hour = 23
        day.minute = 59
        calendar.timeZone = .gmt
        wallTime = calendar.date(from: day) ?? now
    }

    init?(editing original: UserDeadline) {
        guard let time = Self.formatter.date(from: "\(original.date) \(original.time ?? "23:59")") else {
            return nil
        }
        id = original.id
        createdAt = original.createdAt
        editing = true
        name = original.name
        label = original.label
        wallTime = time
        hasTime = original.time != nil
        timezone = original.timezone
        url = original.url?.absoluteString ?? ""
        note = original.note ?? ""
    }

    var invalidURL: Bool {
        !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && UserDeadline.webURL(url) == nil
    }

    var value: UserDeadline {
        let stamp = Self.formatter.string(from: wallTime)
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return UserDeadline(
            id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            label: label.isEmpty ? "Deadline" : label, date: String(stamp.prefix(10)),
            time: hasTime ? String(stamp.suffix(5)) : nil, timezone: timezone,
            createdAt: createdAt, url: UserDeadline.webURL(url), note: note.isEmpty ? nil : note
        )
    }

    var display: DeadlineDisplay? {
        try? DeadlineCalculator().display(for: value.deadline)
    }

    var canSave: Bool {
        !value.name.isEmpty && !invalidURL && display != nil
    }
}

enum MobileDeadlineSource: Codable, Equatable, Sendable {
    case conference(conferenceID: String, deadlineID: String)
    case custom(id: String)

    var storageKind: String {
        switch self {
        case .conference:
            return "conference"
        case .custom:
            return "custom"
        }
    }
}

struct MobileDeadlineSummary: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let deadlineLabel: String
    let sourceDateText: String
    let timeStatus: String?
    var hasExactTime: Bool { timeStatus == nil }
    let websiteURL: URL?
    let sourceURL: URL?
    let userDeadline: UserDeadline?
    let source: MobileDeadlineSource
    let display: DeadlineDisplay

    init(
        conference: Conference,
        deadline: ConferenceDeadline,
        display: DeadlineDisplay,
        korean: Bool
    ) {
        id = "\(conference.id)-\(deadline.id)"
        title = conference.name
        subtitle = conference.fullName
        deadlineLabel = ConferenceShortcutEntry(conference: conference, deadline: deadline).phase(korean: korean)
        timeStatus = deadline.timeStatus(korean: korean)
        sourceDateText = [deadline.date, deadline.time, deadline.timezone].compactMap { $0 }.joined(separator: " ")
        websiteURL = conference.websiteUrl
        sourceURL = conference.sourceUrl
        userDeadline = nil
        source = .conference(conferenceID: conference.id, deadlineID: deadline.id)
        self.display = display
    }

    init(
        userDeadline: UserDeadline,
        display: DeadlineDisplay,
        korean: Bool
    ) {
        id = "custom-\(userDeadline.id)"
        title = userDeadline.name
        subtitle = userDeadline.label
        deadlineLabel = userDeadline.label
        timeStatus = userDeadline.deadline.timeStatus(korean: korean)
        sourceDateText = [userDeadline.date, userDeadline.time, userDeadline.timezone].compactMap { $0 }.joined(separator: " ")
        websiteURL = nil
        sourceURL = nil
        self.userDeadline = userDeadline
        source = .custom(id: userDeadline.id)
        self.display = display
    }

    var widgetSnapshot: MobileWidgetDeadlineSnapshot {
        let phaseID: String?
        if case .conference(_, let id) = source { phaseID = id }
        else { phaseID = nil }
        // Both slots share a 64 KiB Watch message. Keep the full text in the app.
        return MobileWidgetDeadlineSnapshot(
            title: String(title.unicodeScalars.prefix(1_024)), deadlineText: display.text,
            deadlineLabel: String(deadlineLabel.unicodeScalars.prefix(1_024)),
            localDateText: localDateText, sourceDateText: sourceDateText,
            deadlineDate: display.deadlineDate, updatedAt: Date(),
            hasExactTime: hasExactTime, phaseID: phaseID, sourceDayEnd: display.sourceDayEnd
        )
    }

    var localDateText: String {
        if let timeStatus { return "\(sourceDateText) · \(timeStatus)" }
        let dateText = display.deadlineDate.formatted(
            .dateTime
                .month(.abbreviated)
                .day()
                .hour()
                .minute()
        )

        return "\(dateText) \(TimeZone.current.abbreviation(for: display.deadlineDate) ?? "")"
    }
}

extension ConferenceSubcategory {
    var mobileTitle: String {
        switch self {
        case .ml:
            return "Machine Learning"
        case .cv:
            return "Computer Vision"
        case .nlp:
            return "NLP"
        case .generalAI:
            return "General AI"
        }
    }
}
