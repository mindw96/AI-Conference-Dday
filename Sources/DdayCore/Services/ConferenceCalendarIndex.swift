import Foundation

public struct ConferenceCalendarEvent: Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        let conferenceID: String
        let deadlineID: String
    }

    public let conference: Conference
    public let deadline: ConferenceDeadline
    public let date: Date
    public let isAllDay: Bool
    public let isOngoing: Bool

    public var id: ID { ID(conferenceID: conference.id, deadlineID: deadline.id) }
}

public struct ConferenceCalendarIndex: Sendable {
    private let calendar: Calendar
    private var byDay: [Date: [ConferenceCalendarEvent]] = [:]
    private var periods: [(start: ConferenceCalendarEvent, end: Date)] = []

    public init(conferences: [Conference], calendar: Calendar) {
        self.calendar = calendar
        let calculator = DeadlineCalculator()
        for conference in conferences {
            var boundaries: [String: ConferenceCalendarEvent] = [:]
            for deadline in conference.deadlines {
                guard var date = try? calculator.date(for: deadline) else { continue }
                let allDay = deadline.time == nil && (deadline.type == .conferenceStart || deadline.type == .conferenceEnd)
                if allDay {
                    // Venue dates are civil days, even when the user's timezone is across the date line.
                    var venue = Calendar(identifier: .gregorian)
                    guard let zone = try? calculator.resolvedTimeZone(deadline.timezone) else { continue }
                    venue.timeZone = zone
                    guard let local = calendar.date(from: venue.dateComponents([.year, .month, .day], from: date)) else { continue }
                    date = calendar.startOfDay(for: local)
                }
                let event = ConferenceCalendarEvent(conference: conference, deadline: deadline, date: date,
                                                    isAllDay: allDay, isOngoing: false)
                byDay[calendar.startOfDay(for: date), default: []].append(event)
                if allDay { boundaries[deadline.id] = event }
            }
            for start in boundaries.values where start.deadline.type == .conferenceStart && start.deadline.id.hasSuffix("-start") {
                let endID = String(start.deadline.id.dropLast("start".count)) + "end"
                guard let end = boundaries[endID], end.deadline.type == .conferenceEnd,
                      start.deadline.timezone == end.deadline.timezone, start.date < end.date else { continue }
                periods.append((start, end.date))
            }
        }
    }

    public func events(on date: Date) -> [ConferenceCalendarEvent] {
        let day = calendar.startOfDay(for: date)
        var events = byDay[day] ?? []
        for (start, end) in periods where start.date < day && day < end {
            events.append(ConferenceCalendarEvent(conference: start.conference, deadline: start.deadline,
                                                  date: day, isAllDay: true, isOngoing: true))
        }
        return events.sorted {
            if $0.isAllDay != $1.isAllDay { return !$0.isAllDay }
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.conference.name != $1.conference.name { return $0.conference.name < $1.conference.name }
            if $0.conference.id != $1.conference.id { return $0.conference.id < $1.conference.id }
            return $0.deadline.id < $1.deadline.id
        }
    }
}
