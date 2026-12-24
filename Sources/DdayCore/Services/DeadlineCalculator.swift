import Foundation

public struct DeadlineDisplay: Equatable, Sendable {
    public let text: String
    public let days: Int
    public let remainingSeconds: TimeInterval
    public let deadlineDate: Date
    /// Store the source boundary separately so widgets can recompute the later midnight after travel.
    public let sourceDayEnd: Date?

    public init(
        text: String,
        days: Int,
        remainingSeconds: TimeInterval,
        deadlineDate: Date,
        sourceDayEnd: Date? = nil
    ) {
        self.text = text
        self.days = days
        self.remainingSeconds = remainingSeconds
        self.deadlineDate = deadlineDate
        self.sourceDayEnd = sourceDayEnd
    }
}

public enum DeadlineCalculationError: Error, Equatable, Sendable {
    case invalidDate(String)
    case invalidTime(String)
    case invalidTimeZone(String)
}

public struct DeadlineCalculator: Sendable {
    public init() {}

    public func display(
        for deadline: ConferenceDeadline,
        now: Date = Date(),
        displayTimeZone: TimeZone = .current
    ) throws -> DeadlineDisplay {
        let deadlineDate = try calendarDate(for: deadline, timeZone: displayTimeZone)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = displayTimeZone

        let todayStart = calendar.startOfDay(for: now)
        let deadlineStart = calendar.startOfDay(for: deadlineDate)
        var days = calendar.dateComponents([.day], from: todayStart, to: deadlineStart).day ?? 0
        let sourceDayEnd: Date?
        switch (deadline.time, deadline.type) {
        case (nil, .abstract), (nil, .submission), (nil, .supplementary), (nil, .cameraReady):
            var source = Calendar(identifier: .gregorian)
            source.timeZone = try resolvedTimeZone(deadline.timezone)
            let sourceDate = try date(for: deadline, timezone: source.timeZone)
            sourceDayEnd = source.dateInterval(of: .day, for: sourceDate)?.end
        default:
            sourceDayEnd = nil
        }
        let localEnd = deadline.time == nil ? calendar.dateInterval(of: .day, for: deadlineDate)?.end : nil
        let cutoff = max(localEnd ?? deadlineDate, sourceDayEnd ?? deadlineDate)
        let remainingSeconds = cutoff.timeIntervalSince(now)
        if days < 0 && remainingSeconds > 0 { days = 0 }

        let text: String
        if deadline.time != nil && days == 0 && remainingSeconds > 0 {
            text = countdownText(for: remainingSeconds)
        } else if days > 0 {
            text = "D-\(days)"
        } else if days == 0 {
            text = "D-Day"
        } else {
            text = "D+\(-days)"
        }

        return DeadlineDisplay(
            text: text,
            days: days,
            remainingSeconds: remainingSeconds,
            deadlineDate: deadlineDate,
            sourceDayEnd: sourceDayEnd
        )
    }

    /// Exact times denote instants. For a date alone, keep the published day in the
    /// viewer's calendar. Its end-of-day sorting anchor must never be shown as a clock time.
    public func calendarDate(for deadline: ConferenceDeadline, timeZone: TimeZone = .current) throws -> Date {
        let source = try resolvedTimeZone(deadline.timezone)
        return try date(for: deadline, timezone: deadline.time == nil ? timeZone : source)
    }

    /// Legacy source-zone date for validation and callers that require the 23:59 default.
    public func date(for deadline: ConferenceDeadline) throws -> Date {
        try date(for: deadline, timezone: resolvedTimeZone(deadline.timezone))
    }

    public func resolvedTimeZone(_ identifier: String) throws -> TimeZone {
        if identifier.caseInsensitiveCompare("AoE") == .orderedSame {
            return TimeZone(secondsFromGMT: -12 * 60 * 60)!
        }

        guard let timeZone = TimeZone(identifier: identifier) else {
            throw DeadlineCalculationError.invalidTimeZone(identifier)
        }

        return timeZone
    }

    private func date(for deadline: ConferenceDeadline, timezone: TimeZone) throws -> Date {
        guard let dateParts = components(in: deadline.date, separator: "-", widths: [4, 2, 2]),
              dateParts[0] > 0 else {
            throw DeadlineCalculationError.invalidDate(deadline.date)
        }

        var hour = 23
        var minute = 59

        if let time = deadline.time {
            guard let timeParts = components(in: time, separator: ":", widths: [2, 2]) else {
                throw DeadlineCalculationError.invalidTime(time)
            }
            hour = timeParts[0]
            minute = timeParts[1]
        }

        guard (0...23).contains(hour), (0...59).contains(minute) else {
            throw DeadlineCalculationError.invalidTime(deadline.time ?? "\(hour):\(minute)")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = timezone
        components.year = dateParts[0]
        components.month = dateParts[1]
        components.day = dateParts[2]
        components.hour = hour
        components.minute = minute
        components.second = 0

        guard components.isValidDate(in: calendar),
              let date = components.date else {
            throw DeadlineCalculationError.invalidDate(deadline.date)
        }

        return date
    }

    private func components(in value: String, separator: Character, widths: [Int]) -> [Int]? {
        let parts = value.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == widths.count,
              zip(parts, widths).allSatisfy({ part, width in
                  part.utf8.count == width && part.utf8.allSatisfy { (48...57).contains($0) }
              }) else {
            return nil
        }
        return parts.compactMap { Int($0) }
    }

    private func countdownText(for remainingSeconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(remainingSeconds / 60)))

        if totalMinutes >= 60 {
            let hours = Int(ceil(Double(totalMinutes) / 60.0))
            return "H-\(hours)"
        }

        return "M-\(totalMinutes)"
    }
}
