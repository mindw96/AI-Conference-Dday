import Foundation

/// Only public catalog entries are visible to Shortcuts. Saved selections and personal events
/// are deliberately outside this API.
public struct ConferenceShortcutCatalog: Sendable {
    public let entries: [ConferenceShortcutEntry]

    public init(store: ConferenceStore) {
        entries = store.conferences.flatMap { conference in
            conference.deadlines.compactMap { deadline -> ConferenceShortcutEntry? in
                guard deadline.type != .conferenceStart, deadline.type != .conferenceEnd else { return nil }
                return ConferenceShortcutEntry(conference: conference, deadline: deadline)
            }
        }
    }

    /// Return every matching edition and phase so the system can ask for clarification.
    public func matching(_ query: String) -> [ConferenceShortcutEntry] {
        let words = Self.words(query.replacingOccurrences(of: "년", with: " "))
        guard !words.isEmpty else { return [] }
        return entries.filter { entry in
            let conference = entry.conference
            let name = Self.words(conference.name)
            let description = [conference.fullName, String(conference.year), entry.deadline.label,
                               entry.deadline.id, entry.phase(korean: true)].joined(separator: " ")
            let terms = Set(name + [name.joined(), name.joined() + String(conference.year)] + Self.words(description))
            return words.allSatisfy { terms.contains($0) }
        }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Today counts as day one. Known times use the device calendar, unknown times the
    /// published calendar day in the source zone. Never treat a missing time as 23:59.
    public func upcoming(days: Int, now: Date = .now, timeZone: TimeZone = .current) -> [ConferenceShortcutEntry] {
        guard days > 0 else { return [] }
        return entries.compactMap { entry -> (ConferenceShortcutEntry, Int, Date?)? in
            guard let timing = entry.timing(now: now, timeZone: timeZone),
                  (0..<days).contains(timing.days), timing.instant.map({ $0 > now }) ?? true else { return nil }
            return (entry, timing.days, timing.instant)
        }
        .sorted {
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            if $0.2 != $1.2 { return ($0.2 ?? .distantFuture) < ($1.2 ?? .distantFuture) }
            return $0.0.id < $1.0.id
        }
        .map { $0.0 }
    }
}

public struct ConferenceShortcutEntry: Identifiable, Sendable {
    public let conference: Conference
    public let deadline: ConferenceDeadline

    public init(conference: Conference, deadline: ConferenceDeadline) {
        self.conference = conference
        self.deadline = deadline
    }

    // Length-prefix the conference ID to avoid collisions even if an ID contains a separator.
    public var id: String { "\(conference.id.utf8.count):\(conference.id)\(deadline.id)" }

    public func phase(korean: Bool) -> String {
        guard korean else { return deadline.label }
        switch deadline.id {
        case "abstract": return "초록 마감"
        case "registration": return "논문 등록 마감"
        case "full-paper": return "본문 마감"
        case "submission", "arr-submission": return deadline.label.contains("ARR") ? "ARR 논문 제출 마감" : "논문 제출 마감"
        case "supplementary": return "추가 자료 마감"
        case "camera-ready": return "최종 원고 마감"
        case "commitment": return "커미트먼트 마감"
        case "second-round-commitment": return "2차 커미트먼트 마감"
        case "round-2-full-paper": return "2차 본문 마감"
        case "round-2-registration": return "2차 논문 등록 마감"
        case "round-2-supplementary": return "2차 추가 자료 마감"
        case "author-response", "rebuttal": return "저자 답변 마감"
        case "author-reviewer-discussion-end": return "저자·리뷰어 토론 종료"
        case "reviews-released": return "리뷰 공개"
        case "meta-reviews-released": return "메타 리뷰 공개"
        case "notification": return "결과 발표"
        case "phase-1-notification": return "1차 결과 발표"
        case "preliminary-notification": return "예비 결과 발표"
        case "final-notification", "final-decisions": return "최종 결과 발표"
        default: return deadline.label
        }
    }

    public func title(korean: Bool) -> String {
        "\(conference.name) \(conference.year) · \(phase(korean: korean))"
    }

    fileprivate func timing(now: Date, timeZone: TimeZone) -> (days: Int, instant: Date?)? {
        let calculator = DeadlineCalculator()
        if deadline.time != nil {
            guard let display = try? calculator.display(for: deadline, now: now, displayTimeZone: timeZone) else { return nil }
            return (display.days, display.deadlineDate)
        }

        guard let zone = try? calculator.resolvedTimeZone(deadline.timezone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = deadline.date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day else { return nil }
        return (days, nil)
    }

    public func text(now: Date = .now, timeZone: TimeZone = .current,
                     includeDayCount: Bool = true, korean: Bool) -> String {
        let timing = timing(now: now, timeZone: timeZone)
        var name = title(korean: korean)
        if includeDayCount, let days = timing?.days {
            let count = days == 0 ? "D-Day" : days > 0 ? "D-\(days)" : "D+\(-days)"
            name += " · \(count)"
            if days == 0, let instant = timing?.instant, instant <= now {
                name += korean ? " (마감됨)" : " (passed)"
            }
        }
        var lines = [name]
        if let instant = timing?.instant, let time = deadline.time {
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened,
                                         locale: Locale(identifier: korean ? "ko_KR" : "en_US"),
                                         calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
            style = style.timeZone(.specificName(.short))
            lines.append(instant.formatted(style))
            let original = "\(deadline.date) \(time) \(deadline.timezone)"
            lines.append(korean ? "원문 \(original)" : "Original \(original)")
        } else {
            let allDay = deadline.type == .conferenceStart || deadline.type == .conferenceEnd
            let status = allDay ? (korean ? "종일" : "All day") : (korean ? "시각 미공개" : "Time unspecified")
            lines.append("\(deadline.date) \(deadline.timezone) · \(status)")
        }
        if let source = [conference.sourceUrl, conference.websiteUrl].first(where: \.isWebURL) {
            lines.append(source.absoluteString)
        }
        return lines.joined(separator: "\n")
    }
}
