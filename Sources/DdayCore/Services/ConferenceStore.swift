import Foundation

public struct ConferenceStore: Sendable {
    public let conferences: [Conference]

    // Validated YYYY-MM-DD strings sort chronologically. An empty catalog has no check date.
    var latestSourceCheck: String { conferences.lazy.map(\.sourceCheckedAt).max() ?? "" }

    public init(conferences: [Conference]) {
        self.conferences = conferences
    }

    public static func load(from url: URL) throws -> ConferenceStore {
        let data = try Data(contentsOf: url)
        return try load(from: data)
    }

    public static func load(from data: Data) throws -> ConferenceStore {
        let decoder = JSONDecoder()
        let conferences = try decoder.decode([Conference].self, from: data)
        // Validate before a downloaded catalog can replace the last usable cache.
        let calculator = DeadlineCalculator()
        let day = Date.ISO8601FormatStyle().year().month().day()
        var conferenceIDs = Set<String>()
        for conference in conferences {
            guard !conference.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  conferenceIDs.insert(conference.id).inserted else {
                throw ConferenceDataValidationError.invalidConferenceID(conference.id)
            }
            guard let checked = try? day.parse(conference.sourceCheckedAt),
                  day.format(checked) == conference.sourceCheckedAt else {
                throw ConferenceDataValidationError.invalidSourceCheckedAt(conference.id)
            }
            guard !conference.deadlines.isEmpty else {
                throw ConferenceDataValidationError.missingDeadlines(conference.id)
            }
            _ = try calculator.resolvedTimeZone(conference.timezone)
            var deadlineIDs = Set<String>()
            for deadline in conference.deadlines {
                guard !deadline.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      deadlineIDs.insert(deadline.id).inserted else {
                    throw ConferenceDataValidationError.invalidDeadlineID(conference.id, deadline.id)
                }
                _ = try calculator.date(for: deadline)
            }
        }
        return ConferenceStore(conferences: conferences.sorted())
    }

    public func conference(id: String) -> Conference? {
        conferences.first { $0.id == id }
    }

    public func deadline(selection: DeadlineSelection) -> (Conference, ConferenceDeadline)? {
        guard let conference = conference(id: selection.conferenceID),
              let deadline = conference.deadline(id: selection.deadlineID) else {
            return nil
        }

        return (conference, deadline)
    }
}

public enum ConferenceDataValidationError: LocalizedError, Equatable {
    case invalidConferenceID(String)
    case invalidDeadlineID(String, String)
    case invalidSourceCheckedAt(String)
    case missingDeadlines(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConferenceID(let id):
            return "Conference data contains an empty or duplicate conference ID: \(id)."
        case .invalidDeadlineID(let conferenceID, let deadlineID):
            return "Conference \(conferenceID) contains an empty or duplicate deadline ID: \(deadlineID)."
        case .invalidSourceCheckedAt(let id):
            return "Conference \(id) has an invalid source check date."
        case .missingDeadlines(let id):
            return "Conference \(id) has no deadlines."
        }
    }
}

private extension Array where Element == Conference {
    func sorted() -> [Conference] {
        sorted {
            if $0.year == $1.year {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }

            return $0.year < $1.year
        }
    }
}
