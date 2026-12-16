import Foundation

/// Only a public catalog key is encoded in a link. Never act on times or URLs from another app.
public struct LiveDeadlineKey: Hashable, Codable, Sendable, Identifiable {
    public let conferenceID: String
    public let deadlineID: String
    public var id: Self { self }

    public init(_ conferenceID: String, _ deadlineID: String) {
        self.conferenceID = conferenceID
        self.deadlineID = deadlineID
    }

    public func link(scheme: String = "dday-live") -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "deadline"
        components.queryItems = [
            URLQueryItem(name: "conference", value: conferenceID),
            URLQueryItem(name: "deadline", value: deadlineID)
        ]
        return components.url
    }

    public init?(link: URL) {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["dday-live", "dday-mac-live"].contains(scheme),
              parts.host == "deadline", parts.path.isEmpty,
              let items = parts.queryItems, items.count == 2,
              let conference = items.first(where: { $0.name == "conference" })?.value, !conference.isEmpty,
              let deadline = items.first(where: { $0.name == "deadline" })?.value, !deadline.isEmpty
        else { return nil }
        self.init(conference, deadline)
    }

    public func resolve(in store: ConferenceStore) -> (Conference, ConferenceDeadline)? {
        store.deadline(selection: DeadlineSelection(conferenceID: conferenceID, deadlineID: deadlineID))
    }
}

public struct LiveDeadlinePlan: Equatable, Sendable {
    public static let duration: TimeInterval = 2 * 60 * 60
    public let end: Date
    public var start: Date { end.addingTimeInterval(-Self.duration) }

    public init?(_ deadline: ConferenceDeadline) {
        switch deadline.type {
        case .abstract, .submission, .supplementary, .cameraReady: break
        case .notification, .conferenceStart, .conferenceEnd: return nil
        }
        guard let time = deadline.time, !time.isEmpty,
              let exact = try? DeadlineCalculator().date(for: deadline) else { return nil }
        end = exact
    }

    public enum Phase: Equatable, Sendable {
        case scheduled, live, ended
    }

    public func phase(at now: Date) -> Phase {
        if now >= end { return .ended }
        return now < start ? .scheduled : .live
    }
}

#if os(iOS) || os(macOS)
import ActivityKit

@available(iOS 17, macOS 27.3, *)
public struct DeadlineActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public let deadline: Date
        public init(deadline: Date) { self.deadline = deadline }
    }

    public let key: LiveDeadlineKey
    public let title: String
    public let label: String
    public let korean: Bool
    public let scheme: String

    public init(key: LiveDeadlineKey, title: String, label: String, korean: Bool, scheme: String) {
        self.key = key
        self.title = title
        self.label = label
        self.korean = korean
        self.scheme = scheme
    }
}
#endif
