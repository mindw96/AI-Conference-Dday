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
                guard let date = try? calculator.calendarDate(for: deadline, timeZone: calendar.timeZone) else { continue }
                let day = calendar.startOfDay(for: date)
                let event = ConferenceCalendarEvent(conference: conference, deadline: deadline,
                                                    date: deadline.isAllDay ? day : date,
                                                    isAllDay: deadline.isAllDay, isOngoing: false)
                byDay[day, default: []].append(event)
                if deadline.isAllDay { boundaries[deadline.id] = event }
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
