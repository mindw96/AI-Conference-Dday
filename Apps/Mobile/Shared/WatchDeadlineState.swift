import Foundation

struct WatchDeadlineState: Codable, Equatable, Sendable {
    static let widgetKind = "DdayWatchDeadlineWidget"

    let revision: Int64
    let snapshot: MobileWidgetDeadlineSnapshot?
    let secondarySnapshot: MobileWidgetDeadlineSnapshot?
    let usesKorean: Bool

    init(
        revision: Int64, snapshot: MobileWidgetDeadlineSnapshot?,
        secondarySnapshot: MobileWidgetDeadlineSnapshot? = nil, usesKorean: Bool
    ) {
        self.revision = revision
        self.snapshot = snapshot
        self.secondarySnapshot = secondarySnapshot
        self.usesKorean = usesKorean
    }

    func dayText(now: Date = Date(), calendar: Calendar = .current) -> String {
        Self.dayText(for: snapshot, now: now, calendar: calendar)
    }

    func snapshot(for selection: DeadlineWidgetSelection) -> MobileWidgetDeadlineSnapshot? {
        selection == .main ? snapshot : secondarySnapshot
    }

    // Keep the short conference name for a single selection. On a shared
    // conference, put the phase first in the tightest complication layouts.
    func distinguishingPhase(for selection: DeadlineWidgetSelection) -> String? {
        guard let main = snapshot, let second = secondarySnapshot,
              main.title.caseInsensitiveCompare(second.title) == .orderedSame else { return nil }
        let firstPhase = shortPhase(main)
        let secondPhase = shortPhase(second)
        guard firstPhase != secondPhase, !firstPhase.isEmpty, !secondPhase.isEmpty else {
            return selection == .main ? (usesKorean ? "메인" : "Main") : (usesKorean ? "두 번째" : "Second")
        }
        return selection == .main ? firstPhase : secondPhase
    }

    private func shortPhase(_ value: MobileWidgetDeadlineSnapshot) -> String {
        switch value.phaseID {
        case "abstract": return usesKorean ? "초록" : "Abstract"
        case "full-paper": return usesKorean ? "본문" : "Paper"
        case "registration": return usesKorean ? "등록" : "Register"
        case "submission": return usesKorean ? "제출" : "Submit"
        case "arr-submission": return "ARR"
        case "supplementary": return usesKorean ? "추가 자료" : "Suppl."
        case "camera-ready": return usesKorean ? "최종 원고" : "Camera-ready"
        case "commitment": return usesKorean ? "커밋" : "Commit"
        case "second-round-commitment": return usesKorean ? "2차 커밋" : "Commit 2"
        case "round-2-full-paper": return usesKorean ? "2차 본문" : "Paper 2"
        case "round-2-registration": return usesKorean ? "2차 등록" : "Register 2"
        case "round-2-supplementary": return usesKorean ? "2차 자료" : "Suppl. 2"
        case "author-response", "rebuttal": return usesKorean ? "답변" : "Response"
        case "author-reviewer-discussion-end": return usesKorean ? "토론 종료" : "Talk end"
        case "reviews-released": return usesKorean ? "리뷰" : "Reviews"
        case "meta-reviews-released": return usesKorean ? "메타 리뷰" : "Meta"
        case "notification": return usesKorean ? "발표" : "Decision"
        case "phase-1-notification": return usesKorean ? "1차 발표" : "Phase 1"
        case "preliminary-notification": return usesKorean ? "예비 발표" : "Prelim."
        case "final-notification", "final-decisions": return usesKorean ? "최종 발표" : "Final"
        case "conference-start", "main-conference-start": return usesKorean ? "개막" : "Start"
        case "conference-end", "main-conference-end": return usesKorean ? "폐막" : "End"
        default:
            // Pre-upgrade snapshots have a label but no phase identifier.
            let label = value.deadlineLabel
            if label.localizedCaseInsensitiveContains("abstract") || label.contains("초록") {
                return usesKorean ? "초록" : "Abstract"
            }
            if label.localizedCaseInsensitiveContains("full paper") || label.contains("본문") {
                return usesKorean ? "본문" : "Paper"
            }
            return String(label.prefix(10))
        }
    }

    func accessibilityText(for selection: DeadlineWidgetSelection, day: String) -> String? {
        guard let selected = snapshot(for: selection) else { return nil }
        let role = selection == .main
            ? (usesKorean ? "메인 일정" : "Main deadline")
            : (usesKorean ? "두 번째 일정" : "Second deadline")
        return [role, selected.title, selected.deadlineLabel, day].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func relevanceInterval(for selection: DeadlineWidgetSelection, now: Date) -> DateInterval? {
        guard let selected = snapshot(for: selection), selected.hasExactTime == true,
              selected.deadlineDate > now else { return nil }
        // A fixed 24 hours, including across a daylight-saving transition.
        return DateInterval(start: selected.deadlineDate.addingTimeInterval(-86_400), end: selected.deadlineDate)
    }

    static func dayText(
        for snapshot: MobileWidgetDeadlineSnapshot?, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        guard let snapshot else { return "--" }
        let days = snapshot.dayCount(now: now, calendar: calendar)
        return days > 0 ? "D-\(days)" : days < 0 ? "D+\(-days)" : "D-Day"
    }

    static func decode(_ data: Data) throws -> WatchDeadlineState {
        guard data.count <= 65_536 else { throw StateError.invalidPayload }
        let state = try JSONDecoder().decode(Self.self, from: data)
        try state.validate()
        return state
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(self)
        guard data.count <= 65_536 else { throw StateError.invalidPayload }
        return data
    }

    private func validate() throws {
        guard revision > 0 else { throw StateError.invalidPayload }
        for snapshot in [snapshot, secondarySnapshot].compactMap({ $0 }) {
            let fields = [snapshot.title, snapshot.deadlineText, snapshot.deadlineLabel,
                          snapshot.localDateText, snapshot.sourceDateText, snapshot.phaseID ?? ""]
            guard fields.allSatisfy({ $0.count <= 4_096 }),
                  !snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !snapshot.sourceDateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  [snapshot.deadlineDate, snapshot.updatedAt, snapshot.sourceDayEnd].compactMap({ $0 }).allSatisfy({
                      $0.timeIntervalSince1970.isFinite &&
                      (-62_135_596_800..<253_402_300_800).contains($0.timeIntervalSince1970)
                  }) else { throw StateError.invalidPayload }
        }
    }

    enum StateError: Error {
        case invalidPayload
        case unavailableStorage
    }
}

enum WatchDeadlineTimeline {
    static func entryDates(now: Date, snapshot: MobileWidgetDeadlineSnapshot? = nil,
                           calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.startOfDay(for: now)
        var dates = [now] + (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
        // Keep the weekly .atEnd refresh even when a selected deadline is months away.
        if let end = snapshot?.cutoff(in: calendar), let horizon = dates.last,
           end > now, end < horizon, !dates.contains(end) {
            dates.append(end)
            dates.sort()
        }
        return dates
    }
}

struct WatchDeadlineStore {
    private let defaults: UserDefaults?
    private let key = "watchDeadlineStateV1"

    init(defaults: UserDefaults? = UserDefaults(suiteName: DdayAppGroup.identifier)) {
        self.defaults = defaults
    }

    func load() -> WatchDeadlineState? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? WatchDeadlineState.decode(data)
    }

    @discardableResult
    func save(_ state: WatchDeadlineState) throws -> Bool {
        let data = try state.encoded()
        guard let defaults else { throw WatchDeadlineState.StateError.unavailableStorage }
        guard state.revision > (load()?.revision ?? 0) else { return false }
        defaults.set(data, forKey: key)
        return true
    }

    func prepare(
        snapshot: MobileWidgetDeadlineSnapshot?, secondarySnapshot: MobileWidgetDeadlineSnapshot? = nil,
        usesKorean: Bool, now: Date = Date()
    ) throws -> WatchDeadlineState? {
        _ = try WatchDeadlineState(
            revision: 1, snapshot: snapshot, secondarySnapshot: secondarySnapshot, usesKorean: usesKorean
        ).encoded()
        let previous = load()
        if let previous, previous.usesKorean == usesKorean,
           Self.sameSelection(previous.snapshot, snapshot),
           Self.sameSelection(previous.secondarySnapshot, secondarySnapshot) {
            return nil
        }
        let milliseconds = now.timeIntervalSince1970 * 1_000
        guard milliseconds.isFinite, milliseconds > 0, milliseconds < Double(Int64.max),
              (previous?.revision ?? 0) < Int64.max else {
            throw WatchDeadlineState.StateError.invalidPayload
        }
        let state = WatchDeadlineState(
            revision: max((previous?.revision ?? 0) + 1, Int64(milliseconds)),
            snapshot: snapshot, secondarySnapshot: secondarySnapshot, usesKorean: usesKorean
        )
        try save(state)
        return state
    }

    private static func sameSelection(
        _ lhs: MobileWidgetDeadlineSnapshot?, _ rhs: MobileWidgetDeadlineSnapshot?
    ) -> Bool {
        lhs?.title == rhs?.title && lhs?.deadlineDate == rhs?.deadlineDate &&
        lhs?.deadlineLabel == rhs?.deadlineLabel && lhs?.sourceDateText == rhs?.sourceDateText &&
        lhs?.hasExactTime == rhs?.hasExactTime && lhs?.phaseID == rhs?.phaseID &&
        lhs?.sourceDayEnd == rhs?.sourceDayEnd
    }
}
