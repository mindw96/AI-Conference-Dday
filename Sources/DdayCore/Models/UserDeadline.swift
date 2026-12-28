import Foundation

public struct UserDeadline: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let label: String
    public let date: String
    public let time: String?
    public let timezone: String
    public let createdAt: Date
    public let url: URL?
    public let note: String?

    public init(
        id: String,
        name: String,
        label: String,
        date: String,
        time: String?,
        timezone: String,
        createdAt: Date,
        url: URL? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.name = name
        self.label = label
        self.date = date
        self.time = time
        self.timezone = timezone
        self.createdAt = createdAt
        self.url = url
        self.note = note
    }

    public static func webURL(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: text), url.isWebURL, url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    public var deadline: ConferenceDeadline {
        ConferenceDeadline(
            id: "deadline",
            label: label,
            date: date,
            time: time,
            timezone: timezone,
            type: .submission,
            isPrimary: true
        )
    }
}
